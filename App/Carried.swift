import SwiftUI
import ThorEngine
#if os(tvOS)
import TVVLCKit
#else
import MobileVLCKit
#endif

/// A live channel on its way from the guide to the player or back: the recording, and the picture itself if it is still running.
/// Whoever collects it goes on where the other stopped. If nobody does, it ends with this object.
@MainActor
final class Carried {
    let item: Playable
    /// The entry in the guide it was opened from, which may be another copy of the channel.
    var entry: String?
    fileprivate(set) var vlc: VLCMediaPlayer?
    fileprivate(set) var surface: UIView?
    let recorder: LiveRecorder?
    fileprivate(set) var local: LocalStream?
    let place: LivePlace
    let log: BigPlays
    /// AetherEngine with the channel running, in place of VLC's picture. Its view goes where the next screen puts it.
    var engine: EnginePlayer?
    fileprivate var taken = false

    init(_ item: Playable, recorder: LiveRecorder?, local: LocalStream?, place: LivePlace, log: BigPlays, picture: (vlc: VLCMediaPlayer, surface: UIView)?) {
        self.item = item
        self.recorder = recorder
        self.local = picture == nil ? nil : local
        if picture == nil { local?.stop() }
        self.place = place
        self.log = log
        vlc = picture?.vlc
        surface = picture?.surface
    }

    convenience init(_ item: Playable, engine: EnginePlayer) {
        self.init(item, recorder: nil, local: nil, place: LivePlace(), log: BigPlays(), picture: nil)
        engine.view.removeFromSuperview()
        self.engine = engine
    }

    deinit {
        if let engine { Task { @MainActor in engine.stop() } }
        guard !taken else { return }
        if let vlc, let surface { VLCDisposal.free(vlc, drawingIn: surface) }
        local?.stop()
        recorder?.letGo()
    }

    /// Keeps recording, without a picture nobody sees.
    func dropPicture() {
        // At once, for the provider's sake: a plan may allow one stream only.
        engine?.stop()
        engine = nil
        if let vlc, let surface { VLCDisposal.free(vlc, drawingIn: surface) }
        vlc = nil
        surface = nil
        local?.stop()
        local = nil
    }

    func matches(_ other: Playable) -> Bool { item.id == other.id || entry == other.id }
}

extension AppModel {
    /// Hands a channel over. Its picture waits a moment for the next screen, its recording for ten minutes.
    func carry(_ next: Carried) {
        carried = next
        let mark = ObjectIdentifier(next)
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(3))
            guard let self, let now = self.carried, ObjectIdentifier(now) == mark else { return }
            now.dropPicture()
            if now.recorder == nil { self.carried = nil; return }
            try? await Task.sleep(for: .seconds(600))
            if let now = self.carried, ObjectIdentifier(now) == mark { self.carried = nil }
        }
    }

    /// What was handed over, if it is this channel. `copies` also takes another copy of it.
    func collect(_ item: Playable, copies: Bool = false) -> Carried? {
        guard let found = carried, found.matches(item) || copies && carries(item) else { return nil }
        carried = nil
        if let recorder = found.recorder, recorder.state == .failed || recorder.state == .unsuited { return nil }
        found.taken = true
        return found
    }

    /// Whether what was handed over is this channel, or a copy of it.
    func carries(_ item: Playable) -> Bool { carried.map { found in found.matches(item) || versions(of: item).contains(where: found.matches) } ?? false }

    /// Many plans allow one stream at a time, so what was kept has to end before another channel opens.
    func makeRoom(for item: Playable) {
        guard let kept = carried, !kept.matches(item), !hasRoom(item) else { return }
        dropCarried()
    }

    /// Ends what was handed over, and its stream with it, right away.
    func dropCarried() {
        carried?.dropPicture()
        carried = nil
    }

    /// Whether a second stream can run beside this one.
    func hasRoom(_ item: Playable) -> Bool { streamsLeft(item) > 1 }

    /// Whether a channel can be kept while it plays.
    func canKeep(_ item: Playable, _ url: URL) -> Bool { preferences.rewind && item.isLive && !url.isPieces && !unkept.contains(item.id) }
}

/// Shows a view that can move from one screen to another while it plays.
struct VideoSurface: UIViewRepresentable {
    let view: UIView

    func makeUIView(context: Context) -> Stage { Stage() }
    func updateUIView(_ stage: Stage, context: Context) { stage.show(view) }

    final class Stage: UIView {
        private weak var shown: UIView?

        func show(_ view: UIView) {
            guard shown !== view else { return }
            if let shown, shown.superview === self { shown.removeFromSuperview() }
            shown = view
            view.frame = bounds
            view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            addSubview(view)
        }
    }
}
