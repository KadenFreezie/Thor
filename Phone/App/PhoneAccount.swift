import SafariServices
import SwiftUI

/// The Thor account: the same favorites, teams, styles and places as on the Apple TV. Signing in happens on the sync
/// server's own page, the one a phone opens from the Apple TV's QR code, which here opens inside the app.
struct PhoneAccount: View {
    let model: PhoneModel
    @State private var typed = ""
    @State private var waiting: Task<Void, Never>?
    @State private var page: URL?
    @State private var leaving = false

    var body: some View {
        let sync = model.sync
        ThorList {
            if sync.code != nil {
                Section(sync.name.map { "Signed in as \($0)" } ?? "Your account") {
                    Button(sync.busy ? "Syncing…" : "Sync Now") { Task { await sync.now(model) } }.disabled(sync.busy)
                    if let last = sync.last { LabeledContent("Last synced", value: last.formatted(date: .abbreviated, time: .shortened)) }
                }
                if model.account.server == Account.demo {
                    Section {
                        Text("Your account didn't bring a TV login. Sign in to your provider on the page before this one, or turn on Sync the TV login too on your Apple TV and then Sync Now here.")
                            .foregroundStyle(.secondary)
                    }
                }
                Section { Button("Sign Out of Sync", role: .destructive) { leaving = true } }
            } else {
                Section {
                    Button("Sign In or Sign Up") { signIn() }
                } footer: {
                    Text(sync.check.isEmpty ? "With your username and password." : "With your username and password. The page shows \(sync.check) too.")
                }
                Section("Or the sync code from your Apple TV") {
                    TextField("Sync code", text: $typed).textInputAutocapitalization(.characters).autocorrectionDisabled()
                    Button("Join") { Task { if await sync.join(typed, model) { typed = "" } } }.disabled(typed.isEmpty || sync.busy)
                }
            }
            if let trouble = sync.trouble { Text(trouble).foregroundStyle(.secondary) }
        }
        .navigationTitle("Thor Account")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: Binding(get: { page != nil }, set: { if !$0 { page = nil } })) {
            if let page { PhonePage(address: page).ignoresSafeArea() }
        }
        .onChange(of: sync.code) { _, code in if code != nil { page = nil } }
        .onDisappear { waiting?.cancel() }
        .confirmationDialog("Sign out of sync? Everything stays on this device.", isPresented: $leaving, titleVisibility: .visible) {
            Button("Sign Out", role: .destructive) { sync.leave() }
        }
    }

    /// Waits for the page to hand over the code, and opens it.
    private func signIn() {
        waiting?.cancel()
        waiting = Task { await model.sync.pair(model) }
        Task {
            // The link is made as the waiting begins.
            try? await Task.sleep(for: .milliseconds(300))
            page = model.sync.link.flatMap(URL.init)
        }
    }
}

private struct PhonePage: UIViewControllerRepresentable {
    let address: URL

    func makeUIViewController(context: Context) -> SFSafariViewController { SFSafariViewController(url: address) }
    func updateUIViewController(_ controller: SFSafariViewController, context: Context) {}
}
