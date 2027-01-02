import SwiftUI

/// The rows of Movies & TV, under the same big picture as Home. The page scrolls the way Home does, see rowPage: it has one place for each row
/// and goes there only when the highlight comes to another row, whichever card of the row has it. All the rows are there from the start, so that
/// the highlight always finds the next one.
///
/// Comparable, so that the page can be drawn again with every step of the highlight without its hundreds of cards.
struct TitleRows: View, Equatable {
    let points: [ResumePoint]
    let saved: [Title]
    let listed: [ListStore.Row]
    let found: TitleAnswer
    /// Another number for every new answer, which can't be compared itself.
    let round: Int
    let foot: TitleFoot.What
    /// What the big picture goes through, and the picture behind the page, as on Home.
    let picks: [Spotlight.Pick]
    let behind: HomeView.Behind
    let lead: FocusState<Bool>.Binding
    let spot: FocusState<TitlesView.Spot?>.Binding
    let open: (String, TitleFilter) -> Void
    let retry: () -> Void

    /// The search field's place above the page: 60 over it and 74 for it, see TitlesView.layout. The page starts below it, so a row that goes to the top
    /// of the page would stop that far lower than on Home, which starts at the top of the screen.
    static let above: CGFloat = 134
    /// How many shelves are drawn. All of them at once, 50 and more, stood the app still for seconds when the answer came: the rest follow in turns.
    @State private var shown = 8

    nonisolated static func == (a: TitleRows, b: TitleRows) -> Bool {
        a.round == b.round && a.foot == b.foot && a.points == b.points && a.saved == b.saved && a.listed == b.listed && a.picks.map(\.id) == b.picks.map(\.id)
    }

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 0) {
                if !picks.isEmpty {
                    Spotlight(picks: picks, scene: Bindable(behind).scene, focus: lead).pageRow(RowScroll.top, room: 0)
                }
                if !points.isEmpty { continuing.pageRow("resume", room: 56) }
                if !saved.isEmpty { rail("saved", "Saved to watch", saved).pageRow("saved", room: 56) }
                if !found.tiles.isEmpty { genres.pageRow("genres", room: 56) }
                ForEach(listed) { list($0).pageRow("list-\($0.id)", room: 56) }
                ForEach(found.shelves.prefix(shown)) { shelf in
                    rail(shelf.id, shelf.name, shelf.titles) { open(shelf.name, shelf.filter) }.pageRow("shelf-\(shelf.id)", room: 56)
                }
                if foot != .nothing { TitleFoot(what: foot, retry: retry) }
            }
            .padding(.top, 30)
            .padding(.bottom, 100)
            .rowStack()
        }
        .rowPage(lead: -Self.above)
        .task(id: found.shelves.count) {
            while shown < found.shelves.count {
                try? await Task.sleep(for: .milliseconds(250))
                guard !Task.isCancelled else { return }
                shown += 8
            }
        }
        // The rows go up past the search field's place and off the screen, as on Home.
        .scrollClipDisabled()
        .onScrollGeometryChange(for: Bool.self) { $0.contentOffset.y > 300 } action: { _, now in behind.lower = now }
    }

    /// First, as going on is what most visits are for.
    private var continuing: some View {
        Rail(title: "Continue watching") {
            ForEach(points) { ResumeCard(point: $0).focused(spot, equals: .resume($0.id)) }
        }
    }

    private var genres: some View {
        Rail(title: "Browse by genre") {
            ForEach(Array(found.tiles.enumerated()), id: \.element.id) { turn, tile in
                Button { open(tile.name, tile.filter) } label: { Text(tile.name) }
                    .buttonStyle(TitleTileStyle(arts: tile.arts, turn: turn, count: found.tiles.count))
                    .frame(width: 330)
                    .focused(spot, equals: .tile(tile.id))
            }
        }
    }

    private func list(_ row: ListStore.Row) -> some View {
        Rail(title: row.name) {
            ForEach(row.entries) { ListCard(entry: $0).focused(spot, equals: .title(shelf: row.id, id: $0.id)) }
        }
    }

    private func rail(_ id: String, _ name: String, _ titles: [Title], all: (() -> Void)? = nil) -> some View {
        Rail(title: name, viewAll: all) {
            ForEach(titles) { PosterLink(title: $0).focused(spot, equals: .title(shelf: id, id: $0.id)) }
        }
    }
}

/// In place of what isn't there: still loading, not reachable, or nothing that fits.
struct TitleFoot: View {
    enum What: Equatable { case nothing, loading, failed(String), words(String) }

    let what: What
    let retry: () -> Void

    var body: some View {
        switch what {
        case .nothing: EmptyView()
        case .loading: ShieldWait().frame(maxWidth: .infinity, minHeight: 400)
        case .failed(let why): Notice(icon: "wifi.exclamationmark", title: "Movies & TV didn't load", message: why, retry: retry)
        case .words(let text): Text(text).font(.system(size: 28)).foregroundStyle(Theme.faint).frame(maxWidth: .infinity, minHeight: 300)
        }
    }
}

/// A genre, a year or a category, filled by a poster from it.
private struct TitleTileStyle: ButtonStyle {
    let arts: [String]
    /// Its place among the tiles and how many there are: they change their posters in turn.
    let turn: Int
    let count: Int

    func makeBody(configuration: Configuration) -> some View { Tile(configuration: configuration, arts: arts, turn: turn, count: count) }

    private struct Tile: View {
        let configuration: Configuration
        let arts: [String]
        let turn: Int
        let count: Int
        @Environment(\.isFocused) private var focused
        @Environment(\.moves) private var moves
        @State private var shown = 0

        var body: some View {
            let shape = RoundedRectangle(cornerRadius: 34, style: .continuous), filled = Theme.filled(focused)
            let art = arts.isEmpty ? nil : arts[shown % arts.count]
            configuration.label
                .font(.system(size: 30, weight: .bold))
                .lineLimit(3)
                .foregroundStyle(Color.white)
                .shadow(color: .black.opacity(0.7), radius: 6, y: 2)
                .padding(26)
                .frame(maxWidth: .infinity, alignment: .bottomLeading)
                .frame(height: 196, alignment: .bottomLeading)
                .background {
                    ZStack {
                        if let art {
                            Art(url: art, maxPixel: 600) { Color(white: 0.16) }.id(art).transition(.opacity)
                            LinearGradient(stops: [.init(color: .clear, location: 0.3), .init(color: .black.opacity(0.85), location: 1)], startPoint: .top, endPoint: .bottom)
                        }
                    }
                    .animation(moves ? .easeInOut(duration: 0.9) : nil, value: shown)
                }
                .background(Color(white: focused ? 0.14 : 0.086))
                .clipShape(shape)
                .overlay(shape.strokeBorder(Theme.hairline, lineWidth: 1).opacity(filled ? 0 : 1))
                // The poster covers the tile, so an accent that fills goes around it here.
                .overlay(shape.strokeBorder(Theme.accent, lineWidth: 6).opacity(filled ? 1 : 0))
                .rainbow(focused, shape)
                .scaleEffect(configuration.isPressed ? 0.98 : focused ? 1.045 : 1)
                .shadow(color: .black.opacity(focused ? 0.5 : 0), radius: 24, y: 14)
                .animation(Theme.lift, value: focused)
                .tellsRow(focused)
                .task(id: arts) { await turnOver() }
        }

        /// One tile at a time, so that a row never changes all at once.
        private func turnOver() async {
            guard arts.count > 1 else { return }
            let apart = 3.0, round = max(15, Double(count) * apart)
            try? await Task.sleep(for: .seconds(8 + Double(turn) * apart))
            var next = shown
            while !Task.isCancelled {
                next = (next + 1) % arts.count
                // Fetched before it takes over, or the tile would be blank for a moment.
                let ready = await ArtLoader.shared.load(arts[next], 600) != nil
                if ready, !Task.isCancelled { shown = next }
                try? await Task.sleep(for: .seconds(round))
            }
        }
    }
}
