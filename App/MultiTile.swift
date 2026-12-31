import SwiftUI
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

    deinit { VLCDisposal.free(vlc, drawingIn: surface) }

    func open() {
        guard let url = app.streamURL(item, attempt: attempt) else { failed = true; waiting = false; return }
        failed = false
        waiting = true
        lastTime = -1
        lastMove = Date()
        steadySince = nil
        vlc.stop()
        let media = VLCMedia(url: url)
        media.addOption(":network-caching=\(max(app.preferences.buffer.milliseconds, 1500))")
        media.addOption(":http-reconnect")
        media.follow(app.preferences)
        vlc.media = media
        vlc.play()
    }

    func tryAgain() { attempt = 0; open() }

    func close() {
        ticker?.cancel()
        ticker = nil
        guard !Demo.isOn else { return }
        vlc.stop()
    }

    private func tick() {
        guard ticker != nil, !failed else { return }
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

    /// Only one picture is heard. The others have their sound track switched off, which also saves the work of decoding it.
    private func mix() {
        guard !Demo.isOn, let first = vlc.audioTrackIndexes.compactMap({ ($0 as? NSNumber)?.int32Value }).first(where: { $0 >= 0 }) else { return }
        let current = vlc.currentAudioTrackIndex
        if sound, current < 0 { vlc.currentAudioTrackIndex = first }
        if !sound, current >= 0 { vlc.currentAudioTrackIndex = -1 }
    }
}
