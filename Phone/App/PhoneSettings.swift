import SwiftUI
import PhotosUI

struct PhoneSettings: View {
    let signOut: () -> Void
    @Environment(PhoneModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var picked: PhotosPickerItem?
    @State private var still = false

    var body: some View {
        @Bindable var model = model
        NavigationStack {
            Form {
                if Sync.isOffered {
                    Section("Thor account") {
                        NavigationLink(model.sync.code == nil ? "Sign in, to sync with your Apple TV" : model.sync.name.map { "Signed in as \($0)" } ?? "Syncing") {
                            PhoneAccount(model: model)
                        }
                    }
                }
                Section {
                    HStack(spacing: 14) {
                        Face(profile: model.face(model.profile), size: 56)
                        Text(model.profile.name).font(.headline)
                    }
                    PhotosPicker("Choose a moving picture", selection: $picked, matching: .images)
                    PinRow()
                } header: { Text("Profile") } footer: {
                    Text(still ? "That picture doesn't move. Pick a GIF." : "Your picture from the Apple TV shows here once synced. You can also pick a moving one for this device.")
                }
                .onChange(of: picked) { _, item in
                    guard let item else { return }
                    Task {
                        if let data = try? await item.loadTransferable(type: Data.self) { still = !(await model.take(picture: data)) }
                        picked = nil
                    }
                }
                Section {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 40), spacing: 10)], spacing: 10) {
                        ForEach(Accent.all) { one in
                            let chosen = model.preferences.accent == one.name
                            Button { withAnimation(.snappy) { model.preferences.accent = one.name } } label: {
                                Circle().fill(Color(red: one.red, green: one.green, blue: one.blue))
                                    .frame(width: 34, height: 34)
                                    .padding(3)
                                    .overlay(Circle().strokeBorder(.white, lineWidth: chosen ? 2 : 0))
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(one.name)
                        }
                    }
                    .padding(.vertical, 4)
                    .sensoryFeedback(.selection, trigger: model.preferences.accent)
                } header: {
                    Text("Accent color")
                } footer: {
                    Text(model.preferences.accent)
                }
                Section("When Thor opens") {
                    Picker("Animation", selection: $model.preferences.launchLook) {
                        ForEach(LaunchLook.allCases, id: \.self) { Text($0.name).tag($0) }
                    }
                    Toggle("Sound", isOn: $model.preferences.introSound)
                }
                Section("Movies and TV shows") {
                    if let login = model.jelly.login {
                        LabeledContent("Jellyfin", value: login.catalogs ? "Signed in, catalogs" : "Signed in")
                        Button("Sign Out of Jellyfin", role: .destructive) {
                            let client = model.jelly.client
                            model.jelly.keep(nil, for: model.household.activeID)
                            model.jelly.attach(nil)
                            Task { await model.loadJelly(); await client?.signOut() }
                        }
                    } else {
                        NavigationLink("Sign in to Jellyfin") { PhoneJellyfin() }
                    }
                }
                Section("Playing") {
                    Picker("Skip Intro", selection: $model.preferences.skipIntros) {
                        ForEach(SkipIntros.allCases, id: \.self) { Text($0.name).tag($0) }
                    }
                    Toggle("Next episode by itself", isOn: $model.preferences.autoplayNext)
                    Toggle("Catch-up", isOn: $model.preferences.catchUp)
                    if !TrackService.offered.isEmpty {
                        NavigationLink("Trakt and Simkl") { PhoneTracking(model: model) }
                    }
                    NavigationLink("Lists") { PhoneLists() }
                    NavigationLink("Picture and Sound") { PhonePlaybackSettings() }
                    NavigationLink("Hidden channels and groups") { PhoneHidden(model: model) }
                }
                Section("Sports") {
                    NavigationLink("Leagues and teams") { PhoneLeagues() }
                }
                Section("Playlist") {
                    LabeledContent("Signed in to", value: model.account.name)
                    // Sync goes with it, so that signing in to it again brings everything back.
                    Button("Sign Out", role: .destructive) { dismiss(); model.sync.leave(); signOut() }
                }
                Section("About") {
                    NavigationLink("About Thor") { PhoneAbout() }
                    UpdateRow()
                    // For finding out why something doesn't work. Addresses and logins are left out of it.
                    ShareLink("Send the test log", item: TestLog.shared.lines.joined(separator: "\n"))
                }
            }
            .navigationTitle("Settings")
            .phoneWash()
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() } }
        }
    }
}

/// Signing in to the viewer's own Jellyfin server, with a password or with Quick Connect.
struct PhoneJellyfin: View {
    @Environment(PhoneModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var address = ""
    @State private var name = ""
    @State private var password = ""
    @State private var server: JellyfinServer?
    @State private var code: String?
    @State private var waiting: Task<Void, Never>?
    @State private var busy = false
    @State private var trouble: String?

    var body: some View {
        Form {
            if let server {
                Section(server.name) {
                    TextField("Name", text: $name).textInputAutocapitalization(.never).autocorrectionDisabled()
                    SecureField("Password", text: $password)
                    Button("Sign In") {
                        run { try await enter(JellyfinHome.client(server.address).signIn(name, password, at: server)) }
                    }
                    .disabled(name.isEmpty || busy)
                }
                Section("Without typing a password") {
                    if let code {
                        LabeledContent("Enter this code in Jellyfin", value: code).font(.headline)
                    } else {
                        Button("Quick Connect") { quick(server) }
                    }
                }
            } else {
                Section("Server address") {
                    TextField("jellyfin.example.com", text: $address)
                        .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                    Button("Connect") {
                        run { server = try await JellyfinClient.find(address, device: JellyfinHome.device, version: PhoneModel.version) }
                    }
                    .disabled(address.isEmpty || busy)
                }
            }
            if let trouble { Text(trouble).foregroundStyle(.secondary) }
        }
        .overlay { if busy { ShieldWait(height: 80) } }
        .navigationTitle("Jellyfin")
        .onDisappear { waiting?.cancel() }
    }

    private func run(_ job: @escaping () async throws -> Void) {
        trouble = nil
        busy = true
        Task {
            do { try await job() } catch { trouble = error.localizedDescription }
            busy = false
        }
    }

    private func quick(_ server: JellyfinServer) {
        trouble = nil
        waiting = Task {
            let client = JellyfinHome.client(server.address)
            do {
                let asked = try await client.code()
                code = asked.code
                while true {
                    try await Task.sleep(for: .seconds(3))
                    let approved: Bool
                    do { approved = try await client.isApproved(asked.secret) } catch JellyfinError.unreachable { continue }
                    guard approved else { continue }
                    let login = try await client.signIn(secret: asked.secret, at: server)
                    try Task.checkCancellation()
                    await enter(login)
                    return
                }
            } catch {
                guard !Task.isCancelled else { return }
                trouble = code == nil ? error.localizedDescription : "That code has run out. Choose Quick Connect again for a new one."
                code = nil
            }
        }
    }

    private func enter(_ login: JellyfinLogin) async {
        model.jelly.keep(login, for: model.household.activeID)
        model.jelly.attach(login)
        dismiss()
        await model.loadJelly()
    }
}

/// The licenses of what Thor is made of, which have to come with it.
struct PhoneLicenses: View {
    private var files: [URL] {
        (Bundle.main.urls(forResourcesWithExtension: "txt", subdirectory: "Licenses") ?? []).sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    var body: some View {
        List(files, id: \.self) { file in
            NavigationLink(file.deletingPathExtension().lastPathComponent) {
                ScrollView {
                    Text((try? String(contentsOf: file, encoding: .utf8)) ?? "").font(.footnote).padding()
                }
                .navigationTitle(file.deletingPathExtension().lastPathComponent)
            }
        }
        .navigationTitle("Licenses")
    }
}
