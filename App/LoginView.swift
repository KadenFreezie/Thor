import SwiftUI

struct LoginView: View {
    @Environment(AppModel.self) private var model
    @State private var server = ""
    @State private var username = ""
    @State private var password = ""
    @State private var error: String?
    @State private var busy = false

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
                    Text("Sit down.\nPress play.").font(.system(size: 92, weight: .bold)).lineSpacing(-6)
                    Text("Sign in with the Xtream login from your TV provider.")
                        .font(.system(size: 31))
                        .foregroundStyle(Theme.secondary)
                    Label("Tip: the iPhone keyboard can type and paste here.", systemImage: "iphone")
                        .font(.system(size: 25))
                        .foregroundStyle(Theme.faint)
                    Credit().padding(.top, 40)
                }
                .frame(width: 700, alignment: .leading)

                VStack(alignment: .leading, spacing: 26) {
                    TextField("Server, e.g. http://example.com:8080", text: $server)
                        .keyboardType(.URL)
                        .textContentType(.URL)
                        .fieldBase()
                    TextField("Username", text: $username).textContentType(.username).fieldBase()
                    SecureField("Password", text: $password).textContentType(.password).fieldBase()
                    Text(error ?? "A full M3U link works in the server box too.")
                        .font(.system(size: 24))
                        .foregroundStyle(error == nil ? Theme.faint : Color(red: 1, green: 0.55, blue: 0.5))
                        .fixedSize(horizontal: false, vertical: true)
                    Button(action: signIn) {
                        HStack(spacing: 16) {
                            if busy { ProgressView() }
                            Text(busy ? "Signing in" : "Sign in")
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(PillStyle(primary: true))
                    .disabled(busy)
                }
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .padding(56)
                .frame(width: 780)
                .background(Theme.subtle, in: RoundedRectangle(cornerRadius: Theme.panelRadius, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: Theme.panelRadius, style: .continuous).strokeBorder(Theme.hairline))
                .focusSection()
            }
        }
    }

    private func signIn() {
        guard let account = Account.parse(server: server, username: username, password: password) else {
            error = "Fill in the server, username and password."
            return
        }
        busy = true
        error = nil
        Task {
            do { try await model.signIn(account) } catch { self.error = error.localizedDescription }
            busy = false
        }
    }
}
