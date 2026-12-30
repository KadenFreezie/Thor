import SwiftUI

struct PhoneSearch: View {
    @Environment(PhoneModel.self) private var model
    @State private var words = ""
    @State private var titles: [Title] = []

    var body: some View {
        NavigationStack {
            List {
                let channels = found
                if !channels.isEmpty {
                    Section("Channels") {
                        ForEach(channels) { PhoneChannelRow(channel: $0, list: channels) }
                    }
                }
                if !titles.isEmpty, words.count > 1 {
                    Section("Movies & TV") {
                        ForEach(titles) { title in
                            NavigationLink(value: title) {
                                HStack(spacing: 14) {
                                    PhoneArt(address: title.art, symbol: "film", fill: true)
                                        .frame(width: 44, height: 64)
                                        .clipShape(RoundedRectangle(cornerRadius: 8))
                                    Text(title.name).lineLimit(2)
                                }
                            }
                        }
                    }
                }
            }
            .listStyle(.plain)
            .overlay {
                if words.count < 2 { ContentUnavailableView("Search channels, movies and shows", systemImage: "magnifyingglass") }
            }
            .navigationTitle("Search")
            .navigationDestination(for: Title.self) { PhoneDetail(title: $0) }
        }
        .searchable(text: $words)
        .task(id: words) {
            // A moment's rest, so that a server isn't asked about every letter.
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }
            let answer = words.count > 1 ? await model.search(words) : []
            if !Task.isCancelled { titles = answer }
        }
    }

    private var found: [Playable] {
        guard words.count > 1 else { return [] }
        return Array(model.shown(model.channels).lazy.filter { $0.title.localizedStandardContains(words) }.prefix(50))
    }
}
