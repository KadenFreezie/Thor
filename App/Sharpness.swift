import Foundation

/// How sharp channels turned out to be once they played. Names promise more than some of them hold, and many say nothing.
@MainActor
enum Sharpness {
    private static let key = "sharpness"
    /// Lines of picture, by channel.
    private(set) static var seen = UserDefaults.standard.dictionary(forKey: key) as? [String: Int] ?? [:]

    /// Channels the viewer says only stretch a smaller picture to 4K. No size or speed gives that away.
    private(set) static var stretched = Set(UserDefaults.standard.stringArray(forKey: "notReal4K") ?? [])

    static func toggleStretched(_ item: Playable) {
        if stretched.remove(item.id) == nil { stretched.insert(item.id) }
        UserDefaults.standard.set(Array(stretched), forKey: "notReal4K")
    }

    /// `seen`, with those counted as plain HD.
    static var ranked: [String: Int] { stretched.reduce(into: seen) { $0[$1] = 720 } }

    /// Whether there is a 4K claim to take back, or one that was taken back.
    static func canMark(_ item: Playable) -> Bool { item.isLive && (stretched.contains(item.id) || label(item) == "4K") }

    /// Returns whether that was news.
    @discardableResult
    static func note(_ item: Playable, lines: Int) -> Bool {
        guard item.isLive, lines > 200, seen[item.id] != lines else { return false }
        // Small on purpose: tvOS limits what an app may keep.
        if seen.count > 600 { seen = [:] }
        seen[item.id] = lines
        UserDefaults.standard.set(seen, forKey: key)
        return true
    }

    /// "4K", "1080p", or what the name says. Nil when neither tells.
    static func label(_ item: Playable) -> String? {
        if stretched.contains(item.id) { return "HD" }
        switch seen[item.id] {
        case let lines? where lines >= 2000: return "4K"
        case let lines? where lines >= 1000: return "1080p"
        case let lines? where lines >= 700: return "720p"
        case .some: return "SD"
        case nil: return Quality.of(item.title)
        }
    }
}
