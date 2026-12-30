import SwiftUI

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
