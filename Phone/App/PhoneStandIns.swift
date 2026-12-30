import SwiftUI

// The files shared with the Apple TV app ask for a few things of that app. This is the little the iPhone has for them.

/// The shared Jellyfin code asks the app for its version.
typealias AppModel = PhoneModel

/// The Apple TV's screens can be filled with made-up things for screenshots. Not here.
enum Demo {
    static let isOn = false
    static var sports: SportsChoices { SportsChoices() }
    static let session = URLSession.shared
}

final class DemoProtocol: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { false }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
}

enum Kept {
    private static let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first ?? FileManager.default.temporaryDirectory
    static let shelf = ListCache(folder: caches.appendingPathComponent("lists", isDirectory: true))
    static let pictures = caches.appendingPathComponent("art", isDirectory: true)
}

/// The glow behind a picture that has no colours of its own.
enum Theme {
    static let glowWarm = Color(red: 85 / 255, green: 74 / 255, blue: 61 / 255)
    static let glowCool = Color(red: 46 / 255, green: 52 / 255, blue: 48 / 255)
}

/// Nothing is synced from the iPhone yet.
enum Sync {
    static var touched = Date()
}

/// Lets a last report to the server go out while Thor is leaving the screen.
@MainActor
final class Stay {
    private var id = UIBackgroundTaskIdentifier.invalid

    init() {
        id = UIApplication.shared.beginBackgroundTask(withName: "Jellyfin") { [weak self] in
            Task { @MainActor in self?.end() }
        }
    }

    func end() {
        guard id != .invalid else { return }
        UIApplication.shared.endBackgroundTask(id)
        id = .invalid
    }
}

extension EnvironmentValues {
    /// How the shield and the icons move.
    @Entry var motion = Motion()
}
