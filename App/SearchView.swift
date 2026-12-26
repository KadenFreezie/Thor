import SwiftUI

struct SearchView: View {
    @Environment(AppModel.self) private var model
    @State private var text = ""
    @State private var channels: [Playable] = []
    @State private var movies: [Title] = []
    @State private var series: [Title] = []
    @State private var searching = false

    @Environment(\.pageInset) private var inset

    var body: some View {
        ZStack {
            AmbientBackground(art: movies.first?.art ?? series.first?.art)
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 50) {
                    TextField("Search channels, movies and series", text: $text)
                        .autocorrectionDisabled()
                        .padding(.leading, inset)
                        .padding(.trailing, Theme.edge)
                        .focusSection()
                    if !channels.isEmpty {
                        Rail(title: "Channels") {
                            ForEach(channels.indices, id: \.self) { ChannelButton(channels: channels, index: $0) }
                        }
                    }
                    if !movies.isEmpty { Rail(title: "Movies") { ForEach(movies) { PosterLink(title: $0) } } }
                    if !series.isEmpty { Rail(title: "Series") { ForEach(series) { PosterLink(title: $0) } } }
                    if searching {
                        ProgressView().frame(maxWidth: .infinity).padding(.leading, inset)
                    } else if text.count >= 2 && channels.isEmpty && movies.isEmpty && series.isEmpty {
                        Text("Nothing found for “\(text)”")
                            .font(.system(size: 30))
                            .foregroundStyle(Theme.faint)
                            .padding(.leading, inset)
                    }
                }
                .padding(.vertical, 60)
            }
            .ignoresSafeArea()
        }
        .task(id: text) { await search() }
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
