import SwiftUI
import ThorEngine
#if os(tvOS)
import TVVLCKit
#else
import MobileVLCKit
#endif

/// One picture among several.
@MainActor @Observable
final class MultiTile: Identifiable {
    nonisolated let id = UUID()
    let item: Playable
    let surface = UIView()
    private(set) var waiting = true
    private(set) var failed = false
    var sound: Bool { didSet { mix() } }

    @ObservationIgnored private let vlc = VLCMediaPlayer()
    /// AetherEngine, where Settings picks it and it can play this channel.
    @ObservationIgnored private var engine: EnginePlayer?
    /// It gave up on this one, so VLC plays it.
    @ObservationIgnored private var skipsAether = false
    /// How many pictures the engine plays. A crash meanwhile puts Multiview back on VLC.
    private static var engines = 0
    @ObservationIgnored private let app: AppModel
    @ObservationIgnored private var ticker: Task<Void, Never>?
    @ObservationIgnored private var attempt = 0
    @ObservationIgnored private var lastTime: Int32 = -1
    @ObservationIgnored private var lastMove = Date()
    @ObservationIgnored private var steadySince: Date?

    init(_ item: Playable, sound: Bool, app: AppModel) {
        self.item = item
        self.sound = sound
        self.app = app
        surface.backgroundColor = .black
        guard !Demo.isOn else { waiting = false; return }
        vlc.drawable = surface
        open()
        ticker = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(300))
                guard let self else { return }
                self.tick()
            }
        }
    }

    deinit {
        if let engine { Task { @MainActor in Self.end(engine) } }
        VLCDisposal.free(vlc, drawingIn: surface)
    }

    func open() {
        guard let url = app.streamURL(item, attempt: attempt) else { failed = true; waiting = false; return }
        failed = false
        waiting = true
        lastTime = -1
        lastMove = Date()
        steadySince = nil
        vlc.stop()
        if !skipsAether, PlayerModel.usesAether(item, app), !EngineMemory.needsVLC("multiview"), openAether(url) { return }
        endAether()
        let media = VLCMedia(url: url)
        media.addOption(":network-caching=\(max(app.preferences.buffer.milliseconds, 1500))")
        media.addOption(":http-reconnect")
        media.follow(app.preferences)
        vlc.media = media
        vlc.play()
    }

    private func openAether(_ url: URL) -> Bool {
        guard let player = engine ?? EnginePlayer() else { return false }
        if engine == nil {
            engine = player
            Self.engines += 1
            Trail.hold(.aetherMultiview)
            player.view.frame = surface.bounds
            player.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            surface.addSubview(player.view)
        }
        StereoSound.use(false)
        var plan = PlayerModel.plan(item, app, matching: false, soundDelay: app.preferences.player.soundDelay)
        // Several at once: no TV mode of its own, nothing kept to go back in, and no more work than a small picture needs.
        plan.secondary = true
        plan.rewind = nil
        plan.upscale = false
        plan.smooth = false
        plan.lines = 720
        mix()
        player.open(url, plan)
        return true
    }

    private func endAether() {
        guard let engine else { return }
        self.engine = nil
        Self.end(engine)
    }

    private static func end(_ engine: EnginePlayer) {
        engine.stop()
        engine.view.removeFromSuperview()
        engines -= 1
        if engines == 0 { Trail.release(.aetherMultiview) }
    }

    func tryAgain() { attempt = 0; skipsAether = false; open() }

    func close() {
        ticker?.cancel()
        ticker = nil
        guard !Demo.isOn else { return }
        vlc.stop()
        endAether()
    }

    private func tick() {
        guard ticker != nil, !failed else { return }
        if let engine { tick(engine); return }
        let time = vlc.time.intValue
        if vlc.isPlaying, time != lastTime {
            lastTime = time
            lastMove = Date()
            if waiting, vlc.hasVideoOut { waiting = false }
            // Hiccups hours apart mustn't add up to giving up.
            if steadySince == nil { steadySince = Date() }
            if let steadySince, Date().timeIntervalSince(steadySince) > 15 { attempt = 0 }
            mix()
            return
        }
        let still = Date().timeIntervalSince(lastMove)
        if still > 2 { waiting = true; steadySince = nil }
        guard still > (vlc.state == .error || vlc.state == .ended ? 3 : 14) else { return }
        attempt += 1
        if attempt > 4 {
            vlc.stop()
            failed = true
            waiting = false
        } else {
            open()
        }
    }

    private func tick(_ engine: EnginePlayer) {
        let status = engine.status
        var lost = false
        switch status.state {
        case .playing:
            lastMove = Date()
            if waiting, status.hasPicture { waiting = false }
            if steadySince == nil { steadySince = Date() }
            if let steadySince, Date().timeIntervalSince(steadySince) > 15 { attempt = 0 }
            mix()
            return
        case .paused: engine.play()
        case .failed: lost = true
        case .opening, .waiting, .ended: break
        }
        let still = Date().timeIntervalSince(lastMove)
        if still > 2 { waiting = true; steadySince = nil }
        guard lost || still > 15 else { return }
        // Once more with the engine, then it is VLC's turn.
        attempt += 1
        if attempt > 1 {
            testLog("Multiview: \(item.title), AetherEngine stopped. VLC takes over")
            skipsAether = true
            attempt = 0
        }
        endAether()
        open()
    }

    /// Only one picture is heard. The others have their sound track switched off, which also saves the work of decoding it.
    private func mix() {
        if let engine { engine.volume = sound ? 1 : 0; return }
        guard !Demo.isOn, let first = vlc.audioTrackIndexes.compactMap({ ($0 as? NSNumber)?.int32Value }).first(where: { $0 >= 0 }) else { return }
        let current = vlc.currentAudioTrackIndex
        if sound, current < 0 { vlc.currentAudioTrackIndex = first }
        if !sound, current >= 0 { vlc.currentAudioTrackIndex = -1 }
    }
}
