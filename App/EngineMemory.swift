import Foundation

/// Channels AetherEngine couldn't play and VLC could. Once can be bad luck, such as a provider that was still busy with the
/// channel before. After the second time they go straight to VLC.
@MainActor
enum EngineMemory {
    private static let key = "vlcStrikes"
    private static var strikes = UserDefaults.standard.dictionary(forKey: key) as? [String: Int] ?? [:]

    static func needsVLC(_ item: Playable) -> Bool { strikes[item.id, default: 0] >= 2 }

    /// How many go straight to VLC by now.
    static var count: Int { strikes.values.filter { $0 >= 2 }.count }

    static func failed(_ item: Playable) {
        // Small on purpose: tvOS limits what an app may keep.
        if strikes.count > 400 { strikes = [:] }
        strikes[item.id, default: 0] += 1
        UserDefaults.standard.set(strikes, forKey: key)
    }

    static func worked(_ item: Playable) {
        guard strikes.removeValue(forKey: item.id) != nil else { return }
        UserDefaults.standard.set(strikes, forKey: key)
    }

    /// Picking an engine in Settings gives every channel another chance.
    static func forget() {
        strikes = [:]
        UserDefaults.standard.removeObject(forKey: key)
    }
}
