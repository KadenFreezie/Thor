import CryptoKit
import SwiftUI

/// Keeps favorites, styles and the like the same on every device that has the same code.
///
/// Everything is encrypted here before it leaves, with a key made from the code. The server gets neither, and only keeps the box.
/// A username and password are a second way to the code. They are typed on a phone, on the server's page (sync/page.js), which the
/// QR code here leads to. The server keeps the code locked with a key it never gets.
@MainActor @Observable
final class Sync {
    /// Without an address, as in a copy somebody else builds, there is no sync at all.
    static let address: URL? = (Bundle.main.object(forInfoDictionaryKey: "ThorSync") as? String).flatMap(ScoresFeed.parse)
    static var isOffered: Bool { address != nil && !Demo.isOn }

    private(set) var code: String?
    /// The username, where this device has heard it.
    private(set) var name: String?
    /// What a phone scans to sign this device in, and four letters its page shows too.
    private(set) var link: String?
    private(set) var check = ""
    private(set) var busy = false
    /// When this device and the box were last the same.
    private(set) var last: Date?
    /// What went wrong the last time, in words.
    private(set) var trouble: String?
    /// The TV login goes along too.
    private(set) var logins = false

    /// What the box held, and what this device had, when they were last compared.
    @ObservationIgnored private var memory = Memory()
    @ObservationIgnored private var tried = Date.distantPast
    /// When something was last changed here.
    nonisolated(unsafe) static var touched = Date.distantPast

    private struct Memory: Codable {
        var version = 0
        var box: Json?
        var mine: Json?
        /// Whose favorites were on this device then. Those of a playlist that was added since are joined, or they would seem to be deleted.
        var known: Set<String> = []
    }

    enum Trouble: LocalizedError {
        case unknown, gone, unreachable, broken, full, busy
        var errorDescription: String? {
            switch self {
            case .unknown: return "No device uses that code. Check it for typos."
            case .gone: return "Your synced data was deleted on another device. Everything on this one is still here."
            case .unreachable: return "Sync can't be reached right now. Thor tries again by itself."
            case .broken: return "What was synced can't be read. Update Thor on all your devices."
            case .full: return "There is too much to sync. A smaller profile picture helps."
            case .busy: return "Too many tries. Wait a minute."
            }
        }
    }

    init() {
        guard Self.isOffered, let saved = Secret.read() else { return }
        code = saved
        name = UserDefaults.standard.string(forKey: "syncName")
        logins = UserDefaults.standard.bool(forKey: "syncLogins")
        last = UserDefaults.standard.object(forKey: "syncLast") as? Date
        memory = (try? Data(contentsOf: Self.file)).flatMap { Self.open($0, Keys(saved))?.read() } ?? Memory()
    }

    // MARK: On and off

    /// Makes a code and puts everything from this device behind it.
    func start(_ app: AppModel) async {
        guard code == nil, !busy else { return }
        code = SyncCode.make()
        memory = Memory()
        do {
            try await run(app, new: true)
            Secret.save(code)
        } catch {
            code = nil
            trouble = error.localizedDescription
        }
    }

    /// Joins the devices that have this code already.
    func join(_ typed: String, _ app: AppModel) async -> Bool {
        guard let typed = SyncCode.read(typed) else { trouble = Trouble.unknown.errorDescription; return false }
        guard !busy else { return false }
        let old = (code, memory)
        code = typed
        memory = Memory()
        do {
            try await run(app, joining: true)
            Secret.save(code)
            UserDefaults.standard.set(logins, forKey: "syncLogins")
            return true
        } catch {
            (code, memory) = old
            logins = UserDefaults.standard.bool(forKey: "syncLogins")
            trouble = error.localizedDescription
            return false
        }
    }

    // MARK: Signing in with a phone

    /// The page a phone opens. What comes after # stays on the phone.
    static func page(_ part: String) -> String { "\(address?.appendingPathComponent("").absoluteString ?? "")#\(part)" }

    /// Shows a QR code and waits for the phone that scans it to send the sync code, locked with a key that only the QR code holds.
    func pair(_ app: AppModel) async {
        while code == nil, !Task.isCancelled {
            let secret = SyncCode.make(), keys = Keys(secret)
            link = Self.page("p=\(secret)")
            check = String(keys.id.prefix(4)).uppercased()
            // Ten minutes, then a new one.
            for _ in 0..<150 {
                try? await Task.sleep(for: .seconds(4))
                guard code == nil, !Task.isCancelled else { return }
                guard let (data, status, _) = try? await ask("GET", "pair/\(keys.id)", token: keys.token), status == 200,
                      let sent = Self.open(data, keys), case .text(let found)? = sent["code"], case .text(let who)? = sent["name"] else { continue }
                // On its own: joining takes the QR code off the screen, which would call this off halfway.
                let joined = await Task { () -> Bool in
                    app.rearrange()
                    guard await join(found, app) else { return false }
                    name = who
                    UserDefaults.standard.set(who, forKey: "syncName")
                    return true
                }.value
                if joined { return }
                break
            }
        }
    }

    func share(_ on: Bool, _ app: AppModel) {
        logins = on
        UserDefaults.standard.set(on, forKey: "syncLogins")
        Self.touched = Date()
    }

    /// This device goes its own way. The others stay in sync.
    func leave() {
        code = nil
        name = nil
        last = nil
        trouble = nil
        logins = false
        memory = Memory()
        Secret.save(nil)
        UserDefaults.standard.removeObject(forKey: "syncName")
        UserDefaults.standard.removeObject(forKey: "syncLogins")
        UserDefaults.standard.removeObject(forKey: "syncLast")
        try? FileManager.default.removeItem(at: Self.file)
    }

    /// Takes the box away for everyone. What each device has stays there.
    func erase() async {
        guard let code, !busy else { return }
        busy = true
        defer { busy = false }
        do {
            let keys = Keys(code)
            _ = try await ask("DELETE", "box/\(keys.id)", token: keys.token)
            leave()
        } catch { trouble = "It couldn't be deleted. Try again in a moment." }
    }

    // MARK: Keeping up

    /// Asked every few seconds: a while after a change, and now and then for what the others did.
    func tick(_ app: AppModel) {
        guard code != nil, !busy, !app.opening else { return }
        let since = -tried.timeIntervalSinceNow
        let changed = Self.touched > tried && -Self.touched.timeIntervalSinceNow > 8
        // Every question counts toward what the server gives away for free, so changes go out together.
        guard changed && since > 180 || since > 1800 else { return }
        Task { await now(app) }
    }

    /// Something was changed here that the others don't have yet.
    var isWaiting: Bool { code != nil && Self.touched > tried }

    /// Thor came back on screen: the others may have changed something.
    func wake() { tried = .distantPast }

    func now(_ app: AppModel) async {
        guard code != nil, !busy else { return }
        do { try await run(app) } catch {
            switch error as? Trouble {
            // The box was there before, or this device wouldn't have its code.
            case .gone?, .unknown?:
                leave()
                trouble = Trouble.gone.errorDescription
            default: trouble = error.localizedDescription
            }
        }
    }

    private func run(_ app: AppModel, new: Bool = false, joining: Bool = false) async throws {
        guard let code else { return }
        busy = true
        tried = Date()
        defer { busy = false }
        let keys = Keys(code)
        var settled = false
        // With something new here, the box is most likely as it was: sent right away, that is one question instead of two.
        var guess = memory.box != nil && app.syncState(over: memory.mine, logins: logins).state != memory.mine
        for _ in 0..<4 where !settled {
            var theirs: Json?
            var version = 0
            let guessed = guess
            guess = false
            if guessed {
                theirs = memory.box
                version = memory.version
            } else if !new || memory.version > 0 {
                let (data, status, tag) = try await ask("GET", "box/\(keys.id)", token: keys.token, headers: memory.box == nil ? [:] : ["Thor-Version": "\(memory.version)"])
                switch status {
                case 200:
                    guard let box = Self.open(data, keys) else { throw Trouble.broken }
                    theirs = box
                    version = tag
                case 204:
                    theirs = memory.box
                    version = memory.version
                default: throw memory.box == nil ? Trouble.unknown : Trouble.gone
                }
            }
            // Whoever sends the login along wants it on every device.
            if joining { logins = !(theirs?["logins"]?.items.isEmpty ?? true) }
            let old = memory.mine ?? theirs
            let (mine, own) = app.syncState(over: old, logins: logins)
            if theirs != nil, theirs == memory.box, mine == memory.mine { settled = true; continue }
            var base = memory.mine
            if var shelves = base?["shelves"] {
                for key in own.subtracting(memory.known) { shelves[key] = nil }
                base?["shelves"] = shelves
            }
            guard let both = Json.join(base, mine, theirs, mine: base != nil) else { return }
            // Nothing to send after all, so ask what the others did.
            if guessed, both == theirs { continue }
            if both != theirs {
                guard let sealed = Self.close(both, keys) else { throw Trouble.broken }
                let (_, status, tag) = try await ask("PUT", "box/\(keys.id)", token: keys.token, headers: ["Thor-Version": "\(version)"], body: sealed)
                // Another device was quicker. Look again at what it left.
                if status == 409 { continue }
                guard status == 200 || status == 201 else { throw status == 413 ? Trouble.full : status == 404 ? Trouble.gone : Trouble.unreachable }
                version = tag
            }
            if app.syncState(over: old, logins: logins).state == mine {
                if both != mine { app.take(both, logins: logins) }
                let (now, known) = app.syncState(over: both, logins: logins)
                memory = Memory(version: version, box: both, mine: now, known: known)
            } else {
                // Something was changed here meanwhile. The next round joins the two.
                memory = Memory(version: version, box: both, mine: mine, known: own)
                Self.touched = Date()
            }
            // The TV login can be in there, so it is no more readable here than on the way.
            if let whole = Json(memory), let file = Self.close(whole, keys) { try? file.write(to: Self.file, options: .atomic) }
            settled = true
        }
        guard settled else { throw Trouble.unreachable }
        trouble = nil
        last = Date()
        UserDefaults.standard.set(last, forKey: "syncLast")
        testLog("Sync: done, version \(memory.version)")
    }

    // MARK: The box

    private static var file: URL {
        (FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first ?? FileManager.default.temporaryDirectory).appendingPathComponent("sync.json")
    }

    private struct Keys {
        let id: String
        let token: String
        let key: SymmetricKey

        init(_ code: String) {
            // The code is random and long enough that it needs no slow hashing.
            let from = SymmetricKey(data: Data(code.utf8))
            func make(_ what: String, _ bytes: Int) -> SymmetricKey {
                HKDF<SHA256>.deriveKey(inputKeyMaterial: from, salt: Data("Thor sync".utf8), info: Data(what.utf8), outputByteCount: bytes)
            }
            func hex(_ key: SymmetricKey) -> String { key.withUnsafeBytes { $0.map { String(format: "%02x", $0) }.joined() } }
            id = hex(make("box", 16))
            token = hex(make("token", 32))
            key = make("key", 32)
        }
    }

    private static func close(_ state: Json, _ keys: Keys) -> Data? {
        guard let data = try? JSONEncoder().encode(state), let small = try? (data as NSData).compressed(using: .lzfse) as Data else { return nil }
        return (try? AES.GCM.seal(small, using: keys.key))?.combined?.base64EncodedData()
    }

    private static func open(_ data: Data, _ keys: Keys) -> Json? {
        guard let raw = Data(base64Encoded: data), let box = try? AES.GCM.SealedBox(combined: raw), let small = try? AES.GCM.open(box, using: keys.key) else { return nil }
        // What a phone's browser locked isn't squeezed.
        let whole = (try? (small as NSData).decompressed(using: .lzfse) as Data) ?? small
        return try? JSONDecoder().decode(Json.self, from: whole)
    }

    /// The answer, its status and the version it is about.
    private func ask(_ method: String, _ path: String, token: String, headers: [String: String] = [:], body: Data? = nil) async throws -> (Data, Int, Int) {
        guard let address = Self.address else { throw Trouble.unreachable }
        var request = URLRequest(url: address.appendingPathComponent("v1/\(path)"), timeoutInterval: 20)
        request.httpMethod = method
        request.httpBody = body
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        for (name, value) in headers { request.setValue(value, forHTTPHeaderField: name) }
        guard let (data, response) = try? await URLSession.shared.data(for: request), let http = response as? HTTPURLResponse else { throw Trouble.unreachable }
        if http.statusCode == 429 { throw Trouble.busy }
        guard http.statusCode < 500, http.statusCode != 401, http.statusCode != 403 else { throw Trouble.unreachable }
        return (data, http.statusCode, http.value(forHTTPHeaderField: "Thor-Version").flatMap { Int($0) } ?? 0)
    }

    /// The code opens everything that is synced, so it is kept with the logins.
    private enum Secret {
        private static let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "OdinTV", kSecAttrAccount as String: "sync"]

        static func read() -> String? {
            var q = query
            q[kSecReturnData as String] = true
            var out: CFTypeRef?
            if SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let data = out as? Data { return String(data: data, encoding: .utf8) }
            // Some sideloading certificates come without keychain access.
            return UserDefaults.standard.string(forKey: "syncCode")
        }

        static func save(_ code: String?) {
            SecItemDelete(query as CFDictionary)
            UserDefaults.standard.removeObject(forKey: "syncCode")
            guard let code else { return }
            let new: [String: Any] = [kSecValueData as String: Data(code.utf8), kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock]
            if SecItemAdd(query.merging(new) { $1 } as CFDictionary, nil) != errSecSuccess { UserDefaults.standard.set(code, forKey: "syncCode") }
        }
    }
}

/// Settings > Profiles and Help > Sync.
struct SyncRows: View {
    @Environment(AppModel.self) private var model
    @State private var typed = ""
    @State private var leaving = false
    @State private var erasing = false

    var body: some View {
        let sync = model.sync
        Group {
            if let code = sync.code {
                PanelHeading(text: sync.name.map { "Signed in as \($0)" } ?? "Your account")
                scan(Sync.page("c=\(code)"), title: "Scan to set a username and password", words: "Or to set a new password. Your other Apple TVs stay signed in.", code: code)
                PanelRow(title: "Sync now", note: sync.trouble ?? sync.last.map { "Last synced \(AppModel.moment($0)). It also happens by itself" } ?? "It also happens by itself",
                         value: sync.busy ? "Syncing" : nil, icon: "arrow.triangle.2.circlepath") { Task { await sync.now(model) } }
                PanelRow(title: "Sync the TV login too", note: "New devices are then signed in as well. It is encrypted like the rest", value: sync.logins ? "On" : "Off") {
                    sync.share(!sync.logins, model)
                }
                PanelHeading(text: "Leave")
                PanelRow(title: "Sign out", note: "Everything stays as it is, here and on the others", icon: "xmark.circle") { leaving = true }
                PanelRow(title: "Delete my account and synced data", note: "For all devices. What each one has stays on it", icon: "trash") { erasing = true }
            } else {
                PanelHeading(text: "Create a Thor account")
                // One view around both, so that waiting for the phone isn't started over when the code appears.
                VStack {
                    if let link = sync.link {
                        scan(link, title: "Scan to sign in or sign up", words: "This Apple TV signs in by itself. Your phone shows \(sync.check) too.", code: nil)
                    } else {
                        Color.clear.frame(height: 222)
                    }
                }
                .task { await sync.pair(model) }
                PanelHeading(text: "Without an account")
                PanelRow(title: "Make a sync code", note: "Makes a code for your other devices. No password", value: sync.busy ? "One moment" : nil, icon: "arrow.triangle.2.circlepath") {
                    model.rearrange()
                    Task { await sync.start(model) }
                }
                TextField("Type a sync code", text: $typed)
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()
                    .fieldBase("Type a sync code", typed)
                    .onSubmit {
                        guard !typed.isEmpty else { return }
                        model.rearrange()
                        Task { if await sync.join(typed, model) { typed = "" } }
                    }
                if let trouble = sync.trouble { words(trouble).foregroundStyle(Color(red: 1, green: 0.55, blue: 0.5)) }
            }
            words("Synced: profiles, colors and styles, favorites, order, hidden groups, teams, reminders and where you left off. Recordings, and settings that depend on your TV, stay on each device. Everything is encrypted before it leaves, so the server can't read it. There is no email: if you lose your password or code and all your devices, it can't be recovered.")
                .foregroundStyle(Theme.faint)
        }
        .alert("Sign out on this Apple TV?", isPresented: $leaving) {
            Button("Sign out", role: .destructive) { model.rearrange(); sync.leave() }
            Button("Cancel", role: .cancel) {}
        } message: { Text("You need your password or code to come back. Write the code down if this is your only device and you have no password.") }
        .alert("Delete your account and synced data?", isPresented: $erasing) {
            Button("Delete", role: .destructive) { model.rearrange(); Task { await sync.erase() } }
            Button("Cancel", role: .cancel) {}
        } message: { Text("It is gone from the server at once, and your devices stop syncing. Nothing on them is deleted.") }
    }

    /// A QR code with what it is for beside it.
    private func scan(_ link: String, title: String, words: String, code: String?) -> some View {
        HStack(spacing: 34) {
            if let picture = PhoneCode.draw(link) {
                Image(uiImage: picture).interpolation(.none).resizable().frame(width: 190, height: 190)
                    .padding(16).background(Color.white, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                    .accessibilityLabel("QR code")
            }
            VStack(alignment: .leading, spacing: 12) {
                Text(title).font(.system(size: 30, weight: .bold))
                Text(words).font(.system(size: 23)).foregroundStyle(Theme.secondary).fixedSize(horizontal: false, vertical: true)
                if let code {
                    Text("Sync code, to type on another Apple TV. Keep it to yourself.").font(.system(size: 21)).foregroundStyle(Theme.faint)
                    Text(code).font(.system(size: 28, weight: .bold, design: .monospaced)).lineLimit(1).minimumScaleFactor(0.6)
                }
            }
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 12)
    }

    private func words(_ text: String) -> some View {
        Text(text).font(.system(size: 23)).fixedSize(horizontal: false, vertical: true).padding(.horizontal, 34).padding(.top, 12)
    }
}
