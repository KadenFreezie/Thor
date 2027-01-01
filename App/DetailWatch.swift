import Foundation
import ThorEngine

/// Looks into the picture of a 4K or 1080p channel now and then while it plays, and passes on whether it really holds that much.
/// It takes what is on screen, so the provider notices nothing.
@MainActor
final class DetailWatch {
    /// Called once it is clear what a channel holds, and when that turns out otherwise.
    var decided: ((Verdict) -> Void)?
    private var channel: String?
    private var busy = false
    private var next = Date.distantPast
    private var looks = 0
    private var last: [Float] = []

    /// Called again and again while a channel plays. Most of the time there is nothing to do.
    func tick(_ player: EnginePlayer, _ item: Playable, _ app: AppModel) {
        if channel != item.id { begin(item) }
        guard !busy, app.preferences.checks4K, Date() >= next, looks < 40, !Sharpness.stretched.contains(item.id),
              Sharpness.measured.detail[item.id]?.isSettled() != true else { return }
        looks += 1
        // Often at first. Later on, only to notice when it had been wrong.
        next = Date() + (looks < 8 ? 15 : looks < 20 ? 30 : 60)
        Task { await look(player, item, app) }
    }

    /// True if there was a new scene to look at, false if it still was the last one, nil without a picture to be had.
    @discardableResult
    func look(_ player: EnginePlayer, _ item: Playable, _ app: AppModel) async -> Bool? {
        if channel != item.id { begin(item) }
        guard !busy else { return nil }
        busy = true
        defer { busy = false }
        Trail.risk(.detail, for: 2)
        guard let glance = await player.glance(), channel == item.id else { return nil }
        let picture = FineDetail.Picture(width: glance.width, height: glance.height, luma: glance.luma), before = last
        let found = await Task.detached(priority: .utility) { () -> (sketch: [Float], look: FineDetail.Look?)? in
            let sketch = FineDetail.sketch(picture)
            return FineDetail.isNew(sketch, after: before) ? (sketch, FineDetail.look(picture)) : nil
        }.value
        guard channel == item.id, let found else { return false }
        last = found.sketch
        if let look = found.look, app.saw(item, look), let verdict = Verdict(item) { decided?(verdict) }
        return true
    }

    private func begin(_ item: Playable) {
        channel = item.id
        next = .distantPast
        looks = 0
        last = []
    }
}

extension Verdict {
    /// Nil while it isn't sure.
    @MainActor
    init?(_ item: Playable) {
        let measured = Sharpness.measured
        guard let lines = measured.truth(item.id), let real = measured.isReal(item.id) else { return nil }
        let size = measured.isHD(item.id) ? "1080p" : "4K"
        self.init(real: real, title: real ? "True \(size)" : "Upscaled to \(size)",
                  note: real ? "The picture has the detail of real \(size)" : lines >= 720 ? "The picture has no more detail than \(lines)p" : "The picture has no more detail than SD")
    }
}
