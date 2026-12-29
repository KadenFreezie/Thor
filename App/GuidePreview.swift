import SwiftUI
import AVFoundation
import TVVLCKit

/// The small picture in the guide's corner. It becomes the player's when its channel is opened, and gets the player's back afterwards.
@MainActor @Observable
final class GuidePreview {
    private(set) var surface: UIView { didSet { canvas = surface } }
    /// The same, for when this object goes away.
    @ObservationIgnored private var canvas: UIView
    /// "1080p" once there is a picture, nil until then.
    private(set) var quality: String?
    /// The channel comes from the player, so its recording is worth holding on to.
    @ObservationIgnored private(set) var kept = false

    /// Made when first needed: SwiftUI makes and drops this object every time the page around the guide is redrawn.
    @ObservationIgnored private var vlc: VLCMediaPlayer?
    @ObservationIgnored private var muted = false
    @ObservationIgnored private var watcher: Task<Void, Never>?
    /// The entry in the guide, and the copy of the channel that plays for it.
    @ObservationIgnored private var channel: String?
    @ObservationIgnored private var item: Playable?
    @ObservationIgnored private var recorder: LiveRecorder?
    @ObservationIgnored private var local: LocalStream?
    @ObservationIgnored private var place = LivePlace()
    @ObservationIgnored private var log = BigPlays()
    /// How often the channel on show was asked for again.
    @ObservationIgnored private var tries = 0

    init() {
        let view = Self.stage()
        surface = view
        canvas = view
    }

    deinit {
        watcher?.cancel()
        if let vlc { VLCDisposal.free(vlc, drawingIn: canvas) }
        local?.stop()
        recorder?.letGo()
    }

    private static func stage() -> UIView {
        let view = UIView()
        view.backgroundColor = .black
        return view
    }

    /// The picture's quality, if it is this channel's: right after moving on, the last one still plays.
    func measured(for entry: Playable) -> String? { channel == entry.id ? quality : nil }

    /// The channel that has a stream open for this.
    var entry: Playable? { recorder != nil || vlc?.media != nil && channel != nil ? item : nil }

    // MARK: Commands

    func play(_ entry: Playable, app: AppModel) {
        guard entry.id != channel else { return }
        let found = app.collect(entry, copies: true)
        stop(app, keep: app.hasRoom(entry))
        app.preview = self
        channel = entry.id
        tries = 0
        item = found?.item ?? entry
        if Demo.isOn { quality = "1080p"; return }
        muted = !app.preferences.previewAllSound && !isHeard(entry, app)
        LaunchSound.stop()
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        try? AVAudioSession.sharedInstance().setActive(true)
        Trail.mark(.preview)
        if let found {
            kept = true
            recorder = found.recorder
            place = found.place
            log = found.log
            if let running = found.vlc, let view = found.surface {
                if let vlc { VLCDisposal.free(vlc, drawingIn: surface) }
                vlc = running
                surface = view
                local = found.local
                mix(running)
                watch(app)
            } else if let recorder { listen(to: recorder, app) }
            return
        }
        app.makeRoom(for: entry)
        // A recording may have the plan's only stream. Then its own channel is shown from what it writes down, and no other.
        if app.streamsLeft(entry) < 1, let shared = app.recordings.feed(of: entry) {
            shared.join()
            recorder = shared
            listen(to: shared, app)
            return
        }
        guard app.recordingInTheWay(of: entry) == nil, let url = app.streamURL(entry, attempt: 0) else { return }
        if app.canKeep(entry, url), let new = LiveRecorder(url) {
            recorder = new
            listen(to: new, app)
        } else { run(url, app) }
    }

    /// Lets the channel go. One that came from the player can go on recording for a while: `keep` says whether there is a stream to spare.
    func stop(_ app: AppModel, keep: Bool) {
        if keep, kept, let item, let recorder, recorder.state == .recording {
            app.carry(Carried(item, recorder: recorder, local: local, place: place, log: log, picture: nil))
            self.recorder = nil
            local = nil
        }
        end()
    }

    /// Always called before the full player opens: the channel goes over as it is, or ends to free its stream.
    func handOver(_ entry: Playable, to app: AppModel) {
        guard channel == entry.id, let item, !Demo.isOn else { stop(app, keep: app.hasRoom(entry)); return }
        let running = vlc != nil && quality != nil
        guard running || recorder != nil else { end(); return }
        let next = Carried(item, recorder: recorder, local: local, place: place, log: log, picture: running ? (vlc!, surface) : nil)
        next.entry = entry.id
        if running {
            vlc = nil
            surface = Self.stage()
        }
        recorder = nil
        local = nil
        end()
        app.carry(next)
    }

    func end() {
        watcher?.cancel()
        watcher = nil
        if channel != nil { vlc?.stop(); Trail.mark(.browsing, after: 3) }
        local?.stop()
        local = nil
        recorder?.letGo()
        recorder = nil
        place = LivePlace()
        log = BigPlays()
        channel = nil
        item = nil
        quality = nil
        kept = false
    }

    // MARK: Playing

    /// The channel that was just watched, or a copy of it.
    private func isHeard(_ entry: Playable, _ app: AppModel) -> Bool {
        guard let heard = app.heard else { return false }
        return heard.id == entry.id || heard.id == item?.id || app.versions(of: entry).contains { $0.id == heard.id }
    }

    /// Muted rather than opened without sound, so that the player can take the picture over as it is.
    private func mix(_ vlc: VLCMediaPlayer) {
        let audio: VLCAudio? = vlc.audio
        audio?.isMuted = muted
    }

    private func listen(to recorder: LiveRecorder, _ app: AppModel) {
        watcher = Task { [weak self] in
            while recorder.state == .opening {
                try? await Task.sleep(for: .milliseconds(40))
                if Task.isCancelled { return }
            }
            guard let self, self.recorder === recorder, let item = self.item else { return }
            switch recorder.state {
            case .unsuited:
                app.unkept.insert(item.id)
                self.recorder = nil
                recorder.letGo()
                if let url = app.streamURL(item, attempt: 0) { self.run(url, app) }
            case .failed:
                self.recorder = nil
                recorder.letGo()
                // Where a plan allows one stream, the provider can still be busy ending the last one.
                guard self.tries < 2 else { return }
                self.tries += 1
                self.place = LivePlace()
                self.log = BigPlays()
                try? await Task.sleep(for: .seconds(2))
                guard !Task.isCancelled, let url = app.streamURL(item, attempt: 0), let again = LiveRecorder(url) else { return }
                self.recorder = again
                self.listen(to: again, app)
            default:
                let buffer = recorder.buffer, lead = Double(app.preferences.buffer.milliseconds) / 1000 + 1
                let live = self.place.atLive, from = self.place.watched == 0 ? 0 : live ? buffer.status.end - lead : self.place.position
                let mark = buffer.mark(at: from) ?? LiveBuffer.Mark(time: 0, offset: 0)
                guard let local = LocalStream(buffer, from: mark.offset) else { return }
                self.local = local
                self.place.start(at: mark.time, live: live)
                self.run(local.url, app)
            }
        }
    }

    private func run(_ url: URL, _ app: AppModel) {
        let media = VLCMedia(url: url)
        // What the player uses, since it may get this picture.
        media.addOption(":network-caching=\(app.preferences.buffer.milliseconds)")
        if local == nil { media.addOption(":http-reconnect") }
        media.follow(app.preferences)
        let vlc = self.vlc ?? VLCMediaPlayer()
        self.vlc = vlc
        vlc.drawable = surface
        vlc.media = media
        mix(vlc)
        vlc.play()
        watch(app)
    }

    private func watch(_ app: AppModel) {
        watcher?.cancel()
        look(app)
        watcher = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(600))
                guard !Task.isCancelled, let self else { return }
                self.look(app)
            }
        }
    }

    private func look(_ app: AppModel) {
        guard let vlc else { return }
        if let recorder, local != nil {
            let status = recorder.buffer.status
            place.follow(Double(vlc.time.intValue) / 1000, start: status.start, end: status.end)
        }
        let height = Int(vlc.videoSize.height)
        let next = vlc.hasVideoOut && height > 0 ? Self.label(height) : nil
        if next != quality { quality = next }
        if next != nil, let item { app.saw(item, lines: height) }
    }

    private static func label(_ height: Int) -> String {
        switch height {
        case 2000...: return "4K"
        case 1000..<2000: return "1080p"
        case 700..<1000: return "720p"
        default: return "SD"
        }
    }
}
