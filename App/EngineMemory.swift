import Foundation

/// Channels AetherEngine couldn't play and VLC could. They go straight to VLC from then on.
@MainActor
enum EngineMemory {
    private static let key = "vlcChannels"
    private static var known = Set(UserDefaults.standard.stringArray(forKey: key) ?? [])

    static func needsVLC(_ item: Playable) -> Bool { known.contains(item.id) }

    static func note(_ item: Playable) {
        guard !known.contains(item.id) else { return }
        // Small on purpose: tvOS limits what an app may keep.
        if known.count > 400 { known = [] }
        known.insert(item.id)
        UserDefaults.standard.set(Array(known), forKey: key)
    }

    /// Picking an engine in Settings gives every channel another chance.
    static func forget() {
        known = []
        UserDefaults.standard.removeObject(forKey: key)
    }
}
