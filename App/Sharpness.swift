import Foundation

/// How sharp channels turned out to be once they played. Names promise more than some of them hold, and many say nothing.
@MainActor
enum Sharpness {
    private static let key = "sharpness", claimsKey = "sharpness.claims", detailKey = "sharpness.detail"
    private(set) static var measured = Measured(lines: UserDefaults.standard.dictionary(forKey: key) as? [String: Int] ?? [:],
                                                claims: UserDefaults.standard.dictionary(forKey: claimsKey) as? [String: String] ?? [:],
                                                stretched: Set(UserDefaults.standard.stringArray(forKey: "notReal4K") ?? []),
                                                detail: UserDefaults.standard.data(forKey: detailKey)
                                                    .flatMap { try? JSONDecoder().decode([String: FineDetail.Evidence].self, from: $0) } ?? [:])
    /// Goes up when what was measured changes which copy comes first.
    private(set) static var turn = 0

    /// Channels the viewer says only stretch a smaller picture to 4K. Most of the time Thor finds out by itself, see FineDetail.
    static var stretched: Set<String> { measured.stretched }

    static func toggleStretched(_ item: Playable) {
        measured.toggle(item)
        turn += 1
        UserDefaults.standard.set(Array(measured.stretched), forKey: "notReal4K")
        UserDefaults.standard.set(measured.claims, forKey: claimsKey)
        saveDetail()
    }

    /// A look into the picture of a channel. Returns whether the channel now counts as something else.
    static func note(_ item: Playable, _ look: FineDetail.Look) -> Bool {
        let changed = measured.note(item, look)
        if changed { turn += 1 }
        saveDetail()
        return changed
    }

    private static func saveDetail() { UserDefaults.standard.set(try? JSONEncoder().encode(measured.detail), forKey: detailKey) }

    /// Whether a channel counts as less than it is sent as, by the viewer's word or by its picture.
    static func isDenied(_ item: Playable) -> Bool { measured.isDenied(item.id) }

    /// What marking a channel would say: "Not real 4K", or the way back from that.
    static func mark(_ item: Playable) -> String {
        let size = measured.isHD(item.id) ? "HD" : "4K"
        return isDenied(item) ? "Real \(size) after all" : "Not real \(size)"
    }

    /// Whether there is a 4K claim to take back, or one that was taken back.
    static func canMark(_ item: Playable) -> Bool { item.isLive && (isDenied(item) || ["4K", "True 4K"].contains(label(item))) }

    /// Returns whether that was news.
    @discardableResult
    static func note(_ item: Playable, lines: Int) -> Bool {
        let rank = measured.rank(item), lying = measured.lying
        guard measured.note(item, lines: lines) else { return false }
        if measured.rank(item) != rank || measured.lying != lying { turn += 1 }
        UserDefaults.standard.set(measured.lines, forKey: key)
        UserDefaults.standard.set(measured.claims, forKey: claimsKey)
        return true
    }

    /// "True 4K", "Upscaled", "4K", "1080p", or what the name says. Nil when neither tells.
    static func label(_ item: Playable) -> String? { measured.label(item) }
}
