import Foundation

/// How sharp channels turned out to be once they played. Names promise more than some of them hold, and many say nothing.
@MainActor
enum Sharpness {
    private static let key = "sharpness"
    /// Lines of picture, by channel.
    private(set) static var seen = UserDefaults.standard.dictionary(forKey: key) as? [String: Int] ?? [:]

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
        switch seen[item.id] {
        case let lines? where lines >= 2000: return "4K"
        case let lines? where lines >= 1000: return "1080p"
        case let lines? where lines >= 700: return "720p"
        case .some: return "SD"
        case nil: return Quality.of(item.title)
        }
    }
}
