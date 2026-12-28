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
        /// The name of its card, where there is a shared folder to keep cards in.
        var file: String?
    }

    struct Section: Codable, Equatable {
        let title: String
        var items: [Item]
    }

    var sections: [Section] = []
    var count: Int { sections.map(\.items.count).reduce(0, +) }

    func current(at now: Date) -> HomeRow {
        HomeRow(sections: sections.map { s in Section(title: s.title, items: s.items.filter { $0.until.map { $0 > now } ?? true }) }.filter { !$0.items.isEmpty })
    }
}

/// Passes the row from the app to its home screen extension, which runs on its own and can't see the app's files.
/// Two ways lead there, and certificates differ in which they allow: a shared folder, and a shared corner of the keychain.
enum HomeRowStore {
    private static let service = "ThorHomeRow"
    private static let shared = "com.kadenfreezie.odintv.shared"

    /// The ways that worked, such as "folder and keychain". Nil when none did.
    static func save(_ row: HomeRow, pictures: [String: Data]) -> String? {
        var ways: [String] = []
        if let folder {
            var row = row
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            for s in row.sections.indices {
                for i in row.sections[s].items.indices {
                    guard let picture = pictures[row.sections[s].items[i].id] else { continue }
                    // Named after what is in it, because the home screen remembers pictures by their address.
                    let name = "card-\(s)-\(i)-\(picture.reduce(UInt32(5381)) { $0 &* 33 &+ UInt32($1) }).jpg"
                    if (try? picture.write(to: folder.appendingPathComponent(name))) != nil { row.sections[s].items[i].file = name }
                }
            }
            if let list = try? JSONEncoder().encode(row), (try? list.write(to: folder.appendingPathComponent("row.json"))) != nil { ways.append("folder") }
            clean(folder, keeping: row)
        }
        if let group, let list = try? JSONEncoder().encode(row) {
            for name in ["list"] + pictures.keys.map({ "picture|\($0)" }) + oldNames() { remove(name, group) }
            if add(list, "list", group) == errSecSuccess {
                ways.append("keychain")
                for (id, picture) in pictures { _ = add(picture, "picture|\(id)", group) }
                UserDefaults.standard.set(Array(pictures.keys), forKey: "homeRowPictures")
            }
        }
        return ways.isEmpty ? nil : ways.joined(separator: " and ")
    }

    static func load() -> HomeRow? {
        let data = folder.flatMap { try? Data(contentsOf: $0.appendingPathComponent("row.json")) } ?? read("list")
        return data.flatMap { try? JSONDecoder().decode(HomeRow.self, from: $0) }
    }

    /// A card's address: in the shared folder, or copied out of the keychain.
    static func picture(_ item: HomeRow.Item) -> URL? {
        if let folder, let name = item.file {
            let file = folder.appendingPathComponent(name)
            if FileManager.default.fileExists(atPath: file.path) { return file }
        }
        guard let data = read("picture|\(item.id)"), let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first else { return nil }
        let file = caches.appendingPathComponent("card-\(data.reduce(UInt32(5381)) { $0 &* 33 &+ UInt32($1) }).jpg")
        if FileManager.default.fileExists(atPath: file.path) || (try? data.write(to: file)) != nil { return file }
        return nil
    }

    // MARK: Signs of life

    /// Left by the extension each time the home screen asks for the row, and read by the app's settings.
    static func report(_ text: String) {
        let line = Data("\(Int(Date().timeIntervalSince1970))|\(text)".utf8)
        if let folder {
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try? line.write(to: folder.appendingPathComponent("seen.txt"))
        }
        if let group { remove("seen", group); _ = add(line, "seen", group) }
    }

    static func lastReport() -> (at: Date, text: String)? {
        let all = [folder.flatMap { try? Data(contentsOf: $0.appendingPathComponent("seen.txt")) }, read("seen")].compactMap { $0 }
            .compactMap { data -> (at: Date, text: String)? in
                let parts = String(decoding: data, as: UTF8.self).split(separator: "|", maxSplits: 1)
                guard parts.count == 2, let time = Double(parts[0]) else { return nil }
                return (Date(timeIntervalSince1970: time), String(parts[1]))
            }
        return all.max { $0.at < $1.at }
    }

    // MARK: Shared folder

    /// Thor's own, in builds that go through Apple. It has to be the same in store/Thor.entitlements and store/HomeRow.entitlements.
    private static let ownFolder = "group.com.kadenfreezie.odintv"

    /// Sideloading tools give the app whatever folders the certificate names, so look those up when our own isn't there.
    private static let folder: URL? = {
        let profile = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision").flatMap { try? Data(contentsOf: $0) }
        for name in [ownFolder] + (profile.map { groups(inProfile: $0) } ?? []) {
            if let root = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: name) {
                // The only part of it that a real Apple TV lets anyone write to.
                return root.appendingPathComponent("Library/Caches/ThorHomeRow", isDirectory: true)
            }
        }
        return nil
    }()

    static func groups(inProfile data: Data) -> [String] { (rights(inProfile: data)?["com.apple.security.application-groups"] as? [String] ?? []).sorted() }

    private static func rights(inProfile data: Data) -> [String: Any]? {
        guard let from = data.range(of: Data("<?xml".utf8)), let to = data.range(of: Data("</plist>".utf8), in: from.lowerBound..<data.endIndex),
              let plist = try? PropertyListSerialization.propertyList(from: data.subdata(in: from.lowerBound..<to.upperBound), options: [], format: nil),
              let rights = (plist as? [String: Any])?["Entitlements"] as? [String: Any] else { return nil }
        return rights
    }

    /// What stands in the way of the extension, as far as the installed app can tell. Nil when nothing does.
    static func obstacle() -> String? {
        guard let place = Bundle.main.builtInPlugInsURL?.appendingPathComponent("HomeRow.appex", isDirectory: true),
              let id = Bundle(url: place)?.bundleIdentifier else {
            return "The extension isn't in this app. Turn off \"Remove extensions (Plug-ins)\" in atvloadly and install Thor again."
        }
        guard let data = try? Data(contentsOf: place.appendingPathComponent("embedded.mobileprovision")) else {
            return "The extension wasn't signed with a certificate of its own, so the Apple TV won't start it."
        }
        guard let allowed = appID(inProfile: data), !covers(allowed, id) else { return nil }
        return "The certificate is for \(allowed) and doesn't cover \(id), so the Apple TV won't start it."
    }

    /// "com.example.app" or "com.example.*", without the team in front.
    private static func appID(inProfile data: Data) -> String? {
        guard let whole = rights(inProfile: data)?["application-identifier"] as? String, let dot = whole.firstIndex(of: ".") else { return nil }
        return String(whole[whole.index(after: dot)...])
    }

    private static func covers(_ allowed: String, _ id: String) -> Bool { allowed.hasSuffix("*") ? id.hasPrefix(allowed.dropLast()) : allowed == id }

    private static func clean(_ folder: URL, keeping row: HomeRow) {
        let used = Set(row.sections.flatMap { $0.items.compactMap(\.file) })
        for file in (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        where file.pathExtension == "jpg" && !used.contains(file.lastPathComponent) { try? FileManager.default.removeItem(at: file) }
    }

    // MARK: Keychain

    private static func oldNames() -> [String] {
        (UserDefaults.standard.stringArray(forKey: "homeRowPictures") ?? []).map { "picture|\($0)" }
    }

    private static func remove(_ name: String, _ group: String) {
        let old: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                  kSecAttrAccount as String: name, kSecAttrAccessGroup as String: group]
        SecItemDelete(old as CFDictionary)
    }

    private static func add(_ data: Data, _ name: String, _ group: String) -> OSStatus {
        let item: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: name,
                                   kSecAttrAccessGroup as String: group, kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock,
                                   kSecValueData as String: data]
        return SecItemAdd(item as CFDictionary, nil)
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
