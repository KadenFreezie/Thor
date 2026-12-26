import SwiftUI

struct SearchView: View {
    @Environment(AppModel.self) private var model
    @State private var text = ""
    @State private var guide = GuideSearch.Result()
    @State private var movies: [Title] = []
    @State private var series: [Title] = []
    @State private var searching = false

    @Environment(\.pageInset) private var inset

    var body: some View {
        ZStack {
            AmbientBackground(art: movies.first?.art ?? series.first?.art)
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 50) {
                    TextField(prompt, text: $text)
                        .autocorrectionDisabled()
                        .fieldBase()
                        .padding(.leading, inset)
                        .padding(.trailing, Theme.edge)
                        .focusSection()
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
                    if !movies.isEmpty { Rail(title: "Movies") { ForEach(movies) { PosterLink(title: $0) } } }
                    if !series.isEmpty { Rail(title: "Series") { ForEach(series) { PosterLink(title: $0) } } }
                    if text.isEmpty {
                        Notice(icon: "magnifyingglass", title: "Find something to watch",
                               message: "A channel, a show or a team. With the keyboard open, hold the Siri button to say it instead.")
                            .padding(.leading, inset - Theme.edge)
                            .padding(.top, 190)
                    } else if searching {
                        ProgressView().frame(maxWidth: .infinity).padding(.leading, inset)
                    } else if text.count >= 2 && guide.isEmpty && movies.isEmpty && series.isEmpty {
                        Text("Nothing found for “\(text)”")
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
        .task(id: text) { await search() }
    }

    private var prompt: String {
        switch (model.preferences.movies, model.preferences.series) {
        case (true, true): return "Search channels, shows, movies and series"
        case (true, false): return "Search channels, shows and movies"
        case (false, true): return "Search channels, shows and series"
        case (false, false): return "Search channels and what's on"
        }
    }

    private func search() async {
        let query = text.trimmingCharacters(in: .whitespaces)
        guard query.count >= 2 else {
            guide = GuideSearch.Result(); movies = []; series = []; searching = false
            return
        }
        try? await Task.sleep(for: .milliseconds(400))
        guard !Task.isCancelled else { return }
        searching = true
        // The full lists are fetched once, then every later search is instant.
        let found = await model.searchGuide(query)
        guard !Task.isCancelled else { return }
        guide = found
        let m = model.preferences.movies ? await Self.match((try? await model.titles(.movies, nil)) ?? [], query, \.name) : []
        guard !Task.isCancelled else { return }
        movies = m
        let s = model.preferences.series ? await Self.match((try? await model.titles(.series, nil)) ?? [], query, \.name) : []
        guard !Task.isCancelled else { return }
        series = s
        searching = false
    }

    private nonisolated static func match<T: Sendable>(_ all: [T], _ query: String, _ name: KeyPath<T, String>) async -> [T] {
        let words = query.split(separator: " ").map(String.init)
        return Array(all.lazy.filter { item in
            words.allSatisfy { item[keyPath: name].range(of: $0, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
        }.prefix(40))
    }
}
