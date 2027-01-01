import SwiftUI

/// One big picture that goes through a few picks by itself: on Home live games and titles, on Discover only titles.
/// The page draws the picture behind itself, see HeroBackdrop, and learns here which one it is.
struct Spotlight: View {
    enum Pick: Identifiable, Equatable {
        case game(Game), title(Title)
        var id: String {
            switch self {
            case .game(let one): return "game-" + one.id
            case .title(let one): return one.id
            }
        }
    }

    /// What the page needs for its picture.
    struct Stage: Equatable { var wide: String?; var poster: String? }

    /// Where picks come from.
    struct Row { let name: String; let titles: [Title] }

    let picks: [Pick]
    @Binding var scene: Stage
    /// The first button, for a page that wants to start there.
    var focus: FocusState<Bool>.Binding
    @Environment(AppModel.self) private var model
    @Environment(\.moves) private var moves
    @Environment(\.pageInset) private var inset
    @State private var shown: String?
    /// The one before, and when it left: a click meant for it may come a moment late.
    @State private var before: (id: String, at: Date)?
    /// Starts the wait over when the viewer goes on by hand.
    @State private var turns = 0
    @State private var known = Known()
    @State private var found: (game: String, matches: [ChannelMatch])?

    private struct Known { var id: String?; var detail: TitleDetail?; var extra: TitleExtra? }

    /// The two buttons, and beside them the unseen edges: going past a button lands there, which turns to another pick.
    private enum Spot: Hashable { case before, first, last, after }
    @FocusState private var spot: Spot?

    private var pick: Pick? { picks.first { $0.id == shown } ?? picks.first }
    private var title: Title? { if case .title(let one)? = pick { return one } else { return nil } }
    private var game: Game? { if case .game(let one)? = pick { return one } else { return nil } }
    /// Never those of the game before.
    private var matches: [ChannelMatch] { found.flatMap { $0.game == game?.id ? $0.matches : nil } ?? [] }
    private var facts: Known? { known.id != nil && known.id == pick?.id ? known : nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 34) {
            ZStack(alignment: .topLeading) {
                if let game {
                    Matchup(game: game).padding(.trailing, Theme.edge).frame(maxHeight: .infinity)
                } else if let title {
                    HeroFacts(title: title, point: nil, glance: model.glance(title), detail: facts?.detail, extra: facts?.extra)
                }
            }
            .id(pick?.id)
            .transition(.opacity)
            // The same height for all, so that nothing below moves when the next one comes.
            .frame(maxWidth: .infinity, minHeight: 344, maxHeight: 344, alignment: .topLeading)
            HStack(spacing: 20) {
                // The same buttons for every pick. Swapping them would throw the highlight away.
                Button(action: start) { Label(action.name, systemImage: action.icon) }
                    .buttonStyle(PillStyle(primary: true))
                    .focused(focus)
                    .focused($spot, equals: .first)
                    .background(alignment: .leading) { edge(.before, beside: .first).offset(x: -50) }
                Button { if let pick = meant { show(pick) } } label: { Label("Details", systemImage: "info.circle") }
                    .buttonStyle(PillStyle())
                    .focused($spot, equals: .last)
                    .background(alignment: .trailing) { edge(.after, beside: .last).offset(x: 50) }
                if picks.count > 1 {
                    HStack(spacing: 10) {
                        ForEach(picks) { one in
                            Capsule().fill(Color.white.opacity(one.id == pick?.id ? 0.9 : 0.3)).frame(width: one.id == pick?.id ? 34 : 12, height: 8)
                        }
                    }
                    .padding(.leading, 20)
                    .accessibilityHidden(true)
                }
            }
        }
        .padding(.leading, inset)
        .focusSection()
        .swipeRow()
        .onChange(of: spot) { _, now in
            guard now == .before || now == .after else { return }
            turns += 1
            turn(by: now == .after ? 1 : -1)
            spot = now == .after ? .last : .first
        }
        .task(id: "\(picks.map(\.id))|\(turns)|\(moves)|\(model.preferences.heroSeconds)") { await cycle() }
        .task(id: pick?.id) { await learn() }
        .task(id: "\(game?.id ?? "")|\(model.guideVersion)|\(model.pickRound)") {
            guard let game else { return }
            let channels = await model.channels(for: game)
            if !Task.isCancelled { found = (game: game.id, matches: channels) }
        }
    }

    // MARK: Going on

    private func cycle() async {
        // Without animations it stays where it is, and only left and right go on.
        let wait = model.preferences.heroSeconds
        guard moves, wait > 0, picks.count > 1 else { return }
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(wait))
            guard !Task.isCancelled else { return }
            if !model.menuOpen, model.drawer == nil, model.playing == nil { turn(by: 1) }
        }
    }

    /// Only there while the button next to it has the highlight, so that coming from the menu or from a row never lands on it.
    private func edge(_ place: Spot, beside button: Spot) -> some View {
        Button {} label: { Color.white.opacity(0.02).frame(width: 30, height: 50) }
            .buttonStyle(EdgeStyle())
            .focused($spot, equals: place)
            // On the first pick there is nothing before it: left goes on to the menu instead of round to the last.
            .disabled(picks.count < 2 || (spot != button && spot != place) || (place == .before && pick?.id == picks.first?.id))
            .accessibilityHidden(true)
    }

    private struct EdgeStyle: ButtonStyle {
        func makeBody(configuration: Configuration) -> some View { configuration.label }
    }

    private func turn(by step: Int) {
        guard let now = pick, let i = picks.firstIndex(where: { $0.id == now.id }) else { return }
        before = (id: now.id, at: Date())
        let following = picks[(i + step + picks.count) % picks.count].id
        withAnimation(moves ? Animation.easeInOut(duration: 0.45) : nil) { shown = following }
    }

    // MARK: The buttons

    /// What a click is about: the one before, if it has only just left.
    private var meant: Pick? {
        if let before, Date().timeIntervalSince(before.at) < 0.4, let old = picks.first(where: { $0.id == before.id }) { return old }
        return pick
    }

    private var action: (name: String, icon: String) {
        if game != nil {
            guard let best = matches.first else { return ("Game page", "sportscourt") }
            let name = GameFinder.short(best.channel.title)
            return (best.certainty == .showing ? "Watch on \(name)" : "Try \(name)", "play.fill")
        }
        if case .series? = title { return ("Episodes", "list.bullet") }
        return ("Play", "play.fill")
    }

    private func start() {
        guard let pick = meant else { return }
        switch pick {
        case .game(let one):
            if one.id == game?.id, let best = matches.first { model.watch(matches, from: best) } else { show(pick) }
        case .title(.movie(let movie)): model.play(movie)
        case .title(.series): show(pick)
        }
    }

    private func show(_ pick: Pick) {
        switch pick {
        case .game(let one): model.going = .game(one)
        case .title(let one): model.going = .title(one)
        }
    }

    // MARK: The picture and the facts

    private func learn() async {
        guard let title else { scene = Stage(); return }
        let glance = model.glance(title)
        scene = Stage(wide: glance?.backdrop, poster: title.art)
        guard glance == nil else { return }
        let id = title.id
        let detail = try? await model.detail(title)
        guard !Task.isCancelled else { return }
        known = Known(id: id, detail: detail)
        if let wide = detail?.backdrop { scene.wide = wide }
        guard let extra = await model.extra(title, detail), !Task.isCancelled else { return }
        known = Known(id: id, detail: detail, extra: extra)
        if scene.wide == nil, let wide = extra.backdrop { scene.wide = wide }
    }

    /// The rows from lists, then the page's own. One from each in turn, so that the picks aren't all of one kind. Only those with a picture, and no anime.
    static func mix(_ own: [Row], most: Int, _ model: AppModel) -> [Pick] {
        let all: [Row] = model.lists.rows.map { Row(name: $0.name, titles: $0.titles) } + own
        let rows = all.filter { !Anime.names($0.name) }.map(\.titles)
        // The same titles often stand in a row such as "Trending" too.
        let anime = Set(all.filter { Anime.names($0.name) }.flatMap { $0.titles.map(\.id) })
        var out: [Pick] = [], seen = Set<String>()
        for place in 0..<(rows.map(\.count).max() ?? 0) {
            for row in rows where row.indices.contains(place) && out.count < most {
                let one = row[place]
                if one.art != nil, !anime.contains(one.id), !model.isAnime(one), seen.insert(one.name.lowercased()).inserted { out.append(.title(one)) }
            }
            if out.count >= most { break }
        }
        return out
    }
}

/// The way to Search above a big picture. Out of sight until the highlight goes up to it.
struct SearchDoor: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Button { model.page = .search } label: { Label("Search", systemImage: "magnifyingglass").frame(width: 600) }
            .buttonStyle(Style())
            .frame(maxWidth: .infinity)
            .focusSection()
            .swipeLocked()
    }

    private struct Style: ButtonStyle {
        func makeBody(configuration: Configuration) -> some View { Bar(configuration: configuration) }

        private struct Bar: View {
            let configuration: Configuration
            @Environment(\.isFocused) private var focused

            var body: some View {
                PillStyle().makeBody(configuration: configuration)
                    // Not quite 0: what can't be seen at all can't be highlighted either.
                    .opacity(focused ? 1 : 0.02)
                    .animation(.easeOut(duration: 0.18), value: focused)
            }
        }
    }
}
