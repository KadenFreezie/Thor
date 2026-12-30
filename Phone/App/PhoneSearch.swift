import SwiftUI

struct PhoneSearch: View {
    @Environment(PhoneModel.self) private var model
    @State private var text = ""

    var body: some View {
        NavigationStack {
            let channels = find(model.channels)
            let movies = find(model.movies)
            List {
                if !channels.isEmpty {
                    Section("Channels") { ForEach(channels) { PhoneChannelRow(channel: $0, list: channels) } }
                }
                if !movies.isEmpty {
                    Section("Movies") {
                        ForEach(movies) { film in
                            Button { model.play(film) } label: {
                                HStack(spacing: 12) {
                                    PhoneArt(address: film.art, symbol: "film").frame(width: 40, height: 58)
                                    Text(film.title).lineLimit(2)
                                }
                            }
                            .foregroundStyle(.white)
                        }
                    }
                }
            }
            .listStyle(.plain)
            .overlay {
                if !text.isEmpty, channels.isEmpty, movies.isEmpty { ContentUnavailableView.search(text: text) }
            }
            .searchable(text: $text, prompt: "Channels and movies")
            .navigationTitle("Search")
        }
    }

    private func find(_ list: [Playable]) -> [Playable] {
        guard text.count > 1 else { return [] }
        return Array(list.lazy.filter { $0.title.localizedCaseInsensitiveContains(text) }.prefix(50))
    }
}
