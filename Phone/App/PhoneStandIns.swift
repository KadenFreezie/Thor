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

/// As in App/Components.swift: times follow the 24-hour clock switch everywhere.
enum TimeOfDay { static var full = false }

extension Date {
    var timeOfDay: String {
        guard TimeOfDay.full else { return formatted(date: .omitted, time: .shortened) }
        let parts = Calendar.current.dateComponents([.hour, .minute], from: self)
        return String(format: "%02d:%02d", parts.hour ?? 0, parts.minute ?? 0)
    }

    var dayAndTime: String {
        "\(formatted(.dateTime.weekday().month().day())), \(timeOfDay)"
    }
}

/// The glow behind a picture that has no colours of its own.
enum Theme {
    static let glowWarm = Color(red: 85 / 255, green: 74 / 255, blue: 61 / 255)
    static let glowCool = Color(red: 46 / 255, green: 52 / 255, blue: 48 / 255)
}

extension EnvironmentValues {
    /// How the shield and the icons move.
    @Entry var motion = Motion()
}

extension PhoneModel {
    /// The shared player saves what is kept for a show this way.
    func setPreferences(_ edit: (inout Preferences) -> Void) { edit(&preferences) }
}
