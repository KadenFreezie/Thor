import SwiftUI

struct SearchView: View {
    @Environment(AppModel.self) private var model
    @State private var text = ""
    /// The one playlist whose live TV is searched. Nil for all of them.
    @State private var playlist: String?
    @State private var guide = GuideSearch.Result()
    @State private var movies: [Title] = []
    @State private var series: [Title] = []
    /// What the results on show are for.
    @State private var answered = ""
    /// What a Jellyfin server found, and for which words.
    @State private var far: [Title] = []
    @State private var farFor = ""

    @Environment(\.pageInset) private var inset

    var body: some View {
        let movies = self.movies + beyond(self.movies, series: false), series = self.series + beyond(self.series, series: true)
        ZStack {
            Theme.canvas.ignoresSafeArea()
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 50) {
                    VStack(spacing: 30) {
                        TextField(prompt, text: $text)
                            .autocorrectionDisabled()
                            .fieldBase(prompt, text, icon: "magnifyingglass")
                            // In the middle, clear of the menu's pill in the corner.
                            .frame(width: 1000)
                        if scope != .titles, !model.others.isEmpty {
                            TitleMenu(name: "Live TV from", value: only.map { model.title(of: $0) } ?? "All playlists", row: false,
                                      options: playlists,
                                      now: only?.id) { playlist = $0 }
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .entrance(0)
                    .focusSection()
                    ForEach(SearchPart.whole(model.preferences.searchOrder), id: \.self) { part in
                        switch part {
                        case .live: channels
                        case .movies: if !movies.isEmpty { Rail(title: "Movies") { ForEach(movies) { PosterLink(title: $0) } } }
                        case .series: if !series.isEmpty { Rail(title: "TV shows") { ForEach(series) { PosterLink(title: $0) } } }
                        }
                    }
                    if text.isEmpty {
                        Notice(icon: "magnifyingglass", title: "Find something to watch",
                               message: "A channel, a show or a team. With the keyboard open, hold the Siri button to say it instead.")
                            .padding(.leading, inset - Theme.edge)
                            .padding(.top, 190)
                            .entrance(4)
                    } else if query.count >= 2, answered != query || movies.isEmpty && series.isEmpty && guide.isEmpty && asksServer && farFor != query {
                        ShieldWait().frame(maxWidth: .infinity).padding(.leading, inset)
                    } else if query.count >= 2, guide.isEmpty, movies.isEmpty, series.isEmpty {
                        Text("Nothing found for “\(query)”")
                            .font(.system(size: 30))
                            .foregroundStyle(Theme.faint)
                            .padding(.leading, inset)
                    }
                }
                .padding(.vertical, 60)
            }
            .ignoresSafeArea()
            .besideMenu()
        }
        .task(id: [text, only?.id ?? ""]) { await search() }
        .task(id: text) { await searchServer() }
        .task {
            // Fetched while the first word is still being typed or said.
            if wants(.movie) { _ = try? await model.titles(.movies, nil) }
            if wants(.series) { _ = try? await model.titles(.series, nil) }
        }
    }

    @ViewBuilder private var channels: some View {
        if !guide.now.isEmpty {
            Rail(title: "On now") {
                ForEach(guide.now) { hit in
                    Button { model.play([hit.channel], at: 0) } label: { ChannelCard(item: hit.channel, programme: hit.programme) }
                        .buttonStyle(CardStyle())
                        .contextMenu { FavouriteButton(item: hit.channel) }
                }
            }
        }
        if !guide.channels.isEmpty {
            Rail(title: "Channels") {
                ForEach(guide.channels.indices, id: \.self) { ChannelButton(channels: guide.channels, index: $0) }
            }
        }
        if !guide.later.isEmpty {
            // Opens the guide at that time.
            Rail(title: "Coming up") {
                ForEach(guide.later) { hit in
                    Button { model.showInGuide(hit.channel, at: hit.programme.start) } label: { ChannelCard(item: hit.channel, programme: hit.programme) }
                        .buttonStyle(CardStyle())
                }
            }
        }
    }

    /// Movies and shows that are switched off leave only live TV to search, whatever was picked.
    private var scope: SearchScope { model.showsTitles ? model.preferences.searchScope : .live }
    private func wants(_ kind: Playable.Kind) -> Bool { scope != .live && model.shows(kind) }

    private var only: Account? { model.others.isEmpty ? nil : model.accounts.first { $0.id == playlist } }

    private var playlists: [(String, String?)] {
        var all: [(String, String?)] = [("All playlists", nil)]
        for one in model.accounts { all.append((model.title(of: one), one.id)) }
        return all
    }

    private var query: String { text.trimmingCharacters(in: .whitespaces) }

    private var asksServer: Bool { model.jellyfin != nil && scope != .live }

    /// What only the server found. The answer to fewer letters stays until the next one is there, as far as it still fits.
    private func beyond(_ known: [Title], series: Bool) -> [Title] {
        guard query.count >= 2, !far.isEmpty else { return [] }
        let ids = Set(known.map(\.id)), words = farFor == query ? [] : TitleWords.of(query)
        return far.filter { title in
            guard !ids.contains(title.id), (title.playable.kind == .series) == series else { return false }
            guard !words.isEmpty else { return true }
            let plain = TitleWords.plain(title.name)
            return words.allSatisfy { plain.contains($0) }
        }
    }

    private func searchServer() async {
        let query = self.query
        guard query.count >= 2, asksServer else { far = []; farFor = ""; return }
        // Not for every letter.
        try? await Task.sleep(for: .milliseconds(350))
        guard !Task.isCancelled else { return }
        let found = await model.searchTitles(query)
        guard !Task.isCancelled else { return }
        far = found
        farFor = query
    }

    private var prompt: String {
        if scope == .titles {
            return !model.shows(.series) ? "Search movies" : !model.shows(.movie) ? "Search TV shows" : "Search movies and TV shows"
        }
        switch (wants(.movie), wants(.series)) {
        case (true, true): return "Search channels, movies and TV shows"
        case (true, false): return "Search channels, shows and movies"
        case (false, true): return "Search channels and TV shows"
        case (false, false): return "Search channels and what's on"
        }
    }

    private func search() async {
        let query = self.query
        guard query.count >= 2 else {
            guide = GuideSearch.Result(); movies = []; series = []; answered = ""
            return
        }
        try? await Task.sleep(for: .milliseconds(150))
        guard !Task.isCancelled else { return }
        // The full lists are fetched once, then every later search is instant.
        let found = scope == .titles ? GuideSearch.Result() : await model.searchGuide(query, only: only)
        guard !Task.isCancelled else { return }
        guide = found
        let m = wants(.movie) ? await Self.match((try? await model.titles(.movies, nil)) ?? [], query, \.name) : []
        guard !Task.isCancelled else { return }
        movies = m
        let s = wants(.series) ? await Self.match((try? await model.titles(.series, nil)) ?? [], query, \.name) : []
        guard !Task.isCancelled else { return }
        series = s
        answered = query
    }

    private nonisolated static func match<T: Sendable>(_ all: [T], _ query: String, _ name: KeyPath<T, String>) async -> [T] {
        let words = TitleWords.of(query)
        guard !words.isEmpty else { return [] }
        var found: [T] = []
        for item in all where found.count < 40 {
            // The next letter was typed, so nobody waits for this any more.
            if Task.isCancelled { return [] }
            let plain = TitleWords.plain(item[keyPath: name])
            if words.allSatisfy({ plain.contains($0) }) { found.append(item) }
        }
        return found
    }
}
