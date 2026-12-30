import SwiftUI
import Security

/// The login, in the keychain as on the Apple TV. A signing certificate without keychain access leaves it to the preferences.
enum PhoneLogin {
    private static let query: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "OdinTV",
        kSecAttrAccount as String: "xtream",
    ]
    private static let standby = "logins"

    /// The one in use stands first.
    static func all() -> [Account] {
        var q = query
        q[kSecReturnData as String] = true
        var out: CFTypeRef?
        let found = SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess ? out as? Data : nil
        guard let data = found ?? UserDefaults.standard.data(forKey: standby) else { return [] }
        return (try? JSONDecoder().decode([Account].self, from: data)) ?? []
    }

    static func load() -> Account? { all().first }

    /// Puts it in use, keeping the others.
    static func save(_ account: Account) { write([account] + all().filter { $0.id != account.id }) }

    static func remove(_ id: String) { write(all().filter { $0.id != id }) }

    private static func write(_ list: [Account]) {
        SecItemDelete(query as CFDictionary)
        UserDefaults.standard.removeObject(forKey: standby)
        guard !list.isEmpty, let data = try? JSONEncoder().encode(list) else { return }
        let new: [String: Any] = [kSecValueData as String: data, kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock]
        if SecItemAdd(query.merging(new) { $1 } as CFDictionary, nil) != errSecSuccess { UserDefaults.standard.set(data, forKey: standby) }
    }
}

struct PhoneSignIn: View {
    /// The playlist whose login is being changed.
    var editing: Account?
    let done: (Account) -> Void
    @State private var server = ""
    @State private var username = ""
    @State private var password = ""
    @State private var busy = false
    @State private var problem: String?
    /// Stands in while there is no login yet, so that a Thor account can bring one.
    @State private var guest: PhoneModel?

    var body: some View {
        NavigationStack {
            ThorList {
                Section {
                    TextField("Server or M3U link", text: $server).keyboardType(.URL)
                    TextField("Username", text: $username).textContentType(.username)
                    SecureField("Password", text: $password).textContentType(.password)
                } footer: {
                    Text(problem ?? "With an M3U link, leave the other two empty.")
                }
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.go)
                .onSubmit { if !busy, !server.isEmpty { Task { await signIn() } } }
                Button(busy ? "Signing in…" : "Sign In") { Task { await signIn() } }
                    .disabled(busy || server.isEmpty)
                if Sync.isOffered, editing == nil, let guest {
                    Section {
                        NavigationLink("Sign in with your Thor account") { PhoneAccount(model: guest) }
                    } footer: {
                        Text("The one your Apple TV uses.")
                    }
                }
            }
            .navigationTitle(editing == nil ? "Thor" : "Edit Login")
            .onAppear {
                if editing == nil, guest == nil {
                    let new = PhoneModel(account: Account(server: Account.demo, username: "", password: ""))
                    new.brought = { done($0) }
                    guest = new
                }
                if let editing, server.isEmpty { server = editing.server; username = editing.username; password = editing.password }
            }
        }
    }

    private func signIn() async {
        guard let account = Account.parse(server: server, username: username, password: password) else {
            problem = "Enter the server with a username and password, or an M3U link."
            return
        }
        busy = true
        problem = nil
        do {
            _ = try await account.provider.login()
            done(account)
        } catch {
            problem = error.localizedDescription
        }
        busy = false
    }
}
