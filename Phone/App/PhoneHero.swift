import SwiftUI

/// The big picture: films and shows, and games when they are switched on, moving on by itself. Home and Movies & TV both show it.
struct PhoneHero: View {
    let titles: [Title]
    var games: [Game] = []
    /// The tag of the one that is up, for the page to draw its art behind the rows.
    @Binding var page: String
    @Environment(PhoneModel.self) private var model
    @Environment(\.horizontalSizeClass) private var across
    @Environment(\.verticalSizeClass) private var down

    /// Lower on a phone held sideways, where it would fill the screen.
    static func height(across: UserInterfaceSizeClass?, down: UserInterfaceSizeClass?) -> CGFloat {
        down == .compact ? 250 : across == .regular ? 560 : 430
    }

    var body: some View {
        let tags = games.map { "game-\($0.id)" } + titles.map(\.id)
        TabView(selection: $page) {
            ForEach(games) { game in
                NavigationLink(value: game) {
                    ZStack {
                        Color.white.opacity(0.08)
                        PhoneGameCard(game: game).frame(maxWidth: 320)
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
                    .padding(.horizontal)
                }
                .buttonStyle(PhonePress())
                .tag("game-\(game.id)")
            }
            ForEach(titles) { title in
                NavigationLink(value: title) {
                    ZStack(alignment: .bottomLeading) {
                        // Over a plain colour, so that a wide picture doesn't widen the card.
                        Color.white.opacity(0.08)
                            .overlay { PhoneArt(address: model.glance(title)?.backdrop ?? title.art, symbol: "film", fill: true, pixels: 1200) }
                            .clipped()
                        LinearGradient(colors: [.clear, .black.opacity(0.9)], startPoint: .center, endPoint: .bottom)
                        VStack(alignment: .leading, spacing: 8) {
                            Text(title.name).font(.title2.bold()).lineLimit(2)
                            Label("Details", systemImage: "play.fill").font(.headline)
                                .padding(.horizontal, 22).padding(.vertical, 10).marked()
                        }
                        .padding(18).padding(.bottom, 22)
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
                    .padding(.horizontal)
                }
                .buttonStyle(PhonePress())
                .tag(title.id)
            }
        }
        .tabViewStyle(.page)
        .frame(height: Self.height(across: across, down: down))
        .task(id: page) {
            guard model.preferences.heroSeconds > 0 else { return }
            try? await Task.sleep(for: .seconds(model.preferences.heroSeconds))
            guard !Task.isCancelled, tags.count > 1 else { return }
            let next = ((tags.firstIndex(of: page) ?? 0) + 1) % tags.count
            withAnimation(.smooth(duration: 0.7)) { page = tags[next] }
        }
    }
}
