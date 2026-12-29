import SwiftUI

/// Movies or series, one category at a time.
struct BrowseView: View {
    let section: Catalogue
    @Environment(AppModel.self) private var model
    @Environment(\.pageInset) private var inset
    @State private var categories: [Category] = []
    @State private var titles: [Title] = []
    @State private var loading = true
    @State private var error: String?

    private let columns = Array(repeating: GridItem(.fixed(232), spacing: 45, alignment: .top), count: 6)

    var body: some View {
        ZStack {
            AmbientBackground(art: titles.first?.art)
            if let error {
                Notice(icon: "wifi.exclamationmark", title: "This didn't load", message: error) { Task { await start() } }
                    .padding(.leading, inset - Theme.edge)
            } else {
                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 44) {
                        PageHeader(title: section == .movies ? "Movies" : "Series") {
                            if !categories.isEmpty { CategoryButton(section: section, name: categoryName) }
                        }
                        .entrance(0)
                        grid.entrance(3)
                    }
                    .padding(.leading, inset)
                    .padding(.trailing, Theme.edge)
                    .padding(.vertical, 60)
                }
                .ignoresSafeArea()
                .besideMenu()
            }
        }
        .task(id: model.generation) { await start() }
        .task(id: model.category[section]) { await loadTitles() }
    }

    private var chosen: String? { model.category[section] ?? categories.first?.id }
    private var categoryName: String { categories.first { $0.id == chosen }?.name ?? "All" }

    @ViewBuilder private var grid: some View {
        if loading {
            ShieldWait().frame(maxWidth: .infinity, minHeight: 500)
        } else if titles.isEmpty {
            Text(categories.isEmpty ? "Nothing here. Your playlist has none, or all of it is hidden in Settings" : "Nothing in this category").font(.system(size: 28)).foregroundStyle(Theme.faint)
                .frame(maxWidth: .infinity, minHeight: 500)
        } else {
            LazyVGrid(columns: columns, alignment: .leading, spacing: 56) {
                ForEach(titles) { PosterLink(title: $0) }
            }
            .focusSection()
        }
    }

    private func start() async {
        error = nil
        do {
            categories = try await model.groups(section)
            guard chosen != nil else { titles = []; loading = false; return }
            await loadTitles()
        } catch is CancellationError {
        } catch { self.error = error.localizedDescription }
    }

    private func loadTitles() async {
        guard let chosen else { return }
        loading = true
        do {
            let list = try await model.titles(section, chosen)
            // Another category may have been picked while this one was slow to come.
            guard !Task.isCancelled, chosen == self.chosen else { return }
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
