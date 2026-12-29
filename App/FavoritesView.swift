import SwiftUI

struct FavoritesView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.pageInset) private var inset

    var body: some View {
        let favourites = model.library.favourites.filter { model.shows($0.kind) }
        let channels = model.favouriteChannels
        ZStack {
            AmbientBackground(art: favourites.first { !$0.isLive }?.art)
            if favourites.isEmpty {
                Notice(icon: "heart", title: "No favorites yet",
                       message: "Hold the click on any channel to add it here.")
                    .padding(.leading, inset - Theme.edge)
            } else {
                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 50) {
                        PageHeader(title: "Favorites") { EmptyView() }.entrance(0)
                        if !channels.isEmpty {
                            section("Channels", GridItem(.fixed(ChannelCard.width), spacing: 45, alignment: .top), 5) {
                                ForEach(channels.indices, id: \.self) { ChannelButton(channels: channels, index: $0) }
                            }
                            .entrance(1)
                        }
                        posters("Movies", favourites.filter { $0.kind == .movie }).entrance(4)
                        posters("TV shows", favourites.filter { $0.kind == .series }).entrance(6)
                    }
                    .padding(.leading, inset)
                    .padding(.trailing, Theme.edge)
                    .padding(.vertical, 60)
                }
                .ignoresSafeArea()
                .besideMenu()
            }
        }
    }

    @ViewBuilder private func posters(_ name: String, _ items: [Playable]) -> some View {
        if !items.isEmpty {
            section(name, GridItem(.fixed(232), spacing: 45, alignment: .top), 6) {
                ForEach(items.compactMap(Title.init)) { PosterLink(title: $0) }
            }
        }
    }

    private func section<Content: View>(_ name: String, _ column: GridItem, _ count: Int,
                                        @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 24) {
            Text(name).font(.system(size: 32, weight: .bold)).foregroundStyle(.white.opacity(0.85))
            LazyVGrid(columns: Array(repeating: column, count: count), alignment: .leading, spacing: 50) { content() }
        }
        .focusSection()
    }
}
