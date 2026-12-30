import SwiftUI

/// Movies and TV shows share one page, as on the Apple TV: a row for each category.
struct PhoneTitles: View {
    @Environment(PhoneModel.self) private var model
    @State private var section = Catalogue.movies
    @Namespace private var zoom

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 24) {
                    Picker("Show", selection: $section) {
                        Text("Movies").tag(Catalogue.movies)
                        Text("TV Shows").tag(Catalogue.series)
                    }
                    .pickerStyle(.segmented)
                    .padding(.horizontal)
                    ForEach(model.shelves(section), id: \.group.id) { shelf in
                        VStack(alignment: .leading, spacing: 10) {
                            NavigationLink { PhoneShelf(name: shelf.group.name, titles: shelf.titles) } label: {
                                HStack(spacing: 6) {
                                    Text(shelf.group.name).font(.title3.bold()).lineLimit(1)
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
                if model.shelves(section).isEmpty {
                    if let problem = model.jellyProblem {
                        ContentUnavailableView { Label(problem, systemImage: "wifi.slash") } actions: {
                            Button("Try Again") { Task { await model.loadJelly() } }.buttonStyle(.glass)
                        }
                    } else {
                        ShieldWait(height: 110)
                    }
                }
            }
            .navigationTitle("Movies & TV")
            .navigationDestination(for: Title.self) { title in
                PhoneDetail(title: title).navigationTransition(.zoom(sourceID: title.id, in: zoom))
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
