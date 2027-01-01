import AVFoundation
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

    /// The viewer asks about the channel that is on: looks at it anew, whatever is on record. Nil when it can't tell.
    func ask(_ player: EnginePlayer, _ item: Playable, _ app: AppModel) async -> Verdict? {
        while busy, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(200)) }
        guard !Task.isCancelled else { return nil }
        busy = true
        defer { busy = false }
        let lines = player.status.height
        guard lines > 200 else { return nil }
        app.saw(item, lines: lines)
        guard lines >= 1000 else {
            return Verdict(real: true, title: Sharpness.label(item) ?? "SD", note: "This channel is sent in \(lines) lines")
        }
        guard let holds = await count(player) else { return nil }
        app.settle(item, lines: lines, holds: holds)
        return Verdict(item)
    }

    /// The lines there are in the picture that is on, from scene after scene of it. Nil when it can't tell.
    func count(_ player: EnginePlayer) async -> Int? {
        var evidence = FineDetail.Evidence(), seen: [Float] = []
        for tried in 0..<24 {
            // It takes 12 new scenes, and there are too few tries left for that.
            guard (evidence.scores?.count ?? 12) + 24 - tried >= 12 else { break }
            Trail.risk(.detail, for: 2)
            guard let glance = await player.glance(), !Task.isCancelled else { return nil }
            let picture = FineDetail.Picture(width: glance.width, height: glance.height, luma: glance.luma), before = seen
            let found = await Task.detached(priority: .userInitiated) { () -> (sketch: [Float], look: FineDetail.Look?)? in
                let sketch = FineDetail.sketch(picture)
                return FineDetail.isNew(sketch, after: before) ? (sketch, FineDetail.look(picture)) : nil
            }.value
            if let found {
                seen = found.sketch
                if let look = found.look { evidence.add(look) }
                // Another channel may be on by now.
                if let holds = evidence.lines(asked: true) { return Task.isCancelled ? nil : holds }
            }
            try? await Task.sleep(for: .milliseconds(900))
        }
        return nil
    }

    private func begin(_ item: Playable) {
        channel = item.id
        next = .distantPast
        looks = 0
        last = []
    }
}

extension Flow {
    /// What a playing channel sends. Nil until the player has measured it.
    init?(_ status: EnginePlayer.Status) {
        Self.lookAtScreen()
        self.init(frames: status.frames, rate: status.rate, codec: status.codec, interlaced: status.interlaced, range: status.range)
    }

    /// Asks the TV whether it shows HDR, for how HLG channels are ranked.
    static func lookAtScreen() { screenHDR = AVPlayer.eligibleForHDRPlayback }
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
