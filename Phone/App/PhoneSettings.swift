import SwiftUI
import PhotosUI

struct PhoneSettings: View {
    let signOut: () -> Void
    @Environment(PhoneModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var picked: PhotosPickerItem?
    @State private var still = false
    @State private var adding = false
    @State private var editing = false
    @State private var touring = false
    @State private var cleared = false

    /// The Apple TV's tiles, without what is only about a TV.
    private enum Place: String, CaseIterable, Identifiable {
        case home, player, media, guide, sports, titles, playlist, connection, look, profiles, account, about
        var id: String { rawValue }
        var name: String {
            switch self {
            case .home: return "Home"
            case .player: return "Player"
            case .media: return "Picture and Sound"
            case .guide: return "TV Guide"
            case .connection: return "Connection"
            case .sports: return "Sports"
            case .titles: return "Movies and TV"
            case .playlist: return "Playlist"
            case .look: return "Appearance"
            case .profiles: return "Profiles"
            case .account: return "Thor Account"
            case .about: return "About"
            }
        }
        var icon: String {
            switch self {
            case .home: return "house.fill"
            case .player: return "play.fill"
            case .media: return "speaker.wave.2.fill"
            case .guide: return "calendar"
            case .connection: return "antenna.radiowaves.left.and.right"
            case .sports: return "trophy.fill"
            case .titles: return "film"
            case .playlist: return "list.bullet"
            case .look: return "paintbrush.fill"
            case .profiles: return "person.crop.circle"
            case .account: return "arrow.triangle.2.circlepath"
            case .about: return "info.circle"
            }
        }
    }

    @Environment(\.horizontalSizeClass) private var size

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: size == .regular ? 3 : 2), spacing: 12) {
                    ForEach(Place.allCases.filter { $0 != .account || Sync.isOffered }) { place in
                        NavigationLink { page(place) } label: { tile(place) }
                            .buttonStyle(PhonePress())
                    }
                }
                .padding()
            }
            .navigationTitle("Settings")
            .phoneWash()
            .toolbar { Button("Done") { dismiss() } }
        }
    }

    /// Its name says what is behind it, so there is nothing else on it.
    private func tile(_ place: Place) -> some View {
        VStack(alignment: .leading) {
            Image(systemName: place.icon).font(.title.weight(.semibold))
            Spacer(minLength: 8)
            Text(place.name).font(.headline).lineLimit(1).minimumScaleFactor(0.8)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: 118)
        .background(Color(white: 0.086))
        .phoneCard(PhoneShape.tile)
        .foregroundStyle(.white)
    }

    @ViewBuilder private func page(_ place: Place) -> some View {
        Group {
            switch place {
            case .home: PhoneHomeSettings()
            case .player: playing
            case .media: PhonePlaybackSettings()
            case .guide: PhoneGuideSettings()
            case .connection: PhoneConnection()
            case .sports: PhoneLeagues()
            case .titles: titles
            case .playlist: playlist
            case .look: look
            case .profiles: profiles
            case .account: PhoneAccount(model: model)
            case .about: about
            }
        }
        .navigationTitle(place.name)
        .navigationBarTitleDisplayMode(.inline)
        .phoneWash()
    }

    private var playing: some View {
        @Bindable var model = model
        return ThorList {
            Picker("Skip Intro", selection: $model.preferences.skipIntros) {
                ForEach(SkipIntros.allCases, id: \.self) { Text($0.name).tag($0) }
            }
            Toggle("Next episode by itself", isOn: $model.preferences.autoplayNext)
            Picker("Controls stay up for", selection: $model.preferences.controlsTime) {
                ForEach([3, 5, 10], id: \.self) { Text("\($0) seconds").tag($0) }
            }
            Toggle("Catch-up", isOn: $model.preferences.catchUp)
            Toggle("Big plays on the timeline", isOn: $model.preferences.bigPlays)
        }
    }

    private var titles: some View {
        @Bindable var model = model
        return ThorList {
            Section {
                Toggle("Movies", isOn: $model.showMovies)
                Toggle("TV shows", isOn: $model.showSeries)
                if model.jelly.login == nil {
                    NavigationLink("Arrange movie categories") { PhoneGroups(section: .movies) }
                    NavigationLink("Arrange show categories") { PhoneGroups(section: .series) }
                }
            }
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
            if !TrackService.offered.isEmpty {
                NavigationLink("Trakt and Simkl") { PhoneTracking(model: model) }
            }
            NavigationLink("Lists") { PhoneLists() }
            if model.jelly.login?.catalogs == true {
                Toggle("Auto play first source", isOn: Binding(get: { !model.preferences.pickSource }, set: { model.preferences.pickSource = !$0 }))
                Toggle("Auto play previous source", isOn: Binding(get: { model.preferences.previousSource }, set: { model.preferences.previousSource = $0 }))
            }
        }
    }

    private var playlist: some View {
        let others = PhoneLogin.all().filter { $0.id != model.account.id }
        return ThorList {
            Section {
                LabeledContent("Signed in to", value: model.account.name)
                if let info = model.info {
                    if !info.status.isEmpty { LabeledContent("Status", value: info.status) }
                    if let ends = info.expires { LabeledContent("Ends", value: ends.formatted(date: .long, time: .omitted)) }
                    if let most = info.maxConnections { LabeledContent("Streams at once", value: "\(most)") }
                }
                Picker("Update channels", selection: Binding(get: { model.preferences.listRefresh }, set: { model.preferences.listRefresh = $0 })) {
                    ForEach(Refresh.allCases, id: \.self) { Text($0.name).tag($0) }
                }
                Button("Update Now") { dismiss(); Task { await model.updateNow() } }
                Button("Edit Login") { editing = true }
            }
            ForEach(others, id: \.id) { other in
                Button("Switch to \(other.name)") { dismiss(); model.brought(other) }
            }
            Button("Add a Playlist") { adding = true }
            NavigationLink("Hidden channels and groups") { PhoneHidden(model: model) }
            // With the last one sync goes too, so that signing in to it again brings everything back.
            Button(others.isEmpty ? "Sign Out" : "Remove This Playlist", role: .destructive) {
                dismiss()
                if others.isEmpty { model.sync.leave() }
                signOut()
            }
        }
        .sheet(isPresented: $editing) {
            PhoneSignIn(editing: model.account) { new in
                editing = false
                dismiss()
                model.carry(to: new)
                if new.id != model.account.id { PhoneLogin.remove(model.account.id) }
                model.brought(new)
            }
        }
        .sheet(isPresented: $adding) {
            PhoneSignIn { new in
                adding = false
                dismiss()
                model.brought(new)
            }
        }
    }

    private var look: some View {
        @Bindable var model = model
        return ThorList {
            Section {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 40), spacing: 10)], spacing: 10) {
                    ForEach(Accent.all) { one in
                        let chosen = model.preferences.accent == one.name
                        Button { withAnimation(.snappy) { model.preferences.accent = one.name } } label: {
                            PhoneShape.badge.fill(Color(red: one.red, green: one.green, blue: one.blue))
                                .frame(width: 34, height: 34)
                                .padding(3)
                                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(.white, lineWidth: chosen ? 2 : 0))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(one.name)
                    }
                }
                .padding(.vertical, 4)
                .sensoryFeedback(.selection, trigger: model.preferences.accent)
            } header: {
                Text("Accent color · \(model.preferences.accent)")
            }
            Section {
                Toggle("24-hour clock", isOn: $model.preferences.fullClock)
                Toggle("Animations", isOn: $model.preferences.animations)
            }
            Section("When Thor opens") {
                Picker("Animation", selection: $model.preferences.launchLook) {
                    ForEach(LaunchLook.allCases, id: \.self) { Text($0.name).tag($0) }
                }
                Toggle("Sound", isOn: $model.preferences.introSound)
            }
        }
    }

    private var profiles: some View {
        ThorList {
            Section {
                HStack(spacing: 14) {
                    Face(profile: model.face(model.profile), size: 56)
                    Text(model.profile.name).font(.headline)
                }
                PhotosPicker("Choose a moving picture", selection: $picked, matching: .images)
                PinRow()
                Button("Switch Profile") { dismiss(); model.choosingProfile = true }
                Toggle("Always ask who's watching", isOn: Binding(get: { model.preferences.askProfile }, set: { model.preferences.askProfile = $0 }))
            } footer: {
                Text(still ? "That picture doesn't move. Pick a GIF." : "Your picture from the Apple TV shows here once synced. You can also pick a moving one for this device.")
            }
        }
        .onChange(of: picked) { _, item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self) { still = !(await model.take(picture: data)) }
                picked = nil
            }
        }
    }

    private var about: some View {
        ThorList {
            NavigationLink("About Thor") { PhoneAbout() }
            NavigationLink("What's New") { PhoneNews() }
            Button("Guided Tour") { touring = true }
            UpdateRow()
            Button("Clear Saved Lists and Pictures") {
                Kept.shelf.clear()
                try? FileManager.default.removeItem(at: Kept.pictures)
                cleared = true
            }
            .disabled(cleared)
            // For finding out why something doesn't work. Addresses and logins are left out of it.
            ShareLink("Send the test log", item: TestLog.shared.lines.joined(separator: "\n"))
        }
        .fullScreenCover(isPresented: $touring) { PhoneTour { touring = false }.environment(model) }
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
        ThorList {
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

/// What Home shows, in which order, and the page Thor opens on.
struct PhoneHomeSettings: View {
    @Environment(PhoneModel.self) private var model

    var body: some View {
        @Bindable var model = model
        let rows = model.preferences.homeOrder.filter { $0 != .recordings }
        ThorList {
            Section {
                Picker("Open on", selection: $model.preferences.startPage) {
                    ForEach(StartPage.allCases, id: \.self) { Text($0.name).tag($0) }
                }
                Picker("Big picture moves on", selection: $model.preferences.heroSeconds) {
                    Text("Never").tag(0)
                    ForEach([6, 9, 15, 30], id: \.self) { Text("After \($0) s").tag($0) }
                }
            }
            Section("Rows") {
                ForEach(rows, id: \.self) { part in
                    Toggle(part.name, isOn: Binding(
                        get: { !model.hiddenRows.contains(part.rawValue) },
                        set: { model.show(row: part, $0) }))
                }
                .onMove { from, to in
                    var next = rows
                    next.move(fromOffsets: from, toOffset: to)
                    model.preferences.homeOrder = HomePart.whole(next)
                }
            }
        }
        .toolbar { EditButton() }
    }
}
