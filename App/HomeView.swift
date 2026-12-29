import SwiftUI

/// Games first, then channels. Films and series follow only if they are switched on in Settings.
struct HomeView: View {
    @Environment(AppModel.self) private var model
    @Environment(SportsModel.self) private var sports
    @Environment(\.pageInset) private var inset
    @State private var shelves: [Shelf] = []
    @State private var liveNow: [Playable] = []
    /// Whose lists these are.
    @State private var loaded: String?

    struct Shelf: Identifiable {
        let id: String
        let name: String
        let titles: [Title]
    }

    var body: some View {
        let library = model.library
        let games = sports.ahead
        let channels = model.favouriteChannels
        let recent = model.recentChannels.filter { !model.isFavourite($0) }
        let resume = library.resume.filter { model.shows($0.item.kind) && !$0.item.isRecording }
        let titles = library.favourites.filter { model.shows($0.kind) }.compactMap(Title.init)
        ZStack {
            Theme.canvas.ignoresSafeArea()
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 56) {
                    if sports.samples, model.preferences.homeGames { SportsNews() }
                    if model.preferences.homeGames, let lead = games.first {
                        FeaturedGame(game: lead).padding(.leading, inset).padding(.trailing, Theme.edge).entrance(0)
                    }
                    if model.preferences.homeFavorites, !channels.isEmpty { channelRail("Favorite channels", channels) { model.page = .favorites }.entrance(2) }
                    if model.preferences.homeRecent, !recent.isEmpty { channelRail("Recent channels", recent, viewAll: nil).entrance(4) }
                    if model.preferences.homeRecordings, !model.recordings.watchable.isEmpty {
                        Rail(title: "Recordings") {
                            ForEach(model.recordings.watchable.prefix(20)) { one in
                                Button { model.play(one.playable) } label: { ChannelCard(item: one.channel, programme: one.programme) }
                                    .buttonStyle(CardStyle())
                                    .contextMenu {
                                        Button("Start from the beginning") { model.play(one.playable, fromStart: true) }
                                        Button("Delete", role: .destructive) { model.recordings.delete(one.id) }
                                    }
                            }
                        }
                        .entrance(5)
                    }
                    // Something live to start with, until there is a history to show.
                    if (channels.isEmpty || !model.preferences.homeFavorites) && (recent.isEmpty || !model.preferences.homeRecent) && !liveNow.isEmpty {
                        channelRail("Live TV", liveNow) { model.page = .live }.entrance(2)
                    }
                    if model.preferences.homeGames, games.count > 1 {
                        Rail(title: "More games", viewAll: { model.page = .sports }) {
                            ForEach(games.dropFirst().prefix(24)) { GameLink(game: $0) }
                        }
                        .entrance(6)
                    }
                    if !resume.isEmpty { resumeRail(resume).entrance(7) }
                    if !titles.isEmpty { posterRail("Saved to watch", titles).entrance(8) }
                    ForEach(shelves) { posterRail($0.name, $0.titles) }
                }
                .padding(.top, 54)
                .padding(.bottom, 100)
            }
            .ignoresSafeArea()
            .besideMenu()
        }
        .task(id: "\(model.generation)|\(model.shows(.movie))|\(model.shows(.series))") { await load() }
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
                Button { model.play(point.item) } label: {
                    WideCard(item: point.item, progress: point.fraction,
                             note: "\(max(1, (point.duration - point.seconds) / 60))m left")
                }
                .buttonStyle(CardStyle())
                .contextMenu {
                    Button("Start from the beginning") { model.play(point.item, fromStart: true) }
                    Button("Remove from this row", role: .destructive) { model.forget(point.item) }
                }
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
        let whose = "\(model.lineup)|\(model.profile.id)", first = loaded != whose
        if first { shelves = []; liveNow = [] }
        loaded = whose
        var found: [Shelf] = []
        if let first = try? await model.groups(.live).first(where: { $0.id != AppModel.favoritesGroup.id }) {
            let list = Array(((try? await model.channels(first.id)) ?? []).prefix(20))
            if Task.isCancelled { return }
            if list != liveNow { liveNow = list }
        }
        // Providers list the same film in several categories. Each title appears once on this page.
        var seen = Set(model.library.favourites.map(\.id) + model.library.resume.map(\.id))
        var names = Set<String>()
        for section in [Catalogue.movies, .series] where model.shows(section == .movies ? .movie : .series) {
            guard let categories = try? await model.groups(section) else { continue }
            for category in categories.prefix(3) {
                guard let all = try? await model.titles(section, category.id) else { continue }
                if Task.isCancelled { return }
                var fresh: [Title] = []
                for title in all where fresh.count < 32 && seen.insert(title.playable.id).inserted { fresh.append(title) }
                guard !fresh.isEmpty else { continue }
                // Movies and series can both have a "Drama".
                let name = names.insert(category.name.lowercased()).inserted ? category.name : "\(category.name) series"
                found.append(Shelf(id: "\(section.rawValue)-\(category.id)", name: name, titles: fresh))
                if first { shelves = found }
            }
        }
        if !Task.isCancelled { shelves = found }
    }
}
