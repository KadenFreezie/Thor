import Foundation
import Security

/// What Thor shows above the apps on the Apple TV's home screen.
struct HomeRow: Codable, Equatable {
    struct Item: Codable, Equatable {
        let id: String
        let title: String
        /// Opens the app at the right place.
        let link: String
        /// Not worth showing after this, as with a game that is over.
        var until: Date?
    }

    struct Section: Codable, Equatable {
        let title: String
        var items: [Item]
    }

    var sections: [Section] = []

    func current(at now: Date) -> HomeRow {
        HomeRow(sections: sections.map { s in Section(title: s.title, items: s.items.filter { $0.until.map { $0 > now } ?? true }) }.filter { !$0.items.isEmpty })
    }
}

/// Passes the row from the app to its home screen extension, which runs on its own and can't see the app's files.
/// They share a corner of the keychain: unlike a shared folder, nearly every signing certificate allows that.
enum HomeRowStore {
    private static let service = "ThorHomeRow"
    private static let shared = "com.kadenfreezie.odintv.shared"

    /// Returns false when the certificate doesn't let the two share anything.
    static func save(_ row: HomeRow, pictures: [String: Data]) -> Bool {
        guard let group, let list = try? JSONEncoder().encode(row) else { return false }
        let old: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                  kSecAttrAccessGroup as String: group]
        SecItemDelete(old as CFDictionary)
        guard add(list, "list", group) else { return false }
        for (id, picture) in pictures { _ = add(picture, "picture|\(id)", group) }
        return true
    }

    static func load() -> HomeRow? { read("list").flatMap { try? JSONDecoder().decode(HomeRow.self, from: $0) } }
    static func picture(_ id: String) -> Data? { read("picture|\(id)") }

    private static func add(_ data: Data, _ name: String, _ group: String) -> Bool {
        let item: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: name,
                                   kSecAttrAccessGroup as String: group, kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock,
                                   kSecValueData as String: data]
        return SecItemAdd(item as CFDictionary, nil) == errSecSuccess
    }

    /// Without naming a group, the search covers every one this program may read.
    private static func read(_ name: String) -> Data? {
        var out: CFTypeRef?
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                    kSecAttrAccount as String: name, kSecReturnData as String: true]
        return SecItemCopyMatching(query as CFDictionary, &out) == errSecSuccess ? out as? Data : nil
    }

    /// The group's full name starts with the signing team, which differs for everyone. An item of our own reveals it.
    private static let group: String? = {
        let probe: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "ThorProbe", kSecAttrAccount as String: "probe"]
        var ask = probe
        ask[kSecReturnAttributes as String] = true
        var out: CFTypeRef?
        if SecItemCopyMatching(ask as CFDictionary, &out) != errSecSuccess {
            var new = probe
            new[kSecValueData as String] = Data([1])
            SecItemAdd(new as CFDictionary, nil)
            guard SecItemCopyMatching(ask as CFDictionary, &out) == errSecSuccess else { return nil }
        }
        let own = (out as? [String: Any])?[kSecAttrAccessGroup as String] as? String
        return own?.split(separator: ".").first.map { "\($0).\(shared)" }
    }()
}
