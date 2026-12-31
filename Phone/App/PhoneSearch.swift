import SwiftUI

struct PhoneSearch: View {
    private enum Scope: String, CaseIterable {
        case all = "All", channels = "Channels", programmes = "Programs", titles = "Movies & TV", games = "Games"
    }

    @Environment(PhoneModel.self) private var model
    @State private var words = ""
    @State private var scope = Scope.all
    @State private var titles: [Title] = []
    @State private var programmes = GuideSearch.Result()
    @State private var channels: [Playable] = []
    /// What the answers are for.
    @State private var answered = ""
    @State private var opened: Title?
    @State private var problem: String?
    /// The last few, newest first, one to a line.
    @AppStorage("phoneRecentSearches") private var kept = ""

    private var searching: Bool { words.count > 1 }
    private var recent: [String] { kept.split(separator: "\n").map(String.init) }

    var body: some View {
        NavigationStack {
            List {
                if searching { results } else { start }
            }
            .listStyle(.plain)
            .scrollDismissesKeyboard(.immediately)
            .overlay {
                if searching, nothing {
                    if answered != words {
                        ShieldWait(height: 80)
                    } else if let problem {
                        ContentUnavailableView(problem, systemImage: "wifi.slash")
                    } else {
                        ContentUnavailableView.search(text: words)
                    }
                }
            }
            .safeAreaInset(edge: .top) { bar }
            .navigationTitle("Search")
            .navigationDestination(for: Title.self) { PhoneDetail(title: $0) }
            .navigationDestination(for: Game.self) { PhoneGame(game: $0) }
            .navigationDestination(item: $opened) { PhoneDetail(title: $0) }
            .phoneWash()
        }
        .task(id: words) {
            // A moment's rest, so that a server isn't asked about every letter.
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }
            let asked = words
            programmes = GuideSearch.Result()
            problem = nil
            let all = model.allShown
            let hits = asked.count > 1 ? await Task.detached { Array(all.lazy.filter { $0.title.localizedStandardContains(asked) }.prefix(50)) }.value : []
            guard !Task.isCancelled else { return }
            channels = hits
            do { titles = asked.count > 1 ? try await model.found(asked) : [] } catch {
                if Task.isCancelled { return }
                titles = []
                problem = error.localizedDescription
            }
            guard !Task.isCancelled else { return }
            // Shown at once: the programs wait for the whole guide, which can take a while.
            answered = asked
            let listed = asked.count > 1 ? await model.search(guide: asked) : GuideSearch.Result()
            if !Task.isCancelled { programmes = listed }
        }
    }

    /// The field, and what to look through.
    private var bar: some View {
        VStack(spacing: 2) {
            ThorSearchField(prompt: "Channels, programs, movies, teams", text: $words) { remember() }
            if searching {
                ScrollView(.horizontal) {
                    HStack {
                        ForEach(Scope.allCases, id: \.self) { one in
                            if scope == one {
                                Button(one.rawValue) { scope = one }.buttonStyle(.glassProminent).tint(model.tint).foregroundStyle(model.onTint)
                            } else {
                                Button(one.rawValue) { scope = one }.buttonStyle(.glass)
                            }
                        }
                    }
                    .padding(.horizontal)
                }
                .scrollIndicators(.hidden)
            }
        }
    }

    /// Before anything is typed.
    @ViewBuilder private var start: some View {
        // Without them a search for a film finds nothing, which looks broken.
        if !model.hasTitles, model.titlesReady, !model.profile.kids {
            Section {
                link("Sign in to Jellyfin", "film") { PhoneJellyfin() }
            } footer: {
                Text("This profile has no movies or TV shows yet, so only channels and games are searched.")
            }
        }
        Section {
            link("Favorites", "heart.fill") { PhoneFavoritesPage() }
            link("Calendar", "calendar") { PhoneCalendar() }
            if model.hasTitles { link("Discover", "safari") { PhoneDiscover() } }
        }
        if !recent.isEmpty {
            Section {
                ForEach(recent, id: \.self) { one in
                    Button { words = one } label: { Label(one, systemImage: "clock") }
                        .foregroundStyle(.white)
                        .listRowBackground(Color.clear)
                }
                .onDelete { gone in
                    var left = recent
                    left.remove(atOffsets: gone)
                    kept = left.joined(separator: "\n")
                }
            } header: {
                HStack {
                    Text("Recent searches")
                    Spacer()
                    Button("Clear") { kept = "" }
                }
            }
        }
        let lately = model.shown(model.library.recentChannels)
        if !lately.isEmpty {
            Section("Lately watched") {
                ForEach(lately.prefix(8)) { PhoneChannelRow(channel: $0, list: lately).listRowBackground(Color.clear) }
            }
        }
    }

    private func link<Page: View>(_ name: String, _ symbol: String, @ViewBuilder to page: @escaping () -> Page) -> some View {
        NavigationLink { page() } label: {
            Label { Text(name).font(.headline) } icon: { Image(systemName: symbol).foregroundStyle(model.tint) }
        }
        .listRowBackground(Color.clear)
    }

    private func wants(_ one: Scope) -> Bool { scope == .all || scope == one }

    private var nothing: Bool {
        (!wants(.channels) || channels.isEmpty) && (!wants(.programmes) || programmes.now.isEmpty && programmes.later.isEmpty)
            && (!wants(.titles) || titles.isEmpty) && (!wants(.games) || games.isEmpty)
    }

    @ViewBuilder private var results: some View {
        if wants(.channels) {
            let list = channels
            if !list.isEmpty {
                Section("Channels") {
                    ForEach(list) { PhoneChannelRow(channel: $0, list: list).listRowBackground(Color.clear) }
                }
            }
        }
        if wants(.programmes) {
            hits("On now", programmes.now)
            hits("Coming up", programmes.later)
        }
        if wants(.games) {
            let list = games
            if !list.isEmpty {
                Section("Games") {
                    ForEach(list) { game in
                        NavigationLink(value: game) { PhoneGameCard(game: game) }.listRowBackground(Color.clear)
                    }
                }
            }
        }
        if wants(.titles) {
            posters("Movies", titles.filter { if case .movie = $0 { return true } else { return false } })
            posters("TV shows", titles.filter { if case .series = $0 { return true } else { return false } })
        }
    }

    @ViewBuilder private func posters(_ name: String, _ list: [Title]) -> some View {
        if !list.isEmpty {
            Section(name) {
                ScrollView(.horizontal) {
                    LazyHStack(alignment: .top, spacing: 12) {
                        // Buttons: a list would make one link of a whole row of them.
                        ForEach(list) { title in
                            Button { remember(); opened = title } label: { PhonePoster(title: title) }.buttonStyle(PhonePress())
                        }
                    }
                }
                .scrollIndicators(.hidden)
                .listRowBackground(Color.clear)
            }
        }
    }

    @ViewBuilder private func hits(_ name: String, _ list: [GuideSearch.Hit]) -> some View {
        if !list.isEmpty {
            Section(name) {
                ForEach(list) { hit in
                    Button { remember(); model.play(hit.channel) } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(hit.programme.title).font(.headline).lineLimit(1)
                            Text("\(hit.channel.title) · \(hit.programme.start.dayAndTime)").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .foregroundStyle(.white)
                    .listRowBackground(Color.clear)
                }
            }
        }
    }

    /// Among the games Thor has read lately.
    private var games: [Game] {
        guard searching else { return [] }
        var seen = Set<Game.ID>()
        let found = model.sports.boards.values.joined().filter { game in
            ([game.title, game.league.name, game.away?.team.name, game.home?.team.name].compactMap { $0 })
                .contains { $0.localizedStandardContains(words) } && seen.insert(game.id).inserted
        }
        return Array(found.sorted { $0.start < $1.start }.prefix(20))
    }

    private func remember() {
        let one = words.trimmingCharacters(in: .whitespaces)
        guard one.count > 1 else { return }
        kept = ([one] + recent.filter { $0.caseInsensitiveCompare(one) != .orderedSame }).prefix(6).joined(separator: "\n")
    }
}
