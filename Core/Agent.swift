import Foundation

/// What Thor calls itself when it asks a provider for something. Some providers only let players in that they know.
enum Agent {
    static let standard = "Thor/1.0"
    static let known: [(name: String, value: String)] = [
        ("Thor", ""), ("VLC", "VLC/3.0.21 LibVLC/3.0.21"), ("Smart TV", "Mozilla/5.0 (SMART-TV; Linux; Tizen 7.0) AppleWebKit/537.36 (KHTML, like Gecko) TV Safari/537.36"),
        ("Android TV", "okhttp/4.12.0"),
    ]

    private static let lock = NSLock()
    private static var chosen = ""

    /// Read by downloads on many threads.
    static var current: String {
        lock.lock(); defer { lock.unlock() }
        return chosen.isEmpty ? standard : chosen
    }

    static func use(_ text: String) {
        lock.lock(); defer { lock.unlock() }
        chosen = clean(text)
    }

    /// Only what may stand in a request: a line break in it could add lines of its own.
    static func clean(_ text: String) -> String {
        String(decoding: text.utf8.filter { $0 >= 32 && $0 < 127 }.prefix(300), as: UTF8.self).trimmingCharacters(in: .whitespaces)
    }

    static func name(_ value: String) -> String { known.first { $0.value == value }?.name ?? "My own" }
}

/// Which of a channel's sounds has the most speakers.
enum Surround {
    struct Track: Equatable { let id: Int; let language: String?; let channels: Int }

    /// One in the language that is playing, if it has more channels than that. Nil to leave things as they are.
    static func better(than current: Int?, in tracks: [Track]) -> Int? {
        guard let now = tracks.first(where: { $0.id == current }), now.channels > 0 else { return nil }
        let own = tracks.filter { $0.language == now.language && $0.channels > max(2, now.channels) }
        // The first of the widest: later ones are often for the blind or commentary.
        guard let most = own.map(\.channels).max() else { return nil }
        return own.first { $0.channels == most }?.id
    }
}
