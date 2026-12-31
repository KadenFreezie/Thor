import Foundation

/// How sharp channels turned out to be once they played. Names promise more than some of them hold, and many say nothing.
@MainActor
enum Sharpness {
    private static let key = "sharpness", claimsKey = "sharpness.claims"
    private(set) static var measured = Measured(lines: UserDefaults.standard.dictionary(forKey: key) as? [String: Int] ?? [:],
                                                claims: UserDefaults.standard.dictionary(forKey: claimsKey) as? [String: String] ?? [:],
                                                stretched: Set(UserDefaults.standard.stringArray(forKey: "notReal4K") ?? []))
    /// Goes up when what was measured changes which copy comes first.
    private(set) static var turn = 0

    /// Channels the viewer says only stretch a smaller picture to 4K. No size or speed gives that away.
    static var stretched: Set<String> { measured.stretched }

    static func toggleStretched(_ item: Playable) {
        measured.toggle(item)
        turn += 1
        UserDefaults.standard.set(Array(measured.stretched), forKey: "notReal4K")
        UserDefaults.standard.set(measured.claims, forKey: claimsKey)
    }

    /// Whether there is a 4K claim to take back, or one that was taken back.
    static func canMark(_ item: Playable) -> Bool { item.isLive && (stretched.contains(item.id) || label(item) == "4K") }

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

    /// "4K", "1080p", or what the name says. Nil when neither tells.
    static func label(_ item: Playable) -> String? { measured.label(item) }
}
