import SwiftUI

/// The rows of Movies & TV. tvOS scrolls them by itself, in a region of their own under the big picture. All of them are there from the
/// start, so that the highlight always finds the next one.
///
/// tvOS brings the highlighted card to the middle, and the alignment turns that into the nearest row's place. The two have to agree, or a step
/// along a row could send the page to the next one: in this region, 610 high, the cards of a row that is in its place are about in the middle.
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
    let spot: FocusState<TitlesView.Spot?>.Binding
    let open: (String, TitleFilter) -> Void
    let retry: () -> Void

    nonisolated static func == (a: TitleRows, b: TitleRows) -> Bool {
        a.round == b.round && a.foot == b.foot && a.points == b.points && a.saved == b.saved && a.listed == b.listed
    }

    /// Above the row in place: room for its name.
    private static let room: CGFloat = 36
    /// More than the room, so that nothing of the row above is left in it.
    private static let gap: CGFloat = 40
    /// Lets the last row come all the way up.
    private static let end: CGFloat = 120

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: Self.gap) {
                if !points.isEmpty { continuing }
                if !saved.isEmpty { rail("saved", "Saved to watch", saved) }
                if !found.tiles.isEmpty { genres }
                ForEach(listed) { list($0) }
                ForEach(found.shelves) { shelf in
                    rail(shelf.id, shelf.name, shelf.titles) { open(shelf.name, shelf.filter) }
                }
                if foot != .nothing { TitleFoot(what: foot, retry: retry) }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.viewAligned(limitBehavior: .never))
        .contentMargins(.top, Self.room, for: .scrollContent)
        .contentMargins(.bottom, Self.end, for: .scrollContent)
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
