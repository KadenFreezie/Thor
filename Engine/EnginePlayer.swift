import AVFoundation
import Combine
import UIKit
import VideoToolbox
// Internal, so that Thor itself never has to know the engine or the libraries behind it.
internal import AetherEngine

/// Plays live channels, movies and episodes with AetherEngine: Apple's own player for what it can take, the engine's decoders for the rest.
///
/// This lives in a framework of its own. VLC and AetherEngine each bring their own FFmpeg, and linked into the app
/// side by side one would end up calling the other's.
@MainActor
public final class EnginePlayer {
    @frozen public enum State: Equatable, Sendable {
        case opening, playing, waiting, paused
        /// A film came to its end. A channel that ends has failed.
        case ended
        /// It stopped, or never came. The text is for the log, not for the viewer.
        case failed(String)
    }

    /// How to play a channel or a film.
    public struct Plan: Sendable {
        /// Seconds that can be gone back in. Nil keeps nothing.
        public var rewind: Double?
        /// Collect more before starting, for a slow connection.
        public var steady: Bool
        /// The plan allows a single stream at a time.
        public var alone: Bool
        /// The TV may be switched to the channel's own frame rate and range.
        public var matching: Bool
        public var languages: [String]
        /// Seconds. More is later.
        public var soundDelay: Double
        /// What the provider is told Thor is.
        public var agent = "Thor/1.0"
        public var mix = Mix()
        /// Makes a live picture of up to 1080 lines sharper and cleaner on a larger TV. Not HDR, and not past the sound: a channel
        /// with Dolby Atmos stays with Apple's decoders, which would lose it otherwise.
        public var upscale = Upscale.off
        /// Both layers of a Profile 7 FEL movie, at the price of Dolby Digital Plus Atmos.
        public var fullLayer = false
        /// Keeps TrueHD and DTS whole, for a receiver that takes multichannel PCM.
        public var lossless = false
        /// Where TrueHD Atmos and DTS:X place their sounds, such as "5.1.4". Nil leaves their height out.
        public var speakers: String?
        /// Dolby and DTS go to the receiver as they are.
        public var passthrough = false
        /// 1080i as 60 pictures a second. Otherwise as 30.
        public var smooth = true
        /// The most lines to ask for where a channel comes in several sizes. 0 is no limit.
        public var lines = 0
        /// A broadcast, rather than a film with a beginning and an end.
        public var live = true
        /// A small picture, or one of several: it leaves the TV's mode alone, and what is being told about what plays.
        public var secondary = false
        /// Where a film starts, in seconds.
        public var start: Double?
        /// What the place that has the film wants to hear. Goes before `agent`.
        public var headers: [String: String] = [:]
        /// Subtitles that come as files of their own.
        public var texts: [(name: String, url: URL)] = []

        public init(rewind: Double?, steady: Bool, alone: Bool, matching: Bool, languages: [String], soundDelay: Double) {
            self.rewind = rewind
            self.steady = steady
            self.alone = alone
            self.matching = matching
            self.languages = languages
            self.soundDelay = soundDelay
        }
    }

    /// How much is done to a soft picture, on the GPU: scaled up to the TV, and from light to strong cleaned and sharpened before that.
    @frozen public enum Upscale: Int, Sendable { case off, light, balanced, strong }

    /// What is done to the sound. Anything at all means that Dolby Atmos is played as ordinary surround.
    public struct Mix: Equatable, Sendable {
        /// How much louder voices are, in decibels.
        public var voices: Double
        /// How loud a quiet channel is made, in LUFS. Nil leaves it.
        public var target: Double?
        /// Loud moments softer, quiet ones louder.
        public var night: Bool
        /// Volume boost, in decibels.
        public var gain: Double
        /// The tone: an equalizer's ten bands in decibels, empty for none.
        public var bands: [Double]

        public init(voices: Double = 0, target: Double? = nil, night: Bool = false, gain: Double = 0, bands: [Double] = []) {
            self.voices = voices
            self.target = target
            self.night = night
            self.gain = gain
            self.bands = bands
        }
    }

    public struct Sound: Equatable, Sendable {
        public let id: Int
        public let language: String?
        public let codec: String
        public let channels: Int
        public let isAtmos: Bool
        /// What the file calls it. Nil where it doesn't.
        public let name: String?
        public let isCommentary: Bool
    }

    /// Subtitles to choose from.
    public struct Text: Equatable, Sendable {
        public let id: Int
        public let language: String?
        public let name: String?
        /// Only for what is said in another language than the rest.
        public let isForced: Bool
        /// Also tells noises, for those who can't hear them.
        public let isForDeaf: Bool
        public let isCommentary: Bool
        public let isDefault: Bool
    }

    public struct Chapter: Equatable, Sendable {
        public let name: String
        /// On the same clock as `seek`.
        public let start: Double
    }

    /// The middle of the picture, see `glance()`.
    public struct Glance: Sendable {
        public let width, height: Int
        /// Brightness only, one byte each, row by row.
        public let luma: [UInt8]
    }

    /// One subtitle that belongs on the picture now: words, or a picture of them.
    public struct Caption {
        public struct Run: Equatable, Sendable {
            public let text: String
            /// 0xRRGGBB. Nil leaves it to Thor.
            public let color: Int?
            public let isBold: Bool
            public let isItalic: Bool
            public let isUnderlined: Bool
        }
        public let id: Int
        public let runs: [Run]
        public let image: CGImage?
        /// Where the image goes, as parts of the film's picture. Can reach into the black bars.
        public let box: CGRect
        /// 1 to 9 as on a keypad, where the film wants the words somewhere else than at the bottom.
        public let corner: Int?
        /// The point that corner is at, as parts of the film's picture.
        public let point: CGPoint?
    }

    public struct Status: Sendable {
        public var state = State.opening
        public var hasPicture = false
        /// All on the same clock, in seconds. It only means something compared with itself.
        public var position = 0.0
        public var edge = 0.0
        public var oldest = 0.0
        public var atEdge = true
        public var canRewind = false
        /// "HDR10", "HLG" or "Dolby Vision". Nil for an ordinary picture.
        public var range: String?
        public var width = 0
        public var height = 0
        public var codec: String?
        public var interlaced = false
        public var frames: Double?
        public var sounds: [Sound] = []
        public var sound: Int?
        public var dropped: Int?
        /// Megabits per second.
        public var rate: Double?
        /// Seconds of broadcast that are ready.
        public var ahead: Double?
        /// What `Plan.upscale` comes to on this picture, which is less than was asked for where the Apple TV can't keep up. `.off` is a
        /// picture that is only scaled up. Nil while nothing is done to it.
        public var upscale: Upscale?
        /// Apple's player is showing it, rather than the engine's own decoders.
        public var native = false
        /// Seconds. 0 for a channel, and until a film's length is known.
        public var duration = 0.0
        public var chapters: [Chapter] = []
        /// How the sound gets to the TV, such as "TrueHD → EAC3 bridge". For the log.
        public var soundWay: String?
        public var texts: [Text] = []
        /// The subtitles that are on.
        public var text: Int?
        /// False where the place that has the film can't send it from the middle. Nil while that isn't known.
        public var canSeek: Bool?
    }

    private let core: Core

    /// Nil if the engine can't be set up on this Apple TV.
    public init?() {
        guard let core = try? Core() else { return nil }
        self.core = core
    }

    public static var version: String { AetherEngine.version }

    public var view: UIView { core.view }

    /// Also moves on from another channel, without the TV changing its mode in between.
    public func open(_ url: URL, _ plan: Plan) { core.open(url, plan) }
    /// Has to be called: until then the engine holds on to the connection.
    public func stop() { core.stop(keepingMode: false) }
    /// The same, with another film about to follow: the TV stays in the mode it is in.
    public func rest() { core.stop(keepingMode: true) }
    public func play() { core.play() }
    public func pause() { core.pause() }
    #if os(iOS)
    /// Picture in picture, on an iPhone and an iPad.
    public var pipPossible: Bool { core.pip?.isPossible ?? false }
    public var pipActive: Bool { core.pip?.isActive ?? false }
    /// The window opens by itself when the viewer leaves the app.
    public var pipAutomatic: Bool {
        get { core.pip?.canStartAutomaticallyFromInline ?? false }
        set { core.pip?.canStartAutomaticallyFromInline = newValue }
    }
    public func togglePip() {
        guard let pip = core.pip else { return }
        if pip.isActive { pip.stop() } else { pip.start() }
    }
    #endif
    public func go(to seconds: Double) { core.go(to: seconds) }
    public func goLive() { core.go(to: nil) }
    /// In a film. Unlike `go`, one that is paused stays paused.
    public func seek(to seconds: Double) { core.seek(to: seconds) }
    /// Up to 2.
    public func setRate(_ rate: Float) { core.setRate(rate) }
    /// Nil switches them off.
    public func choose(text id: Int?) { if let id { core.engine.selectSubtitleTrack(index: id) } else { core.engine.clearSubtitle() } }
    /// Seconds. More is later. Belongs to what is playing, so opening something else ends it.
    public func add(text url: URL) { core.add(text: url) }

    /// Hears the dialogue channel for a while: how loud it was in each step of the film, `step` seconds long.
    public func listen(step: Double, enough: Int, patience: Double) async -> [Int: Float] { await core.listen(step: step, enough: enough, patience: patience) }

    /// When each line of the subtitles that are read comes and goes, as their file has it.
    public var textTimes: [(from: Double, to: Double)] { core.textTimes }

    /// The film's own loudness, from 0 to 1: turned down while something speaks over it.
    public var volume: Float {
        get { core.volume }
        set { core.volume = newValue }
    }

    public func shift(text seconds: Double) { core.shift(text: seconds) }
    /// The subtitles for this very moment.
    public var captions: [Caption] { core.captions }
    /// The picture's width to its height, as it is meant to be seen. 0 while that isn't known.
    public var aspect: Double { core.aspect }
    public func choose(sound id: Int) { core.engine.selectAudioTrack(index: id) }
    /// Replaces the connection if the channel has sent nothing for so long. The channel goes on where it is.
    public func renew(ifSilentFor seconds: Double) -> Bool { core.engine.renewSilentLiveSource(after: seconds) }
    public func shift(sound seconds: Double) { core.engine.setAudioDelay(seconds) }
    /// Takes a moment, in which the picture stands still. Does nothing if it is the same as before.
    public func mix(_ mix: Mix) { core.engine.setAudioShaping(Core.shaping(mix)) }
    /// Another level for what is playing, without a pause. `.off` shows the picture as it was sent. Does nothing to a channel that was
    /// opened without it, see `canUpscale`. `again` also tries what was too slow before.
    public func upscale(_ level: Upscale, again: Bool = false) { core.upscale(level, again: again) }
    /// What is playing was opened with `Plan.upscale` on. Whether the picture is one for it only shows in `Status.upscale`.
    public var canUpscale: Bool { core.canUpscale }
    public func shape(_ gravity: AVLayerVideoGravity) { core.engine.videoGravity = gravity }
    public var status: Status { core.status }
    /// The middle of the picture on screen at its own size, for a look at how much detail is in it. It opens no connection.
    /// Nil where it can't be had, as with Dolby Vision, or while another channel opens.
    public func glance() async -> Glance? { await core.glance() }
    /// The last things the engine said about itself, for finding out why a channel didn't play. Without addresses and logins.
    public var notes: [String] { Notes.shared.last }
    /// What it said about `Plan.upscale` since this was last asked: whether it runs, why not, how long it takes and when it does less.
    /// At most a few lines for each channel.
    public func upscaleNews() -> [String] { Notes.shared.news() }
}

/// Listens to the engine's own log and keeps the end of it.
private final class Notes: @unchecked Sendable {
    static let shared = Notes()
    private let lock = NSLock()
    private var lines: [String] = []
    /// What a film's address is made of, for the parts that are too short for the engine to look for.
    private var hidden: [String] = []
    /// The lines about upscaling that weren't passed on yet, how many there were for this channel, and whether the last was a timing.
    private var fresh: [String] = [], told = 0, timed = false

    private init() { EngineLog.handler = { [weak self] in self?.add($0) } }

    var last: [String] { lock.withLock { lines } }
    func clear() { lock.withLock { lines = []; fresh = []; told = 0; timed = false } }
    func news() -> [String] { lock.withLock { defer { fresh = [] }; return fresh } }

    /// Without addresses, whoever they belong to.
    func clean(_ line: String) -> String {
        var line = EngineLog.redacted(line)
        for part in lock.withLock({ hidden }) { line = line.replacingOccurrences(of: part, with: "…") }
        guard line.contains("://") else { return line }
        return line.replacingOccurrences(of: "[A-Za-z]+://[^\\s\"')>]+", with: "…", options: .regularExpression)
    }

    private func add(_ line: String) {
        let line = clean(line)
        lock.withLock {
            lines.append(String(line.prefix(240)))
            if lines.count > 60 { lines.removeFirst(lines.count - 40) }
            guard line.contains("[Upscale]") else { return }
            // One timing after each change will do.
            let isTiming = line.contains("timing:")
            if told < 24, !(isTiming && timed) { fresh.append(String(line.prefix(220))); told += 1 }
            timed = isTiming
        }
    }

    /// The login is part of a channel's address. The engine leaves out what it is told to.
    func hide(_ url: URL) {
        for part in url.deletingLastPathComponent().pathComponents where part.count > 3 && part != "live" { EngineLog.registerSecret(part) }
    }

    /// A film can come from anywhere, with a key in any part of its address or in what is sent along.
    func hide(film plan: EnginePlayer.Plan, _ url: URL) {
        var parts: Set<String> = [], whole: Set<String> = []
        for one in [url] + plan.texts.map { $0.url } {
            if let host = one.host { parts.insert(host) }
            for part in one.pathComponents where part != "/" { parts.insert(part) }
            for item in URLComponents(url: one, resolvingAgainstBaseURL: false)?.queryItems ?? [] { if let value = item.value { parts.insert(value) } }
            for long in [one.path, one.path(percentEncoded: true), one.query ?? ""] where long.count > 3 { whole.insert(long) }
        }
        for (name, value) in plan.headers where name.lowercased() != "user-agent" { parts.insert(value) }
        for part in parts where part.count > 3 { EngineLog.registerSecret(part) }
        // The longest first, or a part of it would be all that goes.
        lock.withLock { hidden = whole.sorted { $0.count > $1.count } }
    }
}

@MainActor
private final class Core {
    let engine: AetherEngine
    let view = AetherPlayerView(frame: .zero)
    #if os(iOS)
    private(set) var pip: PictureInPictureSession?
    #endif
    private var listening: Set<AnyCancellable> = []
    private var loading: Task<Void, Never>?
    private var going: Task<Void, Never>?
    private var failure: String?
    /// A channel was asked for and the engine hasn't begun with it, so everything it says is still about the last one.
    private var asked = false
    /// The viewer paused.
    private var held = false
    private var lines = 0
    private var live = true
    /// Where a jump through a film is heading. Until it is there the engine can still tell the old place.
    private var target: Double?
    private var rate: Float = 1
    private var textDelay = 0.0
    private(set) var canUpscale = false

    static func shaping(_ mix: EnginePlayer.Mix) -> AudioShaping {
        AudioShaping(dialogueGainDB: mix.voices, compressor: mix.night ? AudioShaping.Compressor.night : nil, loudnessTargetLUFS: mix.target,
                     gainDB: mix.gain, bandsDB: mix.bands)
    }

    init() throws {
        engine = try AetherEngine()
        engine.logTag = "thor"
        // Without Apple's player screen nobody else does this, and only the engine knows when the TV is done switching.
        engine.nativeAudioSessionActivationEnabled = true
        engine.bind(view: view)
        #if os(iOS)
        if PictureInPictureSession.isSupported { pip = PictureInPictureSession(engine: engine) }
        #endif
        // The engine gave up on the connection and asks for a new one.
        engine.liveSourceReset
            // Taken in at once: a moment later it could be held against the next channel.
            .sink { [weak self] in
                guard Thread.isMainThread else { return }
                MainActor.assumeIsolated { if let self, !self.asked { self.failure = "The channel's connection ended" } }
            }
            .store(in: &listening)
    }

    func open(_ url: URL, _ plan: EnginePlayer.Plan) {
        loading?.cancel()
        going?.cancel()
        failure = nil
        asked = true
        held = false
        Notes.shared.clear()
        if plan.live { Notes.shared.hide(url) } else { Notes.shared.hide(film: plan, url) }
        lines = plan.lines
        live = plan.live
        target = nil
        // The engine keeps both for what comes next.
        if rate != 1 { setRate(1) }
        if textDelay != 0 { shift(text: 0) }
        var headers = plan.headers
        if !headers.keys.contains(where: { $0.lowercased() == "user-agent" }) { headers["User-Agent"] = plan.agent }
        var wanted = LoadOptions(
            httpHeaders: headers,
            matchContentEnabled: plan.matching,
            isLive: plan.live,
            dvrWindowSeconds: plan.live ? plan.rewind : nil,
            liveJoinProfile: plan.steady ? .standard : .fastZap,
            maxConcurrentSourceRequests: plan.alone ? 1 : nil,
            preferredAudioLanguages: plan.languages,
            audioDelaySeconds: plan.soundDelay
        )
        wanted.audioShaping = Self.shaping(plan.mix)
        wanted.sharedOutputRole = plan.secondary ? .secondary : .primary
        // Live only: a film never gets near the scaler, whatever the plan says.
        canUpscale = plan.live && plan.upscale != .off
        wanted.upscalesLowResolutionVideo = canUpscale
        #if os(tvOS)
        // 1080 lines as well, where most sports are. Not on a phone, where a 1080p picture has nothing to gain.
        wanted.upscalesFullHDVideo = canUpscale
        #endif
        // Only a better picture, never a worse sound.
        wanted.upscaleYieldsToAtmos = true
        upscale(canUpscale ? plan.upscale : .off, again: false)
        wanted.deinterlaceFieldRate = plan.smooth ? .field : .frame
        if !plan.live {
            // Thor shows no small pictures along the timeline, and they would take a connection of their own.
            wanted.generatesBackgroundScrubPreviews = false
            wanted.preferDualLayerDolbyVision = plan.fullLayer
            if plan.lossless { wanted.audioBridgeMode = .lossless }
            let layout = plan.speakers.flatMap { SpatialSpeakerLayout(rawValue: $0) }
            if let layout { wanted.objectAudioRendering = .render(layout) }
            if plan.passthrough {
                // TrueHD would need a part of tvOS that apps may not use.
                wanted.audioBitstreamPassthroughCodecs = [.ac3, .eac3, .dts, .dtsHD]
                // With speakers chosen, DTS:X gets its height here. Over this route it often arrives as plain DTS.
                wanted.audioBitstreamDecodesDTSX = layout != nil
            }
            wanted.externalSubtitles = plan.texts.map { ExternalSubtitleTrack(url: $0.url, name: $0.name) }
        }
        let options = wanted, start = plan.live ? nil : plan.start
        loading = Task { [weak self, engine] in
            guard !Task.isCancelled else { return }
            // From here to the engine letting go of the last channel nothing else gets a turn.
            self?.asked = false
            do {
                _ = try await engine.load(url: url, startPosition: start, options: options)
                guard !Task.isCancelled, let self else { return }
                // Asked for while it was still opening.
                if self.rate != 1 { engine.setRate(self.rate) }
                if !options.isLive, self.held { engine.pause() }
            } catch is CancellationError {
                // Another channel took over, which is no failure.
            } catch {
                guard !Task.isCancelled else { return }
                self?.failure = error.localizedDescription
            }
        }
    }

    func stop(keepingMode: Bool) {
        loading?.cancel()
        going?.cancel()
        engine.stop(resetDisplayCriteria: !keepingMode)
        failure = nil
        asked = false
        held = false
        target = nil
        rate = 1
    }

    func upscale(_ level: EnginePlayer.Upscale, again: Bool) {
        engine.setPictureEnhancement(PictureEnhancement(rawValue: level.rawValue) ?? .off, bypassed: level == .off, again: again)
    }

    func setRate(_ wanted: Float) {
        rate = wanted
        engine.setRate(wanted)
    }

    var textTimes: [(from: Double, to: Double)] { engine.subtitleCues.map { (from: $0.startTime, to: $0.endTime) } }

    func listen(step: Double, enough: Int, patience: Double) async -> [Int: Float] {
        let stream = engine.installAudioTap(channels: .dialogue)
        // Ends the stream where nothing comes, as on pause.
        let limit = Task { [engine] in
            try? await Task.sleep(for: .seconds(patience))
            if !Task.isCancelled { engine.removeAudioTap() }
        }
        var sums: [Int: (squares: Float, count: Int)] = [:]
        for await piece in stream {
            guard let samples = piece.buffer.floatChannelData?[0] else { continue }
            for i in 0..<Int(piece.buffer.frameLength) {
                let at = Int((piece.sourceTime + Double(i) / piece.buffer.format.sampleRate) / step)
                var sum = sums[at] ?? (0, 0)
                sum.squares += samples[i] * samples[i]
                sum.count += 1
                sums[at] = sum
            }
            if sums.count >= enough || Task.isCancelled { break }
        }
        limit.cancel()
        engine.removeAudioTap()
        return sums.mapValues { ($0.squares / Float($0.count)).squareRoot() }
    }

    var volume: Float {
        get { engine.volume }
        set { if engine.volume != newValue { engine.volume = newValue } }
    }

    /// A subtitle file found while the title plays.
    func add(text url: URL) { engine.selectSidecarSubtitle(url: url) }

    func shift(text seconds: Double) {
        textDelay = seconds
        // Where they come earlier, the engine has to read further ahead.
        engine.setSoftwareSubtitleDelay(seconds)
    }

    func seek(to seconds: Double) {
        going?.cancel()
        target = seconds
        going = Task { [weak self, engine] in
            await engine.seek(to: seconds)
            guard !Task.isCancelled, let self else { return }
            self.target = nil
            if self.held { engine.pause() } else { engine.play() }
        }
    }

    func play() {
        held = false
        engine.play()
    }

    func pause() {
        held = true
        engine.pause()
    }

    /// Nil is live.
    func go(to seconds: Double?) {
        going?.cancel()
        target = nil
        held = false
        going = Task { [weak self, engine] in
            if let seconds { await engine.seek(to: seconds) } else { await engine.seekToLiveEdge() }
            guard !Task.isCancelled, let self else { return }
            // Getting there takes a moment, in which the viewer may have paused.
            if self.held { engine.pause() } else { engine.play() }
        }
    }

    private var state: EnginePlayer.State {
        if let failure { return .failed(Notes.shared.clean(failure)) }
        // It would go on in silence.
        if engine.audioDelivery == .droppedNoPipeline { return .failed("The engine can't play this sound") }
        switch engine.playbackPhase {
        case .error(let message): return .failed(Notes.shared.clean(message))
        // A broadcast doesn't end. If it does, the connection did.
        case .ended: return live ? .failed("The channel's stream ended") : .ended
        case .idle, .loading: return .opening
        case .paused: return .paused
        case .seeking, .rebuffering, .stalled: return .waiting
        case .playing where target != nil: return .waiting
        case .playing: return hasPicture ? .playing : .opening
        }
    }

    /// Radio never has a picture.
    private var hasPicture: Bool { engine.hasFirstFrameReadyForDisplay || engine.videoRoute == .audio }

    /// Without the name the engine makes up where the file has none, such as "ENG (subrip)".
    private static func name(_ track: TrackInfo) -> String? {
        track.name.isEmpty || track.name.hasSuffix("(\(track.codec))") ? nil : track.name
    }

    var aspect: Double {
        guard engine.sourceVideoWidth > 0, engine.sourceVideoHeight > 0 else { return 0 }
        let pixel = engine.sourceVideoPixelAspectRatio
        return Double(engine.sourceVideoWidth) * (pixel > 0 ? pixel : 1) / Double(engine.sourceVideoHeight)
    }

    var captions: [EnginePlayer.Caption] {
        guard !asked, target == nil, engine.isSubtitleActive else { return [] }
        let moment = engine.clock.sourceTime - textDelay
        return engine.subtitleCues.filter { $0.startTime <= moment && moment < $0.endTime }.map { cue in
            var runs: [EnginePlayer.Caption.Run] = [], image: CGImage?, box = CGRect.zero
            switch cue.body {
            case .text(let text):
                runs = [.init(text: text, color: nil, isBold: false, isItalic: false, isUnderlined: false)]
            case .richText(let parts):
                runs = parts.map { part in
                    .init(text: part.text, color: part.color.map { Int($0.r) << 16 | Int($0.g) << 8 | Int($0.b) },
                          isBold: part.isBold, isItalic: part.isItalic, isUnderlined: part.isUnderlined)
                }
            case .image(let picture):
                image = picture.cgImage
                box = picture.position
                // The disc's own picture, which a film with its black bars cut off is only the middle of. As wide, but higher.
                let canvas = picture.canvasSize, width = CGFloat(engine.sourceVideoWidth), height = CGFloat(engine.sourceVideoHeight)
                if canvas.width > 0, canvas.height > 0, width > 0, height > 0 {
                    let share = width * canvas.height / canvas.width / height
                    box.origin.y = (1 - share) / 2 + box.origin.y * share
                    box.size.height *= share
                }
            }
            return EnginePlayer.Caption(id: cue.id, runs: runs, image: image, box: box, corner: cue.placement?.alignment, point: cue.placement?.position)
        }
    }

    func glance() async -> EnginePlayer.Glance? {
        guard !asked, let frame = await engine.captureDisplayedFrame() else { return nil }
        return await Task.detached(priority: .utility) { frame.pixelBuffer.flatMap(Self.middle) }.value
    }

    /// Without the edges, where logos, scores and tickers are drawn sharp on any picture.
    nonisolated private static func middle(of picture: CVPixelBuffer) -> EnginePlayer.Glance? {
        let width = CVPixelBufferGetWidth(picture), height = CVPixelBufferGetHeight(picture)
        var copy: CVPixelBuffer?, session: VTPixelTransferSession?
        // The decoder's own formats can be packed, which only this knows how to read.
        guard CVPixelBufferCreate(nil, width, height, kCVPixelFormatType_420YpCbCr8BiPlanarFullRange,
                                  [kCVPixelBufferIOSurfacePropertiesKey as String: [String: String]()] as CFDictionary, &copy) == kCVReturnSuccess, let copy,
              VTPixelTransferSessionCreate(allocator: nil, pixelTransferSessionOut: &session) == noErr, let session else { return nil }
        defer { VTPixelTransferSessionInvalidate(session) }
        guard VTPixelTransferSessionTransferImage(session, from: picture, to: copy) == noErr,
              CVPixelBufferLockBaseAddress(copy, .readOnly) == kCVReturnSuccess else { return nil }
        defer { CVPixelBufferUnlockBaseAddress(copy, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddressOfPlane(copy, 0) else { return nil }
        let row = CVPixelBufferGetBytesPerRowOfPlane(copy, 0)
        let left = width * 15 / 100, top = height * 20 / 100, across = width * 70 / 100, down = height * 58 / 100
        var luma: [UInt8] = []
        luma.reserveCapacity(across * down)
        for y in top..<top + down { luma.append(contentsOf: UnsafeRawBufferPointer(start: base + y * row + left, count: across)) }
        return EnginePlayer.Glance(width: across, height: down, luma: luma)
    }

    var status: EnginePlayer.Status {
        var now = EnginePlayer.Status()
        guard !asked else { return now }
        // A channel in several sizes is Apple's player's to choose from.
        if lines > 0, let item = engine.currentAVPlayerItem, Int(item.preferredMaximumResolution.height) != lines {
            item.preferredMaximumResolution = CGSize(width: lines * 16 / 9, height: lines)
        }
        now.state = state
        now.hasPicture = hasPicture
        let clock = engine.clock
        now.position = target ?? clock.currentTime
        now.atEdge = clock.isAtLiveEdge
        now.edge = clock.isAtLiveEdge ? clock.currentTime : max(clock.currentTime, clock.liveEdgeTime)
        now.oldest = min(clock.seekableLiveRange?.lowerBound ?? clock.currentTime, clock.currentTime)
        now.canRewind = clock.seekableLiveRange != nil
        switch engine.videoFormat {
        case .sdr: now.range = nil
        case .hdr10: now.range = "HDR10"
        case .hdr10Plus: now.range = "HDR10+"
        case .dolbyVision: now.range = "Dolby Vision"
        case .hlg: now.range = "HLG"
        }
        now.width = Int(engine.sourceVideoWidth)
        now.height = Int(engine.sourceVideoHeight)
        now.codec = engine.sourceVideoCodecName
        now.interlaced = engine.sourceVideoScan.isInterlaced
        now.sounds = engine.audioTracks.map {
            EnginePlayer.Sound(id: $0.id, language: $0.language, codec: $0.codec, channels: $0.channels, isAtmos: $0.isAtmos,
                              name: Self.name($0), isCommentary: $0.isCommentary)
        }
        now.sound = engine.activeAudioTrackIndex
        now.texts = engine.subtitleTracks.map {
            EnginePlayer.Text(id: $0.id, language: $0.language, name: Self.name($0), isForced: $0.isForced, isForDeaf: $0.isHearingImpaired,
                              isCommentary: $0.isCommentary, isDefault: $0.isDefault)
        }
        now.text = engine.activeSubtitleTrackIndex
        if !live {
            now.duration = engine.duration.isFinite ? max(0, engine.duration) : 0
            now.chapters = engine.mediaChapters.map { EnginePlayer.Chapter(name: $0.name, start: $0.startSeconds) }
            now.canSeek = engine.isSourceSeekable
        }
        now.soundWay = engine.activeAudioDecoder
        now.upscale = engine.runningPictureEnhancement.flatMap { EnginePlayer.Upscale(rawValue: $0.rawValue) }
        now.native = engine.videoRoute == .loopback || engine.videoRoute == .remoteBypass
        let facts = engine.diagnostics.liveTelemetry
        now.frames = facts?.observedFps ?? engine.sourceVideoFrameRate
        now.dropped = facts?.droppedFrameCount
        now.rate = facts?.averageBitrateMbps ?? facts?.instantBitrateMbps
        now.ahead = facts?.forwardBufferSeconds
        return now
    }
}
