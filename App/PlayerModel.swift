import SwiftUI
import AVFoundation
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
    private(set) var failure: String?
    private(set) var finished = false
    private(set) var audioTracks: [Track] = []
    private(set) var subtitleTracks: [Track] = []
    private(set) var audioTrack: Int32 = -1
    private(set) var subtitleTrack: Int32 = -1
    private(set) var speed: Float = 1
    /// Where each chapter starts, in seconds. Empty when the file has none.
    private(set) var chapters: [Int] = []

    static let speeds: [Float] = [0.75, 1, 1.25, 1.5, 2]

    @ObservationIgnored private let vlc = VLCMediaPlayer()
    @ObservationIgnored private let app: AppModel
    @ObservationIgnored private var ticker: Task<Void, Never>?
    @ObservationIgnored private var retry: Task<Void, Never>?
    @ObservationIgnored private var seeking: Task<Void, Never>?
    @ObservationIgnored private var seekTarget: Int?
    @ObservationIgnored private var attempt = 0
    @ObservationIgnored private let backups: Bool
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

    // MARK: Commands

    func switchTo(_ newIndex: Int) {
        guard queue.indices.contains(newIndex), newIndex != index else { return }
        save()
        index = newIndex
        begin(at: app.library.resumeSeconds(queue[newIndex]))
    }

    func zap(_ step: Int) {
        guard item.isLive, queue.count > 1 else { return }
        switchTo((index + step + queue.count) % queue.count)
    }

    func togglePause() {
        // Live streams can't really be paused: picking up again means rejoining the broadcast.
        if paused {
            paused = false
            lastMove = Date()
            if item.isLive { open(at: nil) } else { vlc.play() }
        } else {
            paused = true
            if item.isLive { vlc.stop() } else { vlc.pause(); save() }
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

    func choose(audio track: Track) { vlc.currentAudioTrackIndex = track.id; audioTrack = track.id }
    func choose(subtitle track: Track) { vlc.currentVideoSubTitleIndex = track.id; subtitleTrack = track.id }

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
        save()
        ticker?.cancel()
        retry?.cancel()
        seeking?.cancel()
        vlc.stop()
        vlc.drawable = nil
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
        failure = nil
        audioTracks = []
        subtitleTracks = []
        chapters = []
        speed = 1
        if item.isLive { app.watched(item) }
        open(at: start)
    }

    private func open(at start: Int?) {
        buffering = true
        lastTime = -1
        lastMove = Date()
        openedAt = Date()
        steadySince = nil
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
        let media = VLCMedia(url: url)
        media.addOption(":network-caching=\(max(app.preferences.buffer.milliseconds, item.isLive ? 0 : 3000))")
        media.addOption(":http-reconnect")
        if let start, start > 0 { media.addOption(":start-time=\(start)") }
        vlc.media = media
        vlc.play()
    }

    private func tick() {
        guard !Demo.isOn, !paused, failure == nil, retry == nil else { return }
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
            readTracks()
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
