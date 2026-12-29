import SwiftUI

/// Settings > Movies and TV > Jellyfin: signing in to one's own server, for the profile in use.
struct JellyfinRows: View {
    @Environment(AppModel.self) private var model
    @State private var typed = ""
    /// The one that answered, which is then signed in to.
    @State private var server: JellyfinServer?
    @State private var people: [JellyfinPerson] = []
    @State private var name = ""
    @State private var password = ""
    /// What Quick Connect wants typed on another device.
    @State private var code: String?
    @State private var trouble: String?
    @State private var busy = false
    @State private var leaving = false
    @State private var work: Task<Void, Never>?
    @State private var waiting: Task<Void, Never>?
    @FocusState private var focus: Spot?

    private enum Spot: Hashable { case address, person(String), quick, name, password, again, done }

    var body: some View {
        Group {
            if model.profile.kids {
                words("A kids profile has no movies and TV shows, so there is nothing to sign in to here.")
            } else if let login = model.jellyfin {
                inside(login)
            } else if let server {
                door(server)
            } else {
                address
            }
        }
        .onAppear {
            // Whoever has set it up for one profile needn't type it again for the next.
            if typed.isEmpty { typed = model.jelly.links.sorted { $0.key < $1.key }.first?.value.server ?? "" }
        }
        .onDisappear(perform: stop)
        // Signed in from the phone, perhaps, or signed out.
        .onChange(of: model.jellyfin?.mark) { _, mark in
            stop()
            server = nil
            trouble = nil
            password = ""
            land(on: mark == nil ? .address : .done)
        }
        .alert("Sign out of Jellyfin?", isPresented: $leaving) {
            Button("Sign out", role: .destructive) { model.rearrange(); model.signOutJellyfin() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Movies and TV shows come from your provider again. Nothing on your server changes.")
        }
    }

    // MARK: The three pages

    @ViewBuilder private var address: some View {
        PanelHeading(text: "Jellyfin for \(model.profile.name)")
        words("Movies and TV shows then come from your own Jellyfin server in place of your provider. Live TV and sports stay as they are.")
        TextField("Address of your server", text: $typed)
            .keyboardType(.URL)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .fieldBase()
            .focused($focus, equals: .address)
            .onSubmit(find)
        PanelRow(title: "Continue", note: "Such as jellyfin.example.com, or mynas.local:8096 at home", value: busy ? "Looking" : nil, icon: "chevron.right", action: find)
        problem
        PanelHeading(text: "Or with your phone")
        HStack(spacing: 34) {
            PhoneCode(size: 210, page: "jellyfin")
            Text("Scan this to type or paste everything there, which is easier for a long address. Use the same Wi-Fi.")
                .font(.system(size: 24)).foregroundStyle(Theme.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 14)
    }

    @ViewBuilder private func door(_ server: JellyfinServer) -> some View {
        PanelHeading(text: "\(server.name), for \(model.profile.name)")
        ForEach(people) { person in
            PanelRow(title: person.name, note: person.hasPassword ? "Click to type the password" : "Click to sign in", icon: "person.crop.circle") {
                name = person.name
                if person.hasPassword { focus = .password } else { signIn(person.name, "", server) }
            }
            .focused($focus, equals: .person(person.id))
        }
        PanelRow(title: "Quick Connect", note: "Sign in with a code, from a device that is signed in already", value: waiting == nil ? nil : "Waiting", icon: "number") {
            if waiting == nil { quick(server) } else { hush() }
        }
        .focused($focus, equals: .quick)
        if let code {
            VStack(alignment: .leading, spacing: 10) {
                Text(code).font(.system(size: 64, weight: .heavy, design: .monospaced)).kerning(6)
                    .accessibilityLabel(code.map(String.init).joined(separator: " "))
                Text("On your phone or computer, open Jellyfin, choose Quick Connect in your user menu and type this code. Thor signs in by itself.")
                    .font(.system(size: 24)).foregroundStyle(Theme.secondary).fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 34)
            .padding(.vertical, 14)
        }
        PanelHeading(text: "Name and password")
        TextField("Name", text: $name)
            .textContentType(.username)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .fieldBase()
            .focused($focus, equals: .name)
        SecureField("Password", text: $password)
            .textContentType(.password)
            .fieldBase()
            .focused($focus, equals: .password)
            .onSubmit { signIn(name, password, server) }
        PanelRow(title: "Sign in", value: busy ? "One moment" : nil, icon: "arrow.right") { signIn(name, password, server) }
        problem
        PanelRow(title: "Another server", icon: "arrow.uturn.backward") {
            stop()
            model.rearrange()
            trouble = nil
            password = ""
            self.server = nil
            land(on: .address)
        }
        .focused($focus, equals: .again)
    }

    @ViewBuilder private func inside(_ login: JellyfinLogin) -> some View {
        PanelHeading(text: "Jellyfin for \(model.profile.name)")
        PanelRow(title: login.serverName, note: "Your movies and TV shows come from here", value: login.userName) {}
            .focused($focus, equals: .done)
        PanelRow(title: "Sign out", note: "Goes back to your provider's movies and TV shows", icon: "rectangle.portrait.and.arrow.right") { leaving = true }
        words("Favorites, Continue watching and what you've watched are the server's own, so they are the same in every Jellyfin app you use. Live TV and sports stay with your provider.")
        words("If your server also reports to Trakt or Simkl, connect them in only one of the two places, or everything is counted twice.")
    }

    // MARK: Signing in

    private func find() {
        guard !busy, !typed.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        let asked = typed
        run {
            let found = try await JellyfinClient.find(asked, device: JellyfinHome.device, version: AppModel.version)
            let names = await JellyfinHome.client(found.address).people()
            try Task.checkCancellation()
            model.rearrange()
            people = Array(names.prefix(12))
            name = ""
            password = ""
            server = found
            land(on: people.first.map { Spot.person($0.id) } ?? Spot.quick)
        }
    }

    private func signIn(_ name: String, _ password: String, _ server: JellyfinServer) {
        let name = name.trimmingCharacters(in: .whitespaces)
        guard !busy else { return }
        guard !name.isEmpty else { focus = .name; return }
        let whose = model.profile.id
        run {
            let login = try await JellyfinHome.client(server.address).signIn(name, password, at: server)
            try Task.checkCancellation()
            enter(login, whose)
        }
    }

    private func quick(_ server: JellyfinServer) {
        hush()
        trouble = nil
        let whose = model.profile.id
        waiting = Task {
            defer { if !Task.isCancelled { waiting = nil; code = nil } }
            let client = JellyfinHome.client(server.address)
            do {
                let asked = try await client.code()
                try Task.checkCancellation()
                code = asked.code
                while true {
                    try await Task.sleep(for: .seconds(3))
                    let approved: Bool
                    do { approved = try await client.isApproved(asked.secret) } catch JellyfinError.unreachable { continue }
                    guard approved else { continue }
                    let login = try await client.signIn(secret: asked.secret, at: server)
                    try Task.checkCancellation()
                    enter(login, whose)
                    return
                }
            } catch {
                guard !Task.isCancelled else { return }
                // Once a code was shown, being turned away means that its time is up.
                trouble = code == nil ? error.localizedDescription : "That code has run out. Choose Quick Connect again for a new one."
            }
        }
    }

    private func enter(_ login: JellyfinLogin, _ whose: String) {
        // Somebody else may be watching by now.
        guard model.profile.id == whose, !model.profile.kids else { return }
        model.rearrange()
        model.signInJellyfin(login)
    }

    private func run(_ job: @escaping () async throws -> Void) {
        trouble = nil
        busy = true
        work = Task {
            do { try await job() } catch {
                guard !Task.isCancelled else { return }
                trouble = error.localizedDescription
                testLog("Jellyfin: signing in didn't work, \(error.localizedDescription)")
            }
            busy = false
        }
    }

    /// The page is left, or goes on to something else.
    private func stop() {
        work?.cancel()
        work = nil
        busy = false
        hush()
    }

    private func hush() {
        waiting?.cancel()
        waiting = nil
        code = nil
    }

    /// The highlight can only go to what is on screen, and that takes a moment.
    private func land(on spot: Spot) {
        Task {
            for (i, wait) in [60, 200, 300].enumerated() {
                try? await Task.sleep(for: .milliseconds(wait))
                guard !model.menuOpen, i == 0 || focus == nil else { return }
                focus = spot
            }
        }
    }

    // MARK: Words

    @ViewBuilder private var problem: some View {
        if let trouble { words(trouble, color: Color(red: 1, green: 0.55, blue: 0.5)) }
    }

    private func words(_ text: String, color: Color = Theme.faint) -> some View {
        Text(text).font(.system(size: 24)).foregroundStyle(color).fixedSize(horizontal: false, vertical: true).padding(.horizontal, 34).padding(.vertical, 8)
    }
}

/// The viewer's own key for The Movie Database: looked at before it is kept, whether it was typed here or on the phone.
enum MovieKey {
    /// Nil when it works, or else what is wrong with it.
    static func trouble(_ key: String) async -> String? {
        guard key.count >= 20, key.allSatisfy({ $0.isASCII && !$0.isWhitespace }), let request = MovieDatabase.check(key) else { return "That doesn't look like a TMDB key. Copy the whole of it." }
        guard let answer = try? await URLSession.shared.data(for: request) else { return "TMDB doesn't answer. Try again in a moment." }
        switch (answer.1 as? HTTPURLResponse)?.statusCode {
        case 200?: return nil
        case 401?: return "TMDB doesn't know that key. Copy it once more, all of it."
        default: return "TMDB couldn't check the key. Try again in a moment."
        }
    }
}

/// Settings > Movies and TV > TMDB key.
struct MovieKeyRows: View {
    @Environment(AppModel.self) private var model
    @Environment(PhoneSetup.self) private var phone
    @State private var typed = ""
    @State private var has = MovieDatabase.own != nil
    @State private var trouble: String?
    @State private var busy = false
    @State private var asked = false
    @State private var work: Task<Void, Never>?

    var body: some View {
        Group {
            PanelHeading(text: "Your own TMDB key")
            words("With a key, Thor adds cast photos, logos, age ratings and more to your provider's movies and TV shows. With Jellyfin you don't need one: your server sends all of that itself.")
            // Always there, so that it stays the same field while someone types.
            SecureField(has ? "Type another key to replace it" : "Type your key", text: $typed)
                .fieldBase()
                .onSubmit(save)
            PanelRow(title: "Save", note: "Thor asks TMDB first whether it works", value: busy ? "Checking" : has ? "Set" : "Not set", icon: "checkmark", action: save)
            if let trouble { words(trouble, color: Color(red: 1, green: 0.55, blue: 0.5)) }
            if has { PanelRow(title: "Remove the key", note: "It is deleted from this Apple TV", icon: "trash") { asked = true } }
            PanelHeading(text: "Or with your phone")
            HStack(spacing: 34) {
                PhoneCode(size: 210, page: "tmdb")
                Text("Keys are long. Scan this to paste yours on your phone. Use the same Wi-Fi.")
                    .font(.system(size: 24)).foregroundStyle(Theme.secondary).fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 22)
            .padding(.vertical, 14)
            words("To get one, make an account at themoviedb.org and look under Settings > API. Both the API key and the longer read access token work. It is yours, so TMDB's terms are between you and them. It stays on this Apple TV, and is in no backup and no sync.")
            words(MovieDatabase.notice)
        }
        .onChange(of: phone.changes) { _, _ in look() }
        .onDisappear { work?.cancel() }
        .alert("Remove the TMDB key?", isPresented: $asked) {
            Button("Remove", role: .destructive) { model.rearrange(); model.useMovieKey(nil); look() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Titles show what your provider sends. You can add the key again at any time.")
        }
    }

    private func look() { has = MovieDatabase.own != nil }

    private func save() {
        let key = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !busy, !key.isEmpty else { return }
        trouble = nil
        busy = true
        work = Task {
            let wrong = await MovieKey.trouble(key)
            busy = false
            guard !Task.isCancelled else { return }
            trouble = wrong
            guard wrong == nil else { return }
            model.useMovieKey(key)
            typed = ""
            look()
        }
    }

    private func words(_ text: String, color: Color = Theme.faint) -> some View {
        Text(text).font(.system(size: 24)).foregroundStyle(color).fixedSize(horizontal: false, vertical: true).padding(.horizontal, 34).padding(.vertical, 8)
    }
}
