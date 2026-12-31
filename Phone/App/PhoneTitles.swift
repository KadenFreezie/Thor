import SwiftUI

/// Movies and TV shows share one page, as on the Apple TV: a row for each category.
struct PhoneTitles: View {
    @Environment(PhoneModel.self) private var model
    /// Nil for both.
    @State private var section: Catalogue?
    @Namespace private var zoom

    var body: some View {
        NavigationStack {
            let rows = self.rows
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 24) {
                    HStack {
                        chip("All", nil)
                        chip("Movies", .movies)
                        chip("TV Shows", .series)
                    }
                    .padding(.horizontal)
                    if model.preferences.titleLook != .shelves {
                        PhoneFiltered(look: model.preferences.titleLook, kind: section == nil ? .all : section == .series ? .series : .movies)
                    }
                    ForEach(model.preferences.titleLook == .shelves ? rows : [], id: \.id) { shelf in
                        VStack(alignment: .leading, spacing: 10) {
                            NavigationLink { PhoneShelf(name: shelf.group.name, titles: shelf.titles) } label: {
                                HStack(spacing: 6) {
                                    PhoneHeading(name: shelf.group.name)
                                    Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(.secondary)
                                }
                            }
                            .buttonStyle(.plain)
                            .padding(.horizontal)
                            ScrollView(.horizontal) {
                                LazyHStack(alignment: .top, spacing: 12) {
                                    ForEach(shelf.titles.prefix(20)) { title in
                                        NavigationLink(value: title) { PhonePoster(title: title).matchedTransitionSource(id: title.id, in: zoom) }
                                            .buttonStyle(PhonePress())
                                            .arrives()
                                    }
                                }
                                .padding(.horizontal)
                            }
                            .scrollIndicators(.hidden)
                        }
                    }
                }
                .padding(.vertical)
                .animation(.snappy, value: section)
            }
            .overlay {
                if rows.isEmpty {
                    if let problem = model.jellyProblem ?? model.titlesProblem {
                        ContentUnavailableView { Label(problem, systemImage: "wifi.slash") } actions: { again }
                    } else if !model.titlesReady {
                        ShieldWait(height: 110)
                    } else {
                        ContentUnavailableView { Label("Nothing here", systemImage: "film") } actions: { again }
                    }
                }
            }
            .refreshable { await model.reloadTitles() }
            .navigationTitle("Movies & TV")
            .phoneWash()
            .toolbar {
                NavigationLink { PhoneCalendar() } label: { Label("Calendar", systemImage: "calendar") }
                NavigationLink { PhoneDiscover() } label: { Label("Discover", systemImage: "safari") }
            }
            .navigationDestination(for: Title.self) { title in
                PhoneDetail(title: title).navigationTransition(.zoom(sourceID: title.id, in: zoom))
            }
        }
    }

    @ViewBuilder private func chip(_ name: String, _ one: Catalogue?) -> some View {
        if section == one {
            Button(name) { section = one }.accented()
        } else {
            Button(name) { section = one }.buttonStyle(.glass)
        }
    }

    private var again: some View {
        Button("Try Again") { Task { await model.reloadTitles() } }.buttonStyle(.glass)
    }

    /// Movies and shows take turns, so that both are in sight.
    private var rows: [(id: String, group: Category, titles: [Title])] {
        let lists = (section.map { [$0] } ?? [.movies, .series]).map { ($0, model.shelves($0)) }
        return (0..<(lists.map(\.1.count).max() ?? 0)).flatMap { i in
            lists.compactMap { kind, list in
                i < list.count ? (id: "\(kind.rawValue)|\(list[i].group.id)", group: list[i].group, titles: list[i].titles) : nil
            }
        }
    }
}

/// All of one category.
struct PhoneShelf: View {
    let name: String
    let titles: [Title]

    var body: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 104), spacing: 12)], spacing: 16) {
                ForEach(titles) { title in
                    NavigationLink(value: title) { PhonePoster(title: title, width: nil) }.buttonStyle(PhonePress())
                }
            }
            .padding()
        }
        .navigationTitle(name)
        .navigationBarTitleDisplayMode(.inline)
    }
}
