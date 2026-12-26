import Foundation

/// Everything the user has set up, in one file. The TV login and the PIN stay out of it.
struct Backup: Codable {
    struct Shelf: Codable {
        /// Marks which login these favourites belong to, without giving it away.
        let login: String
        let user: String
        let profile: String
        let library: Library
    }

    static let mark = "Thor"
    var app = Backup.mark
    var version = 1
    var made = Date()
    var household: Household
    var preferences: Preferences
    var shelves: [Shelf] = []
    /// Followed teams and leagues by profile.
    var sports: [String: SportsChoices] = [:]
    /// The pictures of moving photos by profile.
    var moving: [String: Data] = [:]

    init(household: Household, preferences: Preferences) {
        self.household = household
        self.household.setPin(nil)
        self.preferences = preferences
        // Guide links from a provider carry the login.
        let link = preferences.extraGuide.lowercased()
        if link.contains("password") || link.contains("username") || link.contains("@") { self.preferences.extraGuide = "" }
    }

    func file() throws -> Data { try JSONEncoder().encode(self) }

    static func read(_ data: Data) -> Backup? {
        guard let backup = try? JSONDecoder().decode(Backup.self, from: data), backup.app == mark else { return nil }
        return backup
    }

    /// Short and one-way, the same on every device.
    static func fingerprint(_ text: String) -> String {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in ("Thor|" + text).utf8 { hash = (hash ^ UInt64(byte)) &* 0x100_0000_01b3 }
        return String(hash, radix: 16)
    }

    static func shelf(_ account: Account, _ profile: String, _ library: Library) -> Shelf {
        Shelf(login: fingerprint(account.id), user: fingerprint(account.isList ? account.id : account.username), profile: profile, library: library.withoutLinks())
    }

    /// The same login, or the same username at an address the provider has since changed.
    static func owner(of shelf: Shelf, among accounts: [Account]) -> Account? {
        accounts.first { fingerprint($0.id) == shelf.login } ?? accounts.first { !$0.isList && fingerprint($0.username) == shelf.user }
    }
}
