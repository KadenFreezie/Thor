import SwiftUI

/// Movies & TV in the Apple TV's other layouts: everything in one grid with filters above it or beside it, or a tile for each genre.
struct PhoneFiltered: View {
    let look: TitleLook
    let kind: TitleKind
    @Environment(PhoneModel.self) private var model
    @Environment(\.horizontalSizeClass) private var size
    @State private var filter = TitleFilter()
    @State private var found: [Title] = []
    @State private var tiles: [(genre: Genre, titles: [Title])] = []

    private var store: TitleStore { model.titleStore }
    private var key: String { "\(store.stamp)|\(look.rawValue)|\(kind.rawValue)|\(filter.sort.rawValue)|\(filter.genre?.rawValue ?? "")|\(filter.years?.name ?? "")|\(filter.group ?? "")" }

    var body: some View {
        Group {
            if store.titles.isEmpty {
                ShieldWait(height: 80).frame(maxWidth: .infinity)
            } else if look == .tiles {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 12)], spacing: 12) {
                    ForEach(tiles, id: \.genre) { tile in
                        NavigationLink { PhoneShelf(name: tile.genre.name, titles: tile.titles) } label: { face(tile.genre.name, tile.titles.first?.art) }
                            .buttonStyle(PhonePress())
                    }
                }
                .padding(.horizontal)
            } else if look == .side, size == .regular {
                HStack(alignment: .top, spacing: 12) {
                    VStack(alignment: .leading, spacing: 10) { filters }.frame(width: 200)
                    grid
                }
                .padding(.horizontal)
            } else {
                VStack(alignment: .leading, spacing: 14) {
                    ScrollView(.horizontal) { HStack { filters } }.scrollIndicators(.hidden)
                    grid
                }
                .padding(.horizontal)
            }
        }
        .task(id: "\(model.titleSource)|\(model.titles(.movies).count + model.titles(.series).count)") { await store.load(model) }
        .task(id: key) { pick() }
    }

    private var grid: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 104), spacing: 12)], spacing: 16) {
            ForEach(found) { title in
                NavigationLink(value: title) { PhonePoster(title: title, width: nil) }.buttonStyle(PhonePress())
            }
        }
    }

    /// The categories of what is shown.
    private var fitting: [TitleStore.Group] {
        kind == .all ? store.groups : store.groups.filter { $0.series == (kind == .series) }
    }

    private var chosen: String { store.groups.first { $0.id == filter.group }?.name ?? "Category" }

    @ViewBuilder private var filters: some View {
        menu(filter.sort.name) {
            Picker("Sort", selection: $filter.sort) {
                ForEach([TitleSort.added, .rated, .newest, .oldest, .title], id: \.self) { Text($0.name).tag($0) }
            }
        }
        menu(filter.genre?.name ?? "Genre") {
            Picker("Genre", selection: $filter.genre) {
                Text("Every genre").tag(Genre?.none)
                ForEach(Genre.allCases, id: \.self) { Text($0.name).tag(Optional($0)) }
            }
        }
        menu(filter.years?.name ?? "Year") {
            Picker("Year", selection: $filter.years) {
                Text("Every year").tag(YearSpan?.none)
                ForEach(YearSpan.choices(now: Calendar.current.component(.year, from: Date())), id: \.self) { Text($0.name).tag(Optional($0)) }
            }
        }
        menu(chosen) {
            Picker("Category", selection: $filter.group) {
                Text("Every category").tag(String?.none)
                ForEach(fitting, id: \.id) { group in Text(group.name).tag(String?.some(group.id)) }
            }
        }
    }

    private func menu<Choices: View>(_ name: String, @ViewBuilder content: () -> Choices) -> some View {
        Menu { content() } label: { Text(name).lineLimit(1) }.buttonStyle(.glass)
    }

    private func face(_ name: String, _ art: String?) -> some View {
        Color.white.opacity(0.08)
            .frame(height: 96)
            .overlay { PhoneArt(address: art, symbol: "film", fill: true) }
            .overlay { LinearGradient(colors: [.clear, .black.opacity(0.85)], startPoint: .top, endPoint: .bottom) }
            .overlay(alignment: .bottomLeading) { Text(name).font(.headline).padding(10) }
            .phoneCard()
    }

    private func pick() {
        let titles = store.titles, facts = store.facts
        guard titles.count == facts.count else { return }
        let anime = store.anime.union(model.lists.anime).union(model.jelly.anime)
        var one = filter
        one.kind = kind
        // A category of movies says nothing about shows.
        if kind != .all, one.group?.hasPrefix(kind == .series ? "series|" : "movies|") == false { one.group = nil }
        func list(_ one: TitleFilter) -> [Title] { one.pick(facts).filter { one.keeps(facts[$0], anime) }.map { titles[$0] } }
        if look == .tiles {
            tiles = Genre.allCases.compactMap { (genre: Genre) -> (genre: Genre, titles: [Title])? in
                let all = list(TitleFilter(kind: kind, sort: .rated, genre: genre))
                return all.isEmpty ? nil : (genre: genre, titles: all)
            }
        } else {
            found = list(one)
        }
    }
}
