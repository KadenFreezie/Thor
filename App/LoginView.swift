import SwiftUI

/// Another TV login, from Settings. The first one is asked for by SetupView.
struct LoginView: View {
    /// The playlist whose login is being changed. Nil adds one.
    var editing: Account? = nil
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ZStack {
            Theme.canvas.ignoresSafeArea()
            RadialGradient(colors: [Theme.glowCool, .clear], center: .topLeading, startRadius: 0, endRadius: 1300)
                .ignoresSafeArea()
            RadialGradient(colors: [Theme.glowWarm.opacity(0.75), .clear],
                           center: .bottomTrailing, startRadius: 0, endRadius: 1100)
                .ignoresSafeArea()

            HStack(spacing: 120) {
                VStack(alignment: .leading, spacing: 26) {
                    Image("Mark").accessibilityHidden(true)
                    Text("Sit down.\nPress play.").font(.system(size: 80, weight: .bold)).lineSpacing(-6)
                    Text("Sign in with the Xtream login or M3U link from your TV provider.")
                        .font(.system(size: 31))
                        .foregroundStyle(Theme.secondary)
                    HStack(spacing: 30) {
                        PhoneCode(size: 230)
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Easier on your phone").font(.system(size: 30, weight: .semibold))
                            Text("Scan this to type or paste your login there. Use the same Wi-Fi.").font(.system(size: 24)).foregroundStyle(Theme.secondary)
                        }
                    }
                    .padding(.top, 14)
                }
                .frame(width: 700, alignment: .leading)

                LoginForm(done: { if editing != nil { dismiss() } }, editing: editing)
            }
        }
    }
}

/// The boxes for a TV login, for the page above and for the first setup.
struct LoginForm: View {
    /// Signed in.
    var done: () -> Void = {}
    var editing: Account? = nil
    @Environment(AppModel.self) private var model
    @State private var server = ""
    @State private var username = ""
    @State private var password = ""
    @State private var error: String?
    @State private var busy = false

    var body: some View {
        VStack(alignment: .leading, spacing: 26) {
            TextField("Server, e.g. http://example.com:8080", text: $server)
                .keyboardType(.URL)
                .textContentType(.URL)
                .fieldBase("Server, e.g. http://example.com:8080", server)
            TextField("Username", text: $username).textContentType(.username).fieldBase("Username", username)
            SecureField("Password", text: $password).textContentType(.password).fieldBase("Password", String(repeating: "•", count: password.count))
            Text(error ?? "For an M3U link, fill in only the server box." + (Sync.isOffered ? " The same goes for a sync code from your other Apple TV." : ""))
                .font(.system(size: 24))
                .foregroundStyle(error == nil ? Theme.faint : Color(red: 1, green: 0.55, blue: 0.5))
                .fixedSize(horizontal: false, vertical: true)
            Button(action: signIn) {
                HStack(spacing: 16) {
                    if busy { ProgressView() }
                    Text(busy ? "Signing in" : editing == nil ? "Sign in" : "Save")
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(PillStyle(primary: true))
            .disabled(busy)
            Rectangle().fill(Theme.hairline).frame(height: 1)
            VStack(alignment: .leading, spacing: 10) {
                Text("No playlist? Try the demo").font(.system(size: 28, weight: .semibold))
                Text("Type \(Text("demo").bold().foregroundStyle(.white)) as the server, leave the rest empty and choose Sign in. It has free films and made-up games.")
                    .font(.system(size: 24))
                    .foregroundStyle(Theme.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .autocorrectionDisabled()
        .textInputAutocapitalization(.never)
        .padding(56)
        .frame(width: 780)
        .background(Theme.subtle, in: RoundedRectangle(cornerRadius: Theme.panelRadius, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Theme.panelRadius, style: .continuous).strokeBorder(Theme.hairline))
        .focusSection()
        .onAppear {
            guard let editing, server.isEmpty else { return }
            (server, username, password) = (editing.server, editing.username, editing.password)
        }
    }

    /// Everything from another Apple TV, and its login too if that one sends it along.
    private func join() {
        busy = true
        error = nil
        Task {
            if await model.sync.join(server, model) {
                server = ""
                if model.account != nil { done() } else { error = "Your profiles and styles are here. Sign in once with your TV login, and your favorites follow." }
            } else { error = model.sync.trouble }
            busy = false
        }
    }

    private func signIn() {
        if editing == nil, Sync.isOffered, SyncCode.read(server) != nil { join(); return }
        guard let account = Account.parse(server: server, username: username, password: password) else {
            error = "Fill in the server, username and password, or just an M3U link."
            return
        }
        busy = true
        error = nil
        Task {
            do {
                if let editing { try await model.replace(editing, with: account) } else { try await model.signIn(account) }
                done()
            } catch { self.error = error.localizedDescription }
            busy = false
        }
    }
}
