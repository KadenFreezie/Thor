import SwiftUI
import AVFoundation
import TVVLCKit

/// The small picture in the guide's corner.
@MainActor @Observable
final class GuidePreview {
    let surface = UIView()
    /// "1080p" once there is a picture, nil until then.
    private(set) var quality: String?

    /// Made when first needed: SwiftUI makes and drops this object every time the page around the guide is redrawn.
    @ObservationIgnored private var vlc: VLCMediaPlayer?
    @ObservationIgnored private var watcher: Task<Void, Never>?
    @ObservationIgnored private var channel: String?

    init() { surface.backgroundColor = .black }

    deinit { if let vlc { VLCDisposal.free(vlc, drawingIn: surface) } }

    func play(_ item: Playable, app: AppModel) {
        guard item.id != channel else { return }
        stop()
        channel = item.id
        if Demo.isOn { quality = "1080p"; return }
        guard let url = app.streamURL(item, attempt: 0) else { return }
        let media = VLCMedia(url: url)
        media.addOption(":network-caching=1000")
        if app.preferences.previewSound {
            try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
            try? AVAudioSession.sharedInstance().setActive(true)
            if let codes = app.preferences.player.language.codes { media.addOption(":audio-language=\(codes)") }
        } else {
            media.addOption(":no-audio")
        }
        let vlc = self.vlc ?? VLCMediaPlayer()
        self.vlc = vlc
        vlc.drawable = surface
        vlc.media = media
        Trail.mark(.preview)
        vlc.play()
        watcher = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(700))
                guard !Task.isCancelled, let self, let vlc = self.vlc else { return }
                let height = Int(vlc.videoSize.height)
                self.quality = vlc.hasVideoOut && height > 0 ? Self.label(height) : nil
            }
        }
    }

    /// Always called before the full player opens: many plans allow only one stream at a time.
    func stop() {
        watcher?.cancel()
        watcher = nil
        if channel != nil { vlc?.stop(); Trail.mark(.browsing, after: 3) }
        channel = nil
        quality = nil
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
