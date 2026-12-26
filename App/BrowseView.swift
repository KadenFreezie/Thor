import SwiftUI

/// Movies or series: categories as glass pills, posters below.
struct BrowseView: View {
    let section: Catalogue
    @Environment(AppModel.self) private var model
    @State private var categories: [Category] = []
    @State private var selected: String?
    @State private var titles: [Title] = []
    @State private var loading = true
    @State private var error: String?

    private let columns = Array(repeating: GridItem(.fixed(250), spacing: 44, alignment: .top), count: 6)

    var body: some View {
        NavigationStack {
            ZStack {
                AmbientBackground(art: titles.first?.art)
                if let error {
                    Notice(icon: "wifi.exclamationmark", title: "This didn't load", message: error) { Task { await start() } }
                } else {
                    ScrollView(showsIndicators: false) {
                        VStack(alignment: .leading, spacing: 44) {
                            Text(section == .movies ? "Movies" : "Series")
                                .font(.system(size: 68, weight: .bold))
                                .padding(.horizontal, Theme.edge)
                            pills
                            grid
                        }
                        .padding(.vertical, 60)
                    }
                    .ignoresSafeArea()
                }
            }
            .navigationDestination(for: Title.self) { DetailView(title: $0) }
        }
        .task(id: model.generation) { await start() }
        .task(id: selected) { await loadTitles() }
    }

    private var pills: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(spacing: 22) {
                ForEach(categories) { category in
                    Button(category.name) { selected = category.id }
                        .buttonStyle(PillStyle(primary: category.id == selected))
                }
            }
            .frame(height: 90)
            .padding(.horizontal, Theme.edge)
        }
        .scrollClipDisabled()
        .focusSection()
    }

    @ViewBuilder private var grid: some View {
        if loading {
            ProgressView().frame(maxWidth: .infinity, minHeight: 400)
        } else if titles.isEmpty {
            Text("Nothing in this category").font(.system(size: 28)).foregroundStyle(Theme.faint)
                .frame(maxWidth: .infinity, minHeight: 400)
        } else {
            LazyVGrid(columns: columns, alignment: .leading, spacing: 60) {
                ForEach(titles) { title in
                    NavigationLink(value: title) { PosterCard(title: title.name, art: title.art, rating: title.rating) }
                        .buttonStyle(CardStyle())
                }
            }
            .padding(.horizontal, Theme.edge)
            .focusSection()
        }
    }

    private func start() async {
        error = nil
        do {
            categories = try await model.categories(section)
            if selected == nil { selected = categories.first?.id } else { await loadTitles() }
            if categories.isEmpty { loading = false }
        } catch is CancellationError {
        } catch { self.error = error.localizedDescription }
    }

    private func loadTitles() async {
        guard let selected else { return }
        loading = true
        do {
            let list = try await model.titles(section, selected)
            guard !Task.isCancelled else { return }
            titles = list
        } catch is CancellationError {
            return
        } catch {
            guard !Task.isCancelled else { return }
            self.error = error.localizedDescription
        }
        loading = false
    }
}
