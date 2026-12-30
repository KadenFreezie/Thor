import Foundation
import Security

/// Asks OpenSubtitles with the key the viewer typed in Settings. The key stays on this Apple TV: not in backups, not synced.
enum OnlineSubtitles {
    enum Trouble: LocalizedError {
        case key, limit, noAnswer

        var errorDescription: String? {
            switch self {
            case .key: return "OpenSubtitles didn't accept your key. Check it in Settings > Picture and Sound."
            case .limit: return "OpenSubtitles says that's enough for today."
            case .noAnswer: return "OpenSubtitles didn't answer. Try again in a moment."
            }
        }
    }

    private static let standby = "openSubtitles"
    private static let query: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "OdinTV",
        kSecAttrAccount as String: "openSubtitles",
    ]

    /// Like the logins: in the keychain, and in the app's preferences where a sideloading certificate allows none.
    static var key: String {
        get {
            var q = query
            q[kSecReturnData as String] = true
            var out: CFTypeRef?
            if SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let data = out as? Data, let found = String(data: data, encoding: .utf8) { return found }
            return UserDefaults.standard.string(forKey: standby) ?? ""
        }
        set {
            SecItemDelete(query as CFDictionary)
            UserDefaults.standard.removeObject(forKey: standby)
            let clean = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !clean.isEmpty else { return }
            let new: [String: Any] = [kSecValueData as String: Data(clean.utf8), kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]
            if SecItemAdd(query.merging(new) { $1 } as CFDictionary, nil) != errSecSuccess { UserDefaults.standard.set(clean, forKey: standby) }
        }
    }

    private static func ask(_ url: URL, body: Data? = nil) async throws -> Data {
        var request = URLRequest(url: url, timeoutInterval: 20)
        request.setValue(key, forHTTPHeaderField: "Api-Key")
        request.setValue("Thor v4.0", forHTTPHeaderField: "User-Agent")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let body {
            request.httpMethod = "POST"
            request.httpBody = body
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        guard let answer = try? await URLSession.shared.data(for: request), let status = (answer.1 as? HTTPURLResponse)?.statusCode else { throw Trouble.noAnswer }
        switch status {
        case 200: return answer.0
        case 401, 403: throw Trouble.key
        case 406, 429: throw Trouble.limit
        default: throw Trouble.noAnswer
        }
    }

    static func search(_ url: URL) async throws -> [SubtitleSearch.Found] {
        guard let found = SubtitleSearch.read(try await ask(url)) else { throw Trouble.noAnswer }
        return found
    }

    /// Fetches one into a file on the Apple TV, which both players can read.
    static func fetch(_ id: Int) async throws -> URL {
        struct Link: Decodable { let link: String }
        guard let url = URL(string: "https://api.opensubtitles.com/api/v1/download") else { throw Trouble.noAnswer }
        let answer = try await ask(url, body: Data("{\"file_id\":\(id),\"sub_format\":\"srt\"}".utf8))
        guard let link = (try? JSONDecoder().decode(Link.self, from: answer)).flatMap({ URL(string: $0.link) }),
              let file = try? await URLSession.shared.data(from: link), (file.1 as? HTTPURLResponse)?.statusCode == 200 else { throw Trouble.noAnswer }
        let place = FileManager.default.temporaryDirectory.appendingPathComponent("found-\(id).srt")
        try file.0.write(to: place)
        return place
    }
}
