import SwiftUI

/// One big picture that goes through live games and titles, then channels. Films and series follow only if they are switched on in Settings.
struct HomeView: View {
    @Environment(AppModel.self) private var model
    @Environment(SportsModel.self) private var sports
    @Environment(\.pageInset) private var inset
    @State private var shelves: [Shelf] = []
    @State private var liveNow: [Playable] = []
    @State private var scene = Spotlight.Stage()
    /// The rows have come up over the big picture.
    @State private var lower = false
    /// Search above the picture opens up once the highlight has a place, or a fresh page would start on it.
    @State private var settled = false
    @FocusState private var leading: Bool
    /// Whose lists these are.
    @State private var loaded: String?

    struct Shelf: Identifiable {
        let id: String
        let name: String
        let titles: [Title]
    }

    var body: some View {
        let games = sports.ahead
        let channels = model.favouriteChannels
        let recent = model.recentChannels.filter { !model.isFavourite($0) }
        let resume = model.resumePoints.filter { model.shows($0.item.kind) && !$0.item.isRecording }
        let titles = model.favourites.filter { model.shows($0.kind) }.compactMap(Title.init)
        // The first game even when it is still to come, and up to two more that are on right now.
        let leads: [Game] = model.preferences.homeGames ? Array(games.prefix(1) + games.dropFirst().filter { $0.state == .live }.prefix(2)) : []
        let picks: [Spotlight.Pick] = leads.map { Spotlight.Pick.game($0) } + Spotlight.mix(model.lists.rows.map(\.titles) + shelves.map(\.titles), most: 8 - leads.count)
        let more = games.filter { !leads.contains($0) }
        ZStack {
            Theme.canvas.ignoresSafeArea()
            if !picks.isEmpty { HeroBackdrop(wide: scene.wide, poster: scene.poster).opacity(lower ? 0.25 : 1).animation(.easeOut(duration: 0.25), value: lower) }
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 56) {
                    if sports.samples, model.preferences.homeGames { SportsNews() }
                    if !picks.isEmpty {
                        VStack(alignment: .leading, spacing: 46) {
                            SearchDoor().disabled(!settled)
                            Spotlight(picks: picks, scene: $scene, focus: $leading)
                        }
                        .entrance(0)
                    }
                    // Right below the picture: going on is what most visits are for.
                    if !resume.isEmpty { resumeRail(resume).entrance(1) }
                    if model.preferences.homeFavorites, !channels.isEmpty { channelRail("Favorite channels", channels) { model.page = .favorites }.entrance(2) }
                    if model.preferences.homeRecent, !recent.isEmpty { channelRail("Recent channels", recent, viewAll: nil).entrance(4) }
                    if model.preferences.homeRecordings, !model.recordings.watchable.isEmpty {
                        Rail(title: "Recordings", viewAll: model.inMenu(.recordings) ? { model.page = .recordings } : nil) {
                            ForEach(model.recordings.watchable.prefix(20)) { RecordedCard(one: $0) }
                        }
                        .entrance(5)
                    }
                    // Something live to start with, until there is a history to show.
                    if (channels.isEmpty || !model.preferences.homeFavorites) && (recent.isEmpty || !model.preferences.homeRecent) && !liveNow.isEmpty {
                        channelRail("Live TV", liveNow) { model.page = .live }.entrance(2)
                    }
                    if model.preferences.homeGames, !more.isEmpty {
                        Rail(title: "More games", viewAll: { model.page = .sports }) {
                            ForEach(more.prefix(24)) { GameLink(game: $0) }
                        }
                        .entrance(6)
                    }
                    if !titles.isEmpty { posterRail("Saved to watch", titles).entrance(8) }
                    // A server made of catalogs can have dozens of rows, so they are only made as they come up.
                    LazyVStack(alignment: .leading, spacing: 56) {
                        ForEach(model.lists.rows) { ListRail(row: $0) }
                        ForEach(shelves) { posterRail($0.name, $0.titles) }
                    }
                }
                .padding(.top, 54)
                .padding(.bottom, 100)
            }
            .onScrollGeometryChange(for: Bool.self) { $0.contentOffset.y > 300 } action: { _, now in lower = now }
            .ignoresSafeArea()
            .besideMenu()
        }
        .defaultFocus($leading, true)
        .task {
            try? await Task.sleep(for: .seconds(1.5))
            settled = true
        }
        .task(id: "\(model.generation)|\(model.titleSource)|\(model.shows(.movie))|\(model.shows(.series))") { await load() }
        .task(id: model.lists.stamp(model)) { await model.lists.keepFresh(model) }
        .task(id: sports.choices.needed.map(\.path).joined()) {
            while !Task.isCancelled {
                await sports.loadAhead()
                try? await Task.sleep(for: .seconds(30))
            }
        }
    }

    private func resumeRail(_ points: [ResumePoint]) -> some View {
        Rail(title: "Continue watching") {
            ForEach(points) { point in
                ResumeCard(point: point)
            }
        }
    }

    private func channelRail(_ name: String, _ channels: [Playable], viewAll: (() -> Void)?) -> some View {
        Rail(title: name, viewAll: viewAll) {
            ForEach(channels.indices, id: \.self) { ChannelButton(channels: channels, index: $0) }
        }
    }

    private func posterRail(_ name: String, _ titles: [Title]) -> some View {
        Rail(title: name) { ForEach(titles) { PosterLink(title: $0) } }
    }

    private func load() async {
        // What is there stays until the new lists are, unless they are somebody else's: emptying the page moves the highlight.
        let whose = "\(model.lineup)|\(model.titleSource)|\(model.profile.id)", first = loaded != whose
        if first { shelves = []; liveNow = [] }
        loaded = whose
        var found: [Shelf] = []
        if let first = try? await model.groups(.live).first(where: { $0.id != AppModel.favoritesGroup.id }) {
            let list = Array(((try? await model.channels(first.id)) ?? []).prefix(20))
            if Task.isCancelled { return }
            if list != liveNow { liveNow = list }
        }
        // Providers list the same film in several categories, and each title appears once on this page. A server's catalogs stand for something,
        // such as what is popular, so all of them are here and stay whole.
        let whole = model.titlesByGroup
        var seen = Set(model.favourites.map(\.id) + model.resumePoints.map(\.id))
        var names = Set<String>()
        for section in [Catalogue.movies, .series] where model.shows(section == .movies ? .movie : .series) {
            guard let categories = try? await model.groups(section) else { continue }
            for category in categories.prefix(whole ? 40 : 3) {
                guard let all = try? await model.titles(section, category.id) else { continue }
                if Task.isCancelled { return }
                var fresh: [Title] = []
                for title in all where fresh.count < 32 && (whole || seen.insert(title.playable.id).inserted) { fresh.append(title) }
                guard !fresh.isEmpty else { continue }
                // Movies and shows can both have a "Drama".
                let name = names.insert(category.name.lowercased()).inserted ? category.name : "\(category.name) shows"
                found.append(Shelf(id: "\(section.rawValue)-\(category.id)", name: name, titles: fresh))
                if first { shelves = found }
            }
        }
        if !Task.isCancelled { shelves = found }
    }
}
