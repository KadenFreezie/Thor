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
    @State private var query = ""

    /// The Apple TV's tiles, without what is only about a TV.
    private enum Place: String, CaseIterable, Identifiable {
        case home, player, media, guide, sports, titles, playlist, connection, look, profiles, account, log, about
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
            case .log: return "Report a Problem"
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
            case .log: return "ladybug"
            case .about: return "info.circle"
            }
        }
    }

    @Environment(\.horizontalSizeClass) private var size

    var body: some View {
        NavigationStack {
            Group {
                if query.isEmpty { tiles } else { found }
            }
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search Settings")
            .autocorrectionDisabled()
            .navigationTitle("Settings")
            .phoneWash()
            .toolbar { Button("Done") { dismiss() } }
        }
    }

    private var tiles: some View {
        ScrollView {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: size == .regular ? 3 : 2), spacing: 12) {
                ForEach(Place.allCases.filter { $0 != .account || Sync.isOffered }) { place in
                    NavigationLink { page(place) } label: { tile(place) }
                        .buttonStyle(PhonePress())
                }
            }
            .padding()
        }
    }

    /// The settings the phone has, under the names the Apple TV's search knows them by, and where each is.
    private static let places: [String: Place] = [
        "Start with": .home, "Change every": .home, "Games": .home, "Favorite channels": .home, "Recent channels": .home, "Order of the rows on Home": .home,
        "Skip intros and recaps": .player, "Play the next episode": .player, "Controls stay up for": .player, "Start over and past shows": .player,
        "Big plays on the timeline": .player, "Stop when nobody presses anything": .player,
        "Engine for live channels": .media, "Pause and rewind live TV": .media, "Smooth motion": .media, "Aspect ratio": .media, "Upscaling": .media,
        "Look": .media, "Brightness": .media, "Contrast": .media, "Color": .media, "Reset picture": .media, "Preferred audio language": .media,
        "Surround by default": .media, "Clearer voices": .media, "Volume leveling": .media, "Volume boost": .media, "Tone": .media, "Audio delay": .media,
        "Subtitles by default": .media, "Preferred subtitle language": .media, "Subtitle size": .media, "Subtitle style": .media,
        "Softer subtitles in HDR": .media, "Read subtitles aloud": .media, "OpenSubtitles key": .media,
        "Time offset": .guide, "Past shows time correction": .guide, "Remind me": .guide, "Update TV guide": .guide, "Order of the groups": .guide,
        "One entry per channel": .guide, "Extra guide link": .guide,
        "Engine for movies and episodes": .connection, "Buffer": .connection, "Reconnect": .connection, "Live stream format": .connection,
        "HLS quality": .connection, "User-Agent": .connection, "Clear failovers": .connection,
        "Show movies": .titles, "Show TV shows": .titles, "Jellyfin": .titles, "Trakt and Simkl": .titles, "Lists": .titles,
        "Auto play first source": .titles, "Auto play previous source": .titles, "Sources first": .titles,
        "Add another playlist": .playlist, "Remove a playlist": .playlist, "When the subscription ends": .playlist, "Update playlists": .playlist,
        "Hide groups and channels": .playlist,
        "Hide all scores": .sports,
        "Accent color": .look, "Accent fill or outline": .look, "Rainbow outline": .look, "Changing pages": .look, "Moving icons": .look,
        "Movies & TV layout": .look, "Compact guide": .look, "Games in the big picture": .home, "Artwork behind rows": .home, "24-hour clock": .look, "Animations": .look, "Which launch animation": .look, "Launch sound": .look,
        "Profiles": .profiles, "Always ask who's watching": .profiles,
        "Thor account": .account,
        "Test log": .log, "Report a problem": .log,
        "What's New": .about, "Version": .about, "Privacy": .about, "Licenses": .about,
    ]

    private var found: some View {
        let hits: [(entry: SettingsIndex.Entry, place: Place)] = SettingsIndex.find(query).compactMap { entry in
            guard let place = Self.places[entry.title], place != .account || Sync.isOffered else { return nil }
            return (entry: entry, place: place)
        }
        return ThorList {
            ForEach(hits, id: \.entry.id) { hit in
                NavigationLink { page(hit.place) } label: {
                    VStack(alignment: .leading) {
                        Text(hit.entry.title)
                        Text(hit.place.name).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            if hits.isEmpty { Text("No setting by that name").foregroundStyle(.secondary) }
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
            case .log: PhoneLog()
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
            Picker("Skip intros and recaps", selection: $model.preferences.skipIntros) {
                ForEach(SkipIntros.allCases, id: \.self) { Text($0.name).tag($0) }
            }
            Toggle("Play the next episode", isOn: $model.preferences.autoplayNext)
            Picker("Controls stay up for", selection: $model.preferences.controlsTime) {
                ForEach([3, 5, 10], id: \.self) { Text("\($0) seconds").tag($0) }
            }
            Toggle("Start over and past shows", isOn: $model.preferences.catchUp)
            Toggle("Big plays on the timeline", isOn: $model.preferences.bigPlays)
            Picker("Stop when nobody presses anything", selection: $model.preferences.idleHours) {
                Text("Never").tag(0)
                ForEach([2, 4, 6], id: \.self) { Text("After \($0) hours").tag($0) }
            }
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
                Picker("Sources first", selection: Binding(get: { model.preferences.firstSharpness }, set: { model.preferences.firstSharpness = $0 })) {
                    Text("Server's order").tag("")
                    ForEach(["4K", "1080p", "720p"], id: \.self) { Text($0).tag($0) }
                }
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
                // Outline and rainbow as on the Apple TV: picking the outline switches the rainbow off.
                Picker("Accent fill or outline", selection: Binding(get: { model.preferences.accentOutline }, set: { on in
                    model.preferences.accentOutline = on
                    if on { model.preferences.rainbow = false }
                })) {
                    Text("Fill").tag(false)
                    Text("Outline").tag(true)
                }
                Toggle("Rainbow outline", isOn: $model.preferences.rainbow)
            }
            Section {
                Picker("Changing pages", selection: $model.preferences.pageMotion) {
                    ForEach(PageMotion.allCases.filter { $0 != .parts || model.preferences.pageMotion == .parts }, id: \.self) { Text($0.name).tag($0) }
                }
                Picker("Moving icons", selection: $model.preferences.iconMotion) {
                    ForEach(IconMotion.allCases, id: \.self) { Text($0.name).tag($0) }
                }
            }
            Section {
                Picker("Movies & TV layout", selection: $model.preferences.titleLook) {
                    ForEach(TitleLook.allCases, id: \.self) { Text($0.name).tag($0) }
                }
                Toggle("Compact guide", isOn: $model.preferences.compactGuide)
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
                Toggle("Games in the big picture", isOn: $model.preferences.heroGames)
                Toggle("Artwork behind rows", isOn: $model.preferences.rowArt)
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
