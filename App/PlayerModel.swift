import SwiftUI
import AVFoundation
import AVKit
import TVVLCKit

struct Track: Identifiable, Hashable {
    let id: Int32
    let name: String
}

/// Drives VLC. Everything is read on a half-second tick rather than from VLC's callbacks,
/// so a stalled stream and a failed one are handled the same way.
@MainActor @Observable
final class PlayerModel {
    let surface = UIView()

    private(set) var queue: [Playable]
    private(set) var index: Int
    private(set) var seconds = 0
    private(set) var duration = 0
    private(set) var buffering = true
    private(set) var paused = false
    /// The channel has shown its first picture.
    private(set) var hasPicture = Demo.isOn
    private(set) var failure: String?
    private(set) var finished = false
    private(set) var audioTracks: [Track] = []
    private(set) var subtitleTracks: [Track] = []
    private(set) var audioTrack: Int32 = -1
    private(set) var subtitleTrack: Int32 = -1
    private(set) var speed: Float = 1
    /// Where each chapter starts, in seconds. Empty when the file has none.
    private(set) var chapters: [Int] = []
    /// How much later the sound and the subtitles come, in milliseconds. Belongs to the stream, so it resets with it.
    private(set) var soundDelay = 0
    private(set) var textDelay = 0
    private(set) var sleep = Sleep.off
    private(set) var facts: [(name: String, value: String)] = []
    /// "HDR10", "HLG" or "Dolby Vision" while Apple's decoders are at work. Nil with VLC.
    private(set) var range: String?
    var showsFacts = false { didSet { facts = []; lastCount = nil } }

    enum Sleep: Hashable {
        case off, minutes(Int), end
        var name: String {
            switch self {
            case .off: return "Off"
            case .minutes(let n): return "\(n) min"
            case .end: return "End of show"
            }
        }
    }

    static let speeds: [Float] = [0.75, 1, 1.25, 1.5, 2]

    @ObservationIgnored private let vlc = VLCMediaPlayer()
    /// Takes over from VLC on HDR channels.
    @ObservationIgnored private var cast: BroadcastPlayer?
    @ObservationIgnored private var castShown = false
    @ObservationIgnored private let app: AppModel
    @ObservationIgnored private var ticker: Task<Void, Never>?
    @ObservationIgnored private var retry: Task<Void, Never>?
    @ObservationIgnored private var seeking: Task<Void, Never>?
    @ObservationIgnored private var seekTarget: Int?
    @ObservationIgnored private var attempt = 0
    @ObservationIgnored private var backups: Bool
    @ObservationIgnored private var sleepAt: Date?
    @ObservationIgnored private var touched = Date()
    /// Subtitles were switched on by themselves for this stream, or the viewer has decided.
    @ObservationIgnored private var captioned = false
    @ObservationIgnored private var choseText = false
    @ObservationIgnored private var closed = false
    @ObservationIgnored private var dressed = false
    @ObservationIgnored private var smoothingChanged = false
    /// The TV's own picture mode, and what was asked of it.
    @ObservationIgnored private var screen: AVDisplayManager?
    @ObservationIgnored private var screenRate: Float?
    @ObservationIgnored private var rateKnown = false
    @ObservationIgnored private var count: (at: Date, shown: Int32, lost: Int32)?
    @ObservationIgnored private var lastCount: (at: Date, bytes: Int32, pictures: Int32)?
    /// Where the viewer was before, for going back and forth between two channels.
    @ObservationIgnored private var previous: (queue: [Playable], index: Int, backups: Bool)?
    @ObservationIgnored private var tried: Set<String> = []
    @ObservationIgnored private var lastTime: Int32 = -1
    @ObservationIgnored private var lastMove = Date()
    @ObservationIgnored private var openedAt = Date()
    @ObservationIgnored private var steadySince: Date?
    @ObservationIgnored private var lastSave = Date()

    var item: Playable { queue[index] }
    var hasNext: Bool { !item.isLive && queue.indices.contains(index + 1) }

    init(_ request: PlayRequest, app: AppModel) {
        queue = request.queue
        index = request.index
        backups = request.backups
        self.app = app
        surface.backgroundColor = .black
        vlc.drawable = surface
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        try? AVAudioSession.sharedInstance().setActive(true)
        UIApplication.shared.isIdleTimerDisabled = true
        begin(at: request.startAt)
        ticker = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(500))
                self?.tick()
            }
        }
    }

    deinit {
        cast?.stop()
        VLCDisposal.free(vlc, drawingIn: surface)
    }

    // MARK: Commands

    func switchTo(_ newIndex: Int) {
        guard queue.indices.contains(newIndex), newIndex != index else { return }
        if !backups { tried = [] }
        save()
        if item.isLive { previous = (queue, index, backups) }
        index = newIndex
        begin(at: app.library.resumeSeconds(queue[newIndex]))
    }

    /// Moves to channels from outside the queue, such as those showing a game.
    func load(_ channels: [Playable], at newIndex: Int = 0, backups: Bool = false) {
        guard channels.indices.contains(newIndex) else { return }
        save()
        if item.isLive, item.id != channels[newIndex].id { previous = (queue, index, self.backups) }
        tried = []
        queue = channels
        index = newIndex
        self.backups = backups
        begin(at: nil)
    }

    /// Another copy of the same channel, in the same place in the list.
    func swap(to version: Playable) {
        guard version.id != item.id else { return }
        queue[index] = version
        begin(at: nil)
    }

    /// The channel watched before this one, today or another day.
    var lastChannel: Playable? {
        if let previous { return previous.queue[previous.index] }
        return item.isLive ? app.library.recentChannels.first { $0.id != item.id } : nil
    }

    func goBack() {
        if let previous { load(previous.queue, at: previous.index, backups: previous.backups) } else if let lastChannel { load([lastChannel]) }
    }

    func setSleep(_ next: Sleep, showEnds: Date?) {
        sleep = next
        switch next {
        case .off: sleepAt = nil
        case .minutes(let n): sleepAt = Date().addingTimeInterval(Double(n) * 60)
        case .end: sleepAt = showEnds
        }
    }

    func shiftSound(_ by: Int) {
        soundDelay = max(-3000, min(3000, soundDelay + by))
        cast?.shift(sound: soundDelay)
        vlc.currentAudioPlaybackDelay = soundDelay * 1000
    }

    func shiftText(_ by: Int) {
        textDelay = max(-10000, min(10000, textDelay + by))
        vlc.currentVideoSubTitleDelay = textDelay * 1000
    }

    func togglePause() {
        // Live streams can't really be paused: picking up again means rejoining the broadcast.
        if paused {
            paused = false
            lastMove = Date()
            if item.isLive { open(at: nil) } else { vlc.play() }
        } else {
            paused = true
            if item.isLive { vlc.stop(); endCast() } else { vlc.pause(); save() }
        }
    }

    func seek(_ delta: Int) {
        guard !item.isLive, duration > 0 else { return }
        let target = min(max(0, (seekTarget ?? seconds) + delta), max(0, duration - 5))
        seekTarget = target
        seconds = target
        // Several presses in a row become one jump.
        seeking?.cancel()
        seeking = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(450))
            guard !Task.isCancelled, let self else { return }
            self.vlc.time = VLCTime(int: Int32(target * 1000))
            self.lastMove = Date()
            self.seekTarget = nil
        }
    }

    func choose(audio track: Track) {
        audioTrack = track.id
        if let cast { cast.choose(sound: Int(track.id)) } else { vlc.currentAudioTrackIndex = track.id }
    }
    /// Somebody is there.
    func touch() { touched = Date() }

    func choose(subtitle track: Track) { choseText = true; vlc.currentVideoSubTitleIndex = track.id; subtitleTrack = track.id }

    func choose(speed value: Float) {
        guard !item.isLive else { return }
        vlc.rate = value
        speed = value
    }

    func tryAgain() {
        attempt = 0
        tried = []
        begin(at: item.isLive ? nil : seconds)
    }

    func suspend() {
        guard !paused else { return }
        togglePause()
    }

    func close() {
        guard !closed else { return }
        closed = true
        if app.playing == nil { Trail.mark(.leaving); Trail.mark(.browsing, after: 5) }
        save()
        ticker?.cancel()
        retry?.cancel()
        seeking?.cancel()
        vlc.stop()
        endCast()
        // Another player takes over the screen with its own rate; several pictures at once have none.
        if app.playing == nil || app.playing?.multi == true { screen?.preferredDisplayCriteria = nil }
        // Multiview may already have taken over.
        guard app.playing == nil else { return }
        UIApplication.shared.isIdleTimerDisabled = false
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    // MARK: Engine

    private func begin(at start: Int?) {
        retry?.cancel()
        retry = nil
        seeking?.cancel()
        seekTarget = nil
        attempt = 0
        seconds = start ?? 0
        duration = 0
        paused = false
        hasPicture = Demo.isOn
        failure = nil
        audioTracks = []
        subtitleTracks = []
        chapters = []
        speed = 1
        soundDelay = 0
        textDelay = 0
        choseText = false
        facts = []
        lastCount = nil
        rateKnown = false
        count = nil
        if item.isLive { app.watched(item) }
        open(at: start)
    }

    private func open(at start: Int?) {
        guard !closed else { return }
        buffering = true
        lastTime = -1
        lastMove = Date()
        openedAt = Date()
        steadySince = nil
        Trail.mark(.opening)
        if Demo.isOn {
            buffering = false
            if !item.isLive {
                seconds = 6491
                duration = 9807
                chapters = [0, 740, 1410, 2210, 2560, 2940, 3490, 3830, 4530, 5100, 5770, 6640, 7290, 7720, 8200, 8870]
            }
            return
        }
        guard let url = app.streamURL(item, attempt: attempt) else {
            failure = "This stream's address isn't valid."
            return
        }
        vlc.stop() // Frees the provider's connection slot before asking for another.
        endCast()
        // After two failures VLC gets its turn, which copes with more.
        if item.isLive, app.preferences.hdr, attempt < 2, url.pathExtension != "m3u8", HDRMemory.isHDR(item) ?? HDRMemory.hints(item) {
            beginCast(url)
            return
        }
        if castShown {
            // Back from HDR to what the TV does by itself.
            castShown = false
            screen?.preferredDisplayCriteria = nil
            screenRate = nil
        }
        let media = VLCMedia(url: url)
        media.addOption(":network-caching=\(max(app.preferences.buffer.milliseconds, item.isLive ? 0 : 3000))")
        media.addOption(":http-reconnect")
        if let start, start > 0 { media.addOption(":start-time=\(start)") }
        if let codes = app.preferences.player.language.codes {
            media.addOption(":audio-language=\(codes)")
            media.addOption(":sub-language=\(codes)")
        }
        vlc.media = media
        vlc.play()
        dressed = false
        captioned = false
    }

    // MARK: HDR

    private func beginCast(_ url: URL) {
        Trail.risk(.hdr, for: 30)
        Trail.mark(.hdr)
        let codes = app.preferences.player.language.codes?.split(separator: ",").map(String.init) ?? []
        let player = BroadcastPlayer(lead: max(1, Double(app.preferences.buffer.milliseconds) / 1000), languages: codes)
        player.view.frame = surface.bounds
        player.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        surface.addSubview(player.view)
        cast = player
        dress()
        if soundDelay != 0 { player.shift(sound: soundDelay) }
        player.open(url)
    }

    private func endCast() {
        guard let cast else { return }
        self.cast = nil
        range = nil
        cast.stop()
        cast.view.removeFromSuperview()
    }

    private func tick(_ cast: BroadcastPlayer) {
        let status = cast.status
        switch status.state {
        case .unsuited:
            HDRMemory.note(item, false)
            open(at: nil)
            return
        case .failed:
            endCast()
            reconnect()
            return
        case .playing:
            lastMove = Date()
            buffering = false
            if steadySince == nil { steadySince = Date(); HDRMemory.note(item, true) }
            if let steadySince, Date().timeIntervalSince(steadySince) > 15 { attempt = 0 }
            hasPicture = true
            range = status.range
            audioTracks = status.sounds.enumerated().map { i, track in
                Track(id: Int32(track.pid), name: track.language.flatMap { Locale.current.localizedString(forLanguageCode: $0) } ?? "Track \(i + 1)")
            }
            subtitleTracks = []
            audioTrack = status.sound.map(Int32.init) ?? -1
            if !castShown, let format = status.format, let frames = status.frames { castShown = true; show(format, frames) }
            readFacts(status)
        case .opening, .stalled:
            let still = Date().timeIntervalSince(lastMove)
            if still > 1.5 { buffering = true; steadySince = nil }
            if still > 12 { endCast(); reconnect() }
        }
    }

    /// Tells the TV what is coming, which is when it says "HDR" or "Dolby Vision".
    private func show(_ format: CMFormatDescription, _ frames: Double) {
        guard let window = surface.window, window.responds(to: Selector(("avDisplayManager"))) else { return }
        let screen = window.avDisplayManager
        guard screen.isDisplayCriteriaMatchingEnabled else { return }
        let rate = ScreenRate.fitting(frames) ?? 59.94
        screen.preferredDisplayCriteria = AVDisplayCriteria(refreshRate: rate, formatDescription: format)
        self.screen = screen
        screenRate = rate
    }

    /// Some channels are HDR without saying so in their name: ten bits per colour give it away.
    private func looksHDR() -> Bool {
        guard item.isLive, app.preferences.hdr, HDRMemory.isHDR(item) == nil, let media = vlc.media else { return false }
        return media.tracksInformation.compactMap { $0 as? [String: Any] }.contains { track in
            (track[VLCMediaTracksInformationCodec] as? NSNumber).map { StreamFacts.codec($0.uint32Value) } == "HEVC"
                && (track[VLCMediaTracksInformationCodecProfile] as? NSNumber)?.intValue == 2
        }
    }

    private func readFacts(_ status: BroadcastPlayer.Status) {
        guard showsFacts else { return }
        if let lastCount, Date().timeIntervalSince(lastCount.at) < 2 { return }
        var found: [(name: String, value: String)] = []
        if let format = status.format {
            let size = CMVideoFormatDescriptionGetDimensions(format)
            found.append(("Picture", "\(size.width) × \(size.height)"))
        }
        found.append(("Video", "HEVC, \(status.range ?? "HDR")"))
        if let sound = status.soundFormat {
            let name = sound.codec == .aac ? "AAC" : sound.codec == .ac3 ? "Dolby Digital" : "Dolby Digital Plus"
            found.append(("Sound", "\(name), \(StreamFacts.channels(sound.channels))"))
        }
        if let frames = status.frames { found.append(("Frames", "\(Int(frames.rounded())) per second")) }
        let bytes = Int32(truncatingIfNeeded: status.bytes)
        if let last = lastCount, let rate = StreamFacts.rate(bytes: Int(bytes &- last.bytes), over: Date().timeIntervalSince(last.at)) { found.append(("Speed", rate)) }
        if let screenRate { found.append(("Screen", "\(String(format: "%g", Double(screenRate))) Hz")) }
        found.append(("Dropped", "\(status.damaged) frames"))
        facts = found
        lastCount = (Date(), bytes, 0)
    }

    // MARK: Frame rate

    /// Asks the TV for the stream's own rate, so movement stays even. Does nothing unless Match Content is on for the Apple TV.
    private func matchScreen() {
        guard !rateKnown, app.preferences.matchRate, vlc.hasVideoOut, let media = vlc.media else { return }
        let video = media.tracksInformation.compactMap { $0 as? [String: Any] }
            .first { $0[VLCMediaTracksInformationType] as? String == VLCMediaTracksInformationTypeVideo }
        let top = (video?[VLCMediaTracksInformationFrameRate] as? NSNumber)?.doubleValue ?? 0
        let bottom = (video?[VLCMediaTracksInformationFrameRateDenominator] as? NSNumber)?.doubleValue ?? 0
        if bottom > 0, let rate = ScreenRate.fitting(top / bottom) {
            rateKnown = true
            show(at: rate)
            return
        }
        // Some streams don't say. Count for a while, starting over whenever pictures were dropped.
        let stats = media.statistics, now = Date()
        guard let count, stats.lostPictures == count.lost, !buffering else { self.count = (now, stats.displayedPictures, stats.lostPictures); return }
        let gone = now.timeIntervalSince(count.at)
        guard gone > 10 else { return }
        rateKnown = true
        guard let rate = ScreenRate.counted(Double(stats.displayedPictures - count.shown) / gone) else { return }
        // A guess isn't worth a black moment when the TV is already there.
        if screenRate == nil, let window = surface.window, window.screen.maximumFramesPerSecond == Int(rate.rounded()) { return }
        show(at: rate)
    }

    private func show(at rate: Float) {
        guard rate != screenRate, let window = surface.window else { return }
        // Noted before anything is asked of the TV, so a crash here is blamed on the right thing.
        Trail.risk(.frameRate, for: 10)
        // Only there when AVKit is loaded.
        guard window.responds(to: Selector(("avDisplayManager"))) else { return }
        let screen = window.avDisplayManager
        guard screen.isDisplayCriteriaMatchingEnabled else { return }
        // VLC draws in the ordinary color range, so that is what the TV is told.
        let colors: [CFString: Any] = [
            kCMFormatDescriptionExtension_ColorPrimaries: kCMFormatDescriptionColorPrimaries_ITU_R_709_2,
            kCMFormatDescriptionExtension_TransferFunction: kCMFormatDescriptionTransferFunction_ITU_R_709_2,
            kCMFormatDescriptionExtension_YCbCrMatrix: kCMFormatDescriptionYCbCrMatrix_ITU_R_709_2,
        ]
        var format: CMVideoFormatDescription?
        CMVideoFormatDescriptionCreate(allocator: kCFAllocatorDefault, codecType: kCMVideoCodecType_H264, width: 1920, height: 1080,
                                       extensions: colors as CFDictionary, formatDescriptionOut: &format)
        guard let format else { return }
        Trail.mark(.frameRate)
        Trail.mark(.watching, after: 10)
        screen.preferredDisplayCriteria = AVDisplayCriteria(refreshRate: rate, formatDescription: format)
        self.screen = screen
        screenRate = rate
    }

    // MARK: Picture and sound

    /// Puts the player's settings to work. Some only take hold once there is a picture, so this runs then too.
    func dress() {
        guard !Demo.isOn else { return }
        let s = app.preferences.player
        if let cast {
            cast.shape(s.shape == .fill ? .resizeAspectFill : s.shape == .stretch ? .resize : .resizeAspect)
            return
        }
        Self.with(s.shape.crop) { vlc.videoCropGeometry = $0 }
        Self.with(s.shape.aspect) { vlc.videoAspectRatio = $0 }

        let filter = vlc.adjustFilter
        if s.look != .standard || filter.isEnabled {
            let v = s.look.values
            filter.contrast.value = NSNumber(value: v.contrast)
            filter.brightness.value = NSNumber(value: v.brightness)
            filter.saturation.value = NSNumber(value: v.saturation)
            filter.gamma.value = NSNumber(value: v.gamma)
            filter.isEnabled = s.look != .standard
        }
        switch s.smoothing {
        case .automatic: if smoothingChanged { vlc.setDeinterlace(.auto, withFilter: "blend") } // Automatic is where VLC starts.
        case .on: vlc.setDeinterlaceFilter("blend"); smoothingChanged = true
        case .off: vlc.setDeinterlaceFilter(nil); smoothingChanged = true
        }

        if let bands = s.tone.bands {
            let equalizer = VLCAudioEqualizer()
            equalizer.preAmplification = 12 // What VLC itself uses for an unchanged volume.
            for (band, gain) in zip(equalizer.bands, bands) { band.amplification = gain }
            vlc.equalizer = equalizer
        } else if vlc.equalizer != nil {
            vlc.equalizer = nil
        }
        let audio: VLCAudio? = vlc.audio
        audio?.volume = s.loudness.volume

        // Not in VLCKit's public header; VLC's own iPhone app sets it the same way.
        let size = Selector(("setTextRendererFontSize:"))
        if vlc.responds(to: size) { vlc.perform(size, with: NSNumber(value: s.textSize.lines)) }
    }

    private static func with(_ text: String?, _ use: (UnsafeMutablePointer<CChar>?) -> Void) {
        guard let text else { use(nil); return }
        text.withCString { use(UnsafeMutablePointer(mutating: $0)) }
    }

    private func readFacts() {
        guard showsFacts, let media = vlc.media else { return }
        if let lastCount, Date().timeIntervalSince(lastCount.at) < 2 { return }
        var found: [(name: String, value: String)] = []
        let tracks = media.tracksInformation.compactMap { $0 as? [String: Any] }
        func number(_ track: [String: Any], _ key: String) -> Int { (track[key] as? NSNumber)?.intValue ?? 0 }
        func codec(_ track: [String: Any]) -> String { StreamFacts.codec((track[VLCMediaTracksInformationCodec] as? NSNumber)?.uint32Value ?? 0) }
        let stats = media.statistics, now = Date()

        let size = vlc.videoSize
        if size.height > 0 { found.append(("Picture", "\(Int(size.width)) × \(Int(size.height))")) }
        if let video = tracks.first(where: { $0[VLCMediaTracksInformationType] as? String == VLCMediaTracksInformationTypeVideo }) {
            found.append(("Video", codec(video)))
        }
        if let audio = tracks.first(where: { $0[VLCMediaTracksInformationType] as? String == VLCMediaTracksInformationTypeAudio
            && number($0, VLCMediaTracksInformationId) == Int(vlc.currentAudioTrackIndex) }) {
            found.append(("Sound", "\(codec(audio)), \(StreamFacts.channels(number(audio, VLCMediaTracksInformationAudioChannelsNumber)))"))
        }
        if let last = lastCount {
            let gone = now.timeIntervalSince(last.at)
            if gone > 0, stats.displayedPictures > last.pictures {
                found.append(("Frames", "\(Int((Double(stats.displayedPictures - last.pictures) / gone).rounded())) per second"))
            }
            if let rate = StreamFacts.rate(bytes: Int(stats.readBytes &- last.bytes), over: gone) { found.append(("Speed", rate)) }
        }
        if let screenRate { found.append(("Screen", "\(String(format: "%g", Double(screenRate))) Hz")) }
        found.append(("Dropped", "\(stats.lostPictures) frames"))
        facts = found
        lastCount = (now, stats.readBytes, stats.displayedPictures)
    }

    private func tick() {
        // One more tick can come after closing. It must not bring the stream back.
        guard !closed else { return }
        if let sleepAt, Date() > sleepAt { app.dozing = true; finished = true; return }
        let idle = app.preferences.idleHours
        if idle > 0, !paused, Date().timeIntervalSince(touched) > Double(idle) * 3600 { app.dozing = true; finished = true; return }
        guard !Demo.isOn, !paused, failure == nil, retry == nil else { return }
        if let cast { tick(cast); return }
        // VLC can still report the previous stream's ending just after a new one is opened.
        let settled = Date().timeIntervalSince(openedAt) > 1.5
        switch vlc.state {
        case .ended where settled:
            let nearEnd = duration > 0 && Double(seconds) > Double(duration) * 0.95
            if item.isLive || !nearEnd { reconnect() } else { advance() }
            return
        case .error where settled:
            reconnect()
            return
        default:
            break
        }

        let time = vlc.time.intValue
        if time != lastTime, vlc.isPlaying {
            lastTime = time
            lastMove = Date()
            buffering = false
            if steadySince == nil { steadySince = Date() }
            if let steadySince, Date().timeIntervalSince(steadySince) > 15 { attempt = 0 }
            if seekTarget == nil, time > 0 { seconds = Int(time / 1000) }
            if let length = vlc.media?.length.intValue, length > 0 { duration = Int(length / 1000) }
            // Radio never has a picture.
            if !hasPicture, vlc.hasVideoOut || Date().timeIntervalSince(steadySince ?? Date()) > 3 { hasPicture = true }
            readTracks()
            if !dressed, vlc.hasVideoOut { dressed = true; dress(); Trail.mark(.watching) }
            if let steadySince, Date().timeIntervalSince(steadySince) > 2, looksHDR() {
                HDRMemory.note(item, true)
                open(at: nil)
                return
            }
            matchScreen()
            readFacts()
            if vlc.rate != speed { vlc.rate = speed }
        } else {
            let still = Date().timeIntervalSince(lastMove)
            if still > 1.5 { buffering = true; steadySince = nil }
            if still > (item.isLive ? 12 : 30) { reconnect() }
        }
        if Date().timeIntervalSince(lastSave) > 15 { save() }
    }

    private func reconnect() {
        attempt += 1
        buffering = true
        if backups, attempt > 2 {
            tried.insert(item.id)
            if let next = queue.firstIndex(where: { !tried.contains($0.id) }) { switchTo(next); return }
        }
        if !backups, item.isLive, attempt > 2 {
            // This copy is down. The next one may not be.
            tried.insert(item.id)
            if let next = app.versions(of: item).first(where: { !tried.contains($0.id) }) { swap(to: next); return }
        }
        guard attempt <= Reconnect.maxAttempts else {
            vlc.stop()
            buffering = false
            failure = "The stream isn't responding. It may be offline, or another device may be using your connection."
            return
        }
        let resumeAt = item.isLive ? nil : seconds
        retry = Task { [weak self, attempt] in
            try? await Task.sleep(for: .seconds(Reconnect.delay(attempt: attempt)))
            guard !Task.isCancelled, let self else { return }
            self.retry = nil
            if !self.paused { self.open(at: resumeAt) }
        }
    }

    private func advance() {
        app.forget(item)
        if hasNext && app.preferences.autoplayNext { switchTo(index + 1) } else { finished = true }
    }

    private func save() {
        lastSave = Date()
        app.progress(item, seconds: seconds, duration: duration)
    }

    private func readTracks() {
        audioTracks = tracks(vlc.audioTrackIndexes, vlc.audioTrackNames).filter { $0.id >= 0 }
        subtitleTracks = tracks(vlc.videoSubTitlesIndexes, vlc.videoSubTitlesNames)
        audioTrack = vlc.currentAudioTrackIndex
        subtitleTrack = vlc.currentVideoSubTitleIndex
        if app.preferences.captions, !captioned, !choseText, let first = subtitleTracks.first(where: { $0.id >= 0 }) {
            captioned = true
            if subtitleTrack < 0 { vlc.currentVideoSubTitleIndex = first.id; subtitleTrack = first.id }
        }
        readChapters()
    }

    private func readChapters() {
        guard !item.isLive, chapters.isEmpty, duration > 0 else { return }
        let found = vlc.chapterDescriptions(ofTitle: vlc.currentTitleIndex).compactMap { entry -> Int? in
            guard let offset = (entry as? [AnyHashable: Any])?[VLCChapterDescriptionTimeOffset] as? NSNumber else { return nil }
            return offset.intValue / 1000
        }
        if found.count > 1 { chapters = found.sorted() }
    }

    private func tracks(_ ids: [Any], _ names: [Any]) -> [Track] {
        zip(ids, names).compactMap { id, name in
            guard let id = (id as? NSNumber)?.int32Value else { return nil }
            return Track(id: id, name: id < 0 ? "Off" : "\(name)")
        }
    }
}
