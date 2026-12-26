import SwiftUI

struct HomeView: View {
    @Environment(AppModel.self) private var model
    @State private var featured: [Featured] = []
    @State private var shelves: [Shelf] = []
    @State private var liveNow: [Playable] = []
    @State private var current = 0
    @State private var loaded = false

    struct Featured: Identifiable {
        let title: Title
        let tag: String
        var id: String { title.id }
    }

    struct Shelf: Identifiable {
        let id: String
        let name: String
        let titles: [Title]
    }

    var body: some View {
        let library = model.library
        let channels = library.favourites.filter(\.isLive)
        let recent = library.recentChannels.filter { !library.isFavourite($0) }
        let titles = library.favourites.compactMap(Title.init)
        ZStack {
            AmbientBackground(art: featured.isEmpty ? nil : featured[min(current, featured.count - 1)].title.art)
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 56) {
                    if !featured.isEmpty {
                        Hero(items: featured, current: $current)
                    } else if !loaded {
                        ProgressView().frame(maxWidth: .infinity).frame(height: 700)
                    } else {
                        Color.clear.frame(height: 40)
                    }
                    if !library.resume.isEmpty { resumeRail(library.resume) }
                    if !channels.isEmpty { channelRail("Favorite channels", channels) { model.page = .favorites } }
                    if !recent.isEmpty { channelRail("Recent channels", recent, viewAll: nil) }
                    // Something live to start with, until there is a history to show.
                    if channels.isEmpty && recent.isEmpty && !liveNow.isEmpty {
                        channelRail("Live TV", liveNow) { model.page = .live }
                    }
                    if !titles.isEmpty { posterRail("Favorite movies and series", titles) }
                    ForEach(shelves) { posterRail($0.name, $0.titles) }
                }
                .padding(.bottom, 100)
            }
            .ignoresSafeArea()
        }
        .task(id: model.generation) { await load() }
    }

    private func resumeRail(_ points: [ResumePoint]) -> some View {
        Rail(title: "Continue watching") {
            ForEach(points) { point in
                Button { model.play(point.item) } label: {
                    WideCard(item: point.item, progress: point.fraction,
                             note: "\(max(1, (point.duration - point.seconds) / 60))m left")
                }
                .buttonStyle(CardStyle())
                .contextMenu {
                    Button("Start from the beginning") { model.play(point.item, fromStart: true) }
                    Button("Remove from this row", role: .destructive) { model.forget(point.item) }
                }
            }
        }
    }

    private func channelRail(_ name: String, _ channels: [Playable], viewAll: (() -> Void)?) -> some View {
        Rail(title: name, viewAll: viewAll) {
            ForEach(channels.indices, id: \.self) { ChannelButton(channels: channels, index: $0) }
        }
    }

    private func posterRail(_ name: String, _ titles: [Title]) -> some View {
        Rail(title: name) { ForEach(titles) { PosterLink(title: $0) } }
    }

    private func load() async {
        loaded = false
        shelves = []
        featured = []
        liveNow = []
        current = 0
        // Providers list the same film in several categories. Each title appears once on this page.
        var seen = Set(model.library.favourites.map(\.id) + model.library.resume.map(\.id))
        var names = Set<String>()
        if let first = try? await model.groups(.live).first(where: { $0.id != AppModel.favoritesGroup.id }) {
            liveNow = Array(((try? await model.channels(first.id)) ?? []).prefix(20))
        }
        for section in [Catalogue.movies, .series] {
            guard let categories = try? await model.groups(section) else { continue }
            for category in categories.prefix(3) {
                guard let all = try? await model.titles(section, category.id) else { continue }
                if Task.isCancelled { return }
                var fresh: [Title] = []
                for title in all where fresh.count < 34 && seen.insert(title.playable.id).inserted { fresh.append(title) }
                let lead = fresh.filter { $0.art != nil }.prefix(2)
                featured += lead.map { Featured(title: $0, tag: section == .movies ? "Movie" : "Series") }
                fresh.removeAll { t in lead.contains { $0.id == t.id } }
                guard !fresh.isEmpty else { continue }
                // Movies and series can both have a "Drama".
                let name = names.insert(category.name.lowercased()).inserted ? category.name : "\(category.name) series"
                shelves.append(Shelf(id: "\(section.rawValue)-\(category.id)", name: name, titles: fresh))
            }
        }
        loaded = true
    }
}

/// Artwork across the whole screen, running on behind the sidebar and the first row.
struct Hero: View {
    let items: [HomeView.Featured]
    @Binding var current: Int
    @Environment(AppModel.self) private var model
    @State private var detail: TitleDetail?

    private var item: HomeView.Featured { items[min(current, items.count - 1)] }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Spacer()
            Text(item.tag)
                .font(.system(size: 22, weight: .bold))
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .background(Color.black.opacity(0.45), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            Text(item.title.name)
                .font(.system(size: 80, weight: .heavy))
                .lineLimit(2)
                .minimumScaleFactor(0.6)
                .shadow(color: .black.opacity(0.45), radius: 14, y: 4)
            Facts(items: [detail?.genre, detail?.year, detail?.duration, item.title.rating.map { "★ \($0)" }])
            Text(detail?.plot ?? " ")
                .font(.system(size: 26))
                .foregroundStyle(.white.opacity(0.85))
                .lineLimit(2, reservesSpace: true)
            HStack(spacing: 22) {
                NavigationLink(value: item.title) { Label("More info", systemImage: "info.circle") }
                    .buttonStyle(PillStyle(primary: true))
                if items.count > 1 {
                    Button { step() } label: { Image(systemName: "chevron.right") }
                        .buttonStyle(PillStyle())
                        .accessibilityLabel("Next title")
                    Spacer()
                    HStack(spacing: 11) {
                        ForEach(items.indices, id: \.self) { i in
                            Circle().fill(Color.white.opacity(i == current ? 1 : 0.35)).frame(width: 11, height: 11)
                        }
                    }
                    .padding(.horizontal, 20)
                    .frame(height: 36)
                    .background(Color.black.opacity(0.4), in: Capsule())
                }
            }
            .padding(.top, 8)
        }
        .frame(maxWidth: 960, alignment: .leading)
        .padding(.leading, Theme.inset)
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: 760)
        .focusSection()
        .background(alignment: .top) { picture }
        .animation(.easeInOut(duration: 0.7), value: current)
        .task(id: item.id) {
            detail = nil
            let found = try? await model.detail(item.title)
            guard !Task.isCancelled else { return }
            withAnimation(.easeInOut(duration: 0.5)) { detail = found }
            guard items.count > 1, !Demo.isOn else { return }
            try? await Task.sleep(for: .seconds(12))
            if !Task.isCancelled { step() }
        }
    }

    private var picture: some View {
        Art(url: detail?.backdrop ?? item.title.art, maxPixel: 1920) { Color.clear }
            .overlay {
                LinearGradient(colors: [Theme.canvas.opacity(0.85), Theme.canvas.opacity(0.35), .clear],
                               startPoint: .leading, endPoint: .init(x: 0.8, y: 0.5))
            }
            .frame(height: 1080)
            .mask(LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black, location: 0.5),
                                         .init(color: .clear, location: 0.97)], startPoint: .top, endPoint: .bottom))
            .id(item.id)
            .transition(.opacity)
    }

    private func step() { current = (current + 1) % items.count }
}
