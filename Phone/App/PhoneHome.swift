import SwiftUI

/// Home in the Apple TV's order. Its top is films and shows, never live TV.
struct PhoneHome: View {
    let signOut: () -> Void
    @Environment(PhoneModel.self) private var model
    @State private var page = ""
    @Environment(\.horizontalSizeClass) private var width
    @Environment(\.verticalSizeClass) private var height
    @State private var settings = false
    /// A list's title that was found.
    @State private var listed: Title?
    @Namespace private var zoom

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 26) {
                    if !model.featured.isEmpty || !leads.isEmpty {
                        PhoneHero(titles: model.featured, games: leads, page: $page)
                    } else if !model.titlesReady {
                        // Its place is kept, so that the rows don't jump down when it arrives.
                        RoundedRectangle(cornerRadius: 28, style: .continuous).fill(.white.opacity(0.08))
                            .frame(height: heroHeight).padding(.horizontal)
                    }
                    let hidden = model.hiddenRows
                    ForEach(model.preferences.homeOrder.filter { !hidden.contains($0.rawValue) }, id: \.self) { row($0) }
                }
                .padding(.bottom)
                .animation(.snappy, value: model.loaded)
            }
            .background { if model.preferences.rowArt { artwork } }
            .phoneWash()
            .task(id: model.preferences.heroGames) { if model.preferences.heroGames { await model.sports.loadAhead() } }
            .overlay {
                if let problem = model.problem {
                    ContentUnavailableView { Label(problem, systemImage: "wifi.slash") } actions: {
                        Button("Try Again") { Task { await model.load() } }.buttonStyle(.glass)
                    }
                } else if !model.loaded, model.resumePoints.isEmpty, model.favourites.isEmpty, model.library.recentChannels.isEmpty {
                    // Only while there is nothing to look at: what the phone remembers is there at once.
                    ShieldWait(height: 110)
                }
            }
            .navigationTitle("Thor")
            .task(id: model.hasTitles ? model.lists.stamp(model) : "") { if model.hasTitles { await model.lists.keepFresh(model) } }
            .navigationDestination(for: Title.self) { title in
                PhoneDetail(title: title).navigationTransition(.zoom(sourceID: title.id, in: zoom))
            }
            .navigationDestination(for: Game.self) { PhoneGame(game: $0) }
            .navigationDestination(item: $listed) { PhoneDetail(title: $0) }
            .toolbar {
                // Profile on one side, settings on the other, each its own plain glass. The accent stays out of both.
                ToolbarItem(placement: .topBarLeading) {
                    Button { withAnimation(.snappy) { model.choosingProfile = true } } label: { Face(profile: model.face(model.profile), size: 30) }
                        .tint(.white)
                        .accessibilityLabel(model.profile.name)
                }
                // Not for a kids profile once there is a PIN.
                if model.household.pin == nil || !model.profile.kids {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Settings", systemImage: "gearshape") { settings = true }.tint(.white)
                    }
                }
            }
            .sheet(isPresented: $settings) { PhoneSettings(signOut: signOut).environment(model) }
        }
    }

    @ViewBuilder private func row(_ part: HomePart) -> some View {
        let starred = model.library.favourites.filter(\.isLive)
        let recent = model.library.recentChannels.filter { !model.library.isFavourite($0) }
        switch part {
        case .resume:
            if !model.resumePoints.isEmpty {
                PhoneRow(name: "Continue watching") {
                    ForEach(model.resumePoints) { point in
                        card(point.item, part: point.fraction)
                            .contextMenu {
                                Button("Play from Beginning", systemImage: "arrow.counterclockwise") { model.play(point.item, fromStart: true) }
                            }
                    }
                }
            }
        case .favorites:
            if !starred.isEmpty { channels("Favorite channels", starred) }
        case .recent:
            if !recent.isEmpty { channels("Recent channels", recent) }
        case .live:
            // Only until there is something of your own to show in its place.
            if starred.isEmpty, recent.isEmpty, !model.channels.isEmpty { channels("Live TV", Array(model.allShown.prefix(20))) }
        case .games: PhoneGamesRow()
        case .lists:
            ForEach(model.lists.rows) { PhoneListRail(row: $0) { listed = $0 } }
        case .saved:
            let saved = model.favourites.compactMap(Title.init)
            if !saved.isEmpty { titles("My list", saved) }
        case .titles:
            let movies = model.titles(.movies), shows = model.titles(.series)
            if !movies.isEmpty { titles("Movies", Array(movies.prefix(20))) }
            if !shows.isEmpty { titles("TV shows", Array(shows.prefix(20))) }
        case .recordings: EmptyView()
        }
    }

    private var heroHeight: CGFloat { PhoneHero.height(across: width, down: height) }

    /// The first game even when it is still to come, and up to two more that are on right now, as on the Apple TV.
    private var leads: [Game] {
        guard model.preferences.heroGames else { return [] }
        let games = model.sports.ahead
        return Array(games.prefix(1) + games.dropFirst().filter { $0.state == .live }.prefix(2))
    }

    /// The big picture again, faint behind the rows.
    @ViewBuilder private var artwork: some View {
        if let title = model.featured.first(where: { $0.id == page }) ?? model.featured.first {
            Color.clear
                .overlay { PhoneArt(address: model.glance(title)?.backdrop ?? title.art, symbol: "film", fill: true, pixels: 800) }
                .clipped()
                .opacity(0.22)
                .mask { LinearGradient(colors: [.black, .clear], startPoint: .center, endPoint: .bottom) }
                .ignoresSafeArea()
                .allowsHitTesting(false)
        }
    }

    private func card(_ item: Playable, part: Double? = nil, in list: [Playable] = []) -> some View {
        Button { model.play(item, in: list) } label: { PhoneCard(item: item, part: part) }.buttonStyle(PhonePress())
    }

    private func channels(_ name: String, _ items: [Playable]) -> some View {
        PhoneRow(name: name) {
            ForEach(items) { card($0, in: items) }
        }
    }

    private func titles(_ name: String, _ list: [Title]) -> some View {
        PhoneRow(name: name) {
            ForEach(list) { title in
                NavigationLink(value: title) { PhonePoster(title: title).matchedTransitionSource(id: title.id, in: zoom) }
                    .buttonStyle(PhonePress())
            }
        }
    }
}
