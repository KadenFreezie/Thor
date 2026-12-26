import SwiftUI

struct SearchView: View {
    @Environment(AppModel.self) private var model
    @State private var text = ""
    @State private var channels: [Playable] = []
    @State private var movies: [Title] = []
    @State private var series: [Title] = []
    @State private var searching = false

    var body: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 56) {
                    if searching { ProgressView().frame(maxWidth: .infinity) }
                    if !channels.isEmpty {
                        Rail(title: "Channels") {
                            ForEach(Array(channels.enumerated()), id: \.element.id) { index, channel in
                                Button { model.play(channels, at: index) } label: { WideCard(item: channel) }
                                    .buttonStyle(CardStyle())
                                    .contextMenu { FavouriteButton(item: channel) }
                            }
                        }
                    }
                    if !movies.isEmpty { posters("Movies", movies) }
                    if !series.isEmpty { posters("Series", series) }
                    if !searching && channels.isEmpty && movies.isEmpty && series.isEmpty {
                        Text(text.count < 2 ? "Channels, movies and series, all at once" : "Nothing found for “\(text)”")
                            .font(.system(size: 30))
                            .foregroundStyle(Theme.faint)
                            .frame(maxWidth: .infinity, minHeight: 300)
                    }
                }
                .padding(.vertical, 40)
            }
            .background(Theme.canvas.ignoresSafeArea())
            .searchable(text: $text, prompt: "Search")
            .navigationDestination(for: Title.self) { DetailView(title: $0) }
        }
        .task(id: text) { await search() }
    }

    private func posters(_ name: String, _ titles: [Title]) -> some View {
        Rail(title: name) {
            ForEach(titles) { title in
                NavigationLink(value: title) { PosterCard(title: title.name, art: title.art, rating: title.rating) }
                    .buttonStyle(CardStyle())
            }
        }
    }

    private func search() async {
        let query = text.trimmingCharacters(in: .whitespaces)
        guard query.count >= 2 else {
            channels = []; movies = []; series = []; searching = false
            return
        }
        try? await Task.sleep(for: .milliseconds(400))
        guard !Task.isCancelled else { return }
        searching = true
        // The full lists are fetched once, then every later search is instant.
        let c = await Self.match((try? await model.channels(nil)) ?? [], query, \.title)
        guard !Task.isCancelled else { return }
        channels = c
        let m = await Self.match((try? await model.titles(.movies, nil)) ?? [], query, \.name)
        guard !Task.isCancelled else { return }
        movies = m
        let s = await Self.match((try? await model.titles(.series, nil)) ?? [], query, \.name)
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
