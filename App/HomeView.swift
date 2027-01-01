import SwiftUI

/// One big picture that goes through live games and titles, then channels. Films and series follow only if they are switched on in Settings.
struct HomeView: View {
    @Environment(AppModel.self) private var model
    @Environment(SportsModel.self) private var sports
    @Environment(\.pageInset) private var inset
    @State private var shelves: [Shelf] = []
    @State private var liveNow: [Playable] = []
    /// Kept apart, so that a new picture doesn't draw the whole page again while it scrolls.
    @State private var behind = Behind()
    @State private var tops = RowTops()
    /// Search above the picture opens up once the highlight has a place, or a fresh page would start on it.
    @State private var settled = false
    @FocusState private var leading: Bool
    /// Whose lists these are.
    @State private var loaded: String?

    @Observable final class Behind {
        var scene = Spotlight.Stage()
        /// The rows have come up over the big picture.
        var lower = false
        /// The picture of the highlighted card, once the page has gone down to the rows.
        var lit: Spotlight.Stage?
    }

    private struct Backdrop: View {
        let behind: Behind
        let picks: Bool
        @Environment(AppModel.self) private var model

        var body: some View {
            let lower = behind.lower, under = lower && model.preferences.rowArt ? behind.lit : nil
            if picks || under != nil {
                let stage = under ?? behind.scene
                HeroBackdrop(wide: stage.wide, poster: stage.poster).opacity(!lower ? 1 : under != nil ? 0.8 : model.preferences.rowArt ? 0.25 : 0).animation(.easeOut(duration: 0.2), value: lower)
            }
        }
    }

    struct Shelf: Identifiable {
        let id: String
        let name: String
        let titles: [Title]
    }

    var body: some View {
        let games = sports.ahead
        // The first game even when it is still to come, and up to two more that are on right now.
        let leads: [Game] = model.preferences.heroGames ? Array(games.prefix(1) + games.dropFirst().filter { $0.state == .live }.prefix(2)) : []
        let own: [Spotlight.Row] = shelves.map { Spotlight.Row(name: $0.name, titles: $0.titles) }
        let picks: [Spotlight.Pick] = leads.map { Spotlight.Pick.game($0) } + Spotlight.mix(own, most: 8 - leads.count, model)
        let more = games.filter { !leads.contains($0) }
        // Once for the whole page: folding the copies of hundreds of favorites is work, and the rows ask for them several times.
        let starred = model.favouriteChannels
        let recent = model.recentChannels.filter { !model.isFavourite($0) }
        ZStack {
            Theme.canvas.ignoresSafeArea()
            Backdrop(behind: behind, picks: !picks.isEmpty)
            ScrollView(showsIndicators: false) {
                // Every row is a child of this one stack, made as it comes up.
                LazyVStack(alignment: .leading, spacing: 0) {
                    if sports.samples, model.preferences.homeGames { SportsNews().padding(.bottom, 56) }
                    if !picks.isEmpty {
                        VStack(alignment: .leading, spacing: 46) {
                            SearchDoor().disabled(!settled)
                            Spotlight(picks: picks, scene: Bindable(behind).scene, focus: $leading)
                        }
                        .entrance(0)
                    }
                    ForEach(HomePart.whole(model.preferences.homeOrder), id: \.self) { row($0, more: more, hero: !leads.isEmpty, starred: starred, recent: recent) }
                }
                .padding(.top, 54)
                .padding(.bottom, 100)
                .coordinateSpace(.named(RowTops.space))
            }
            .scrollTargetBehavior(RowSnap(tops: tops))
            .onScrollGeometryChange(for: CGFloat.self) { $0.visibleRect.minY } action: { _, now in tops.offset = now }
            .onScrollGeometryChange(for: Bool.self) { $0.contentOffset.y > 300 } action: { _, now in behind.lower = now }
            .ignoresSafeArea()
            .besideMenu()
            // The last card keeps its picture while the highlight is on something without one.
            .environment(\.light, { stage, on in if on { behind.lit = stage } })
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

    /// One row, or nothing where there is nothing to show or Settings leaves it out.
    @ViewBuilder private func row(_ part: HomePart, more: [Game], hero: Bool, starred: [Playable], recent: [Playable]) -> some View {
        let wanted = model.preferences
        switch part {
        case .resume:
            let points = model.resumePoints.filter { model.shows($0.item.kind) && !$0.item.isRecording }
            if !points.isEmpty { resumeRail(points).entrance(1).pageRow("resume", tops, room: 56) }
        case .favorites:
            if wanted.homeFavorites, !starred.isEmpty {
                channelRail("Favorite channels", starred) { model.page = .favorites }.entrance(2).pageRow("favorites", tops, room: 56)
            }
        case .recent:
            if wanted.homeRecent, !recent.isEmpty { channelRail("Recent channels", recent, viewAll: nil).entrance(4).pageRow("recent", tops, room: 56) }
        case .recordings:
            if wanted.homeRecordings, !model.recordings.watchable.isEmpty {
                Rail(title: "Recordings", viewAll: { model.page = .recordings }, card: Self.channelCard) {
                    ForEach(model.recordings.watchable.prefix(20)) { RecordedCard(one: $0) }
                }
                .entrance(5)
                .pageRow("recordings", tops, room: 56)
            }
        case .live:
            // Something live to start with, until there is a history to show.
            if (starred.isEmpty || !wanted.homeFavorites) && (recent.isEmpty || !wanted.homeRecent) && !liveNow.isEmpty {
                channelRail("Live TV", liveNow) { model.page = .live }.entrance(2).pageRow("live", tops, room: 56)
            }
        case .games:
            if wanted.homeGames, !more.isEmpty {
                Rail(title: hero ? "More games" : "Games", viewAll: { model.page = .sports }, card: CGSize(width: 420, height: 262)) {
                    ForEach(more.prefix(24)) { GameLink(game: $0) }
                }
                .entrance(6)
                .pageRow("games", tops, room: 56)
            }
        case .saved:
            let titles = model.favourites.filter { model.shows($0.kind) }.compactMap(Title.init)
            if !titles.isEmpty { posterRail("Saved to watch", titles).entrance(8).pageRow("saved", tops, room: 56) }
        // A server made of catalogs can have dozens of rows.
        case .lists:
            ForEach(model.lists.rows) { ListRail(row: $0).pageRow("list-\($0.id)", tops, room: 56) }
        case .titles:
            ForEach(shelves) { posterRail($0.name, $0.titles).pageRow("shelf-\($0.id)", tops, room: 56) }
        }
    }

    private func resumeRail(_ points: [ResumePoint]) -> some View {
        Rail(title: "Continue watching") {
            ForEach(points) { point in
                ResumeCard(point: point)
            }
        }
    }

    private static let channelCard = CGSize(width: ChannelCard.width, height: 246)

    private func channelRail(_ name: String, _ channels: [Playable], viewAll: (() -> Void)?) -> some View {
        Rail(title: name, viewAll: viewAll, card: Self.channelCard) {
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
            let wanted = Array(categories.prefix(whole ? 40 : 3))
            // Three asked for at a time, as providers limit connections, and shown in their own order.
            var lists: [[Title]?] = []
            for (place, category) in wanted.enumerated() {
                if place == lists.count {
                    // Once for each three, not for each one: every change draws the whole page again.
                    if first, !found.isEmpty { shelves = found }
                    lists += await rows(section, wanted[place..<min(place + 3, wanted.count)].map(\.id))
                }
                if Task.isCancelled { return }
                guard let all = lists[place] else { continue }
                var fresh: [Title] = []
                for title in all where fresh.count < 32 && (whole || seen.insert(title.playable.id).inserted) { fresh.append(title) }
                guard !fresh.isEmpty else { continue }
                // Movies and shows can both have a "Drama".
                let name = names.insert(category.name.lowercased()).inserted ? category.name : "\(category.name) shows"
                found.append(Shelf(id: "\(section.rawValue)-\(category.id)", name: name, titles: fresh))
            }
        }
        if !Task.isCancelled { shelves = found }
    }

    /// The titles of several categories at once. Nil for one that didn't answer.
    private func rows(_ section: Catalogue, _ categories: [String]) async -> [[Title]?] {
        let app = model
        return await withTaskGroup(of: (Int, [Title]?).self) { group in
            for (place, category) in categories.enumerated() { group.addTask { (place, try? await app.titles(section, category)) } }
            var lists = [[Title]?](repeating: nil, count: categories.count)
            for await (place, list) in group { lists[place] = list }
            return lists
        }
    }
}
