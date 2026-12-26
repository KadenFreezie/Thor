import SwiftUI

struct HomeView: View {
    @Environment(AppModel.self) private var model
    @State private var featured: [Title] = []
    @State private var shelves: [Shelf] = []
    @State private var current = 0
    @State private var backdrop: String?
    @State private var loaded = false

    struct Shelf: Identifiable {
        let id: String
        let name: String
        let titles: [Title]
    }

    var body: some View {
        NavigationStack {
            ZStack {
                AmbientBackground(art: backdrop)
                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 64) {
                        if !featured.isEmpty {
                            Hero(titles: featured, current: $current, backdrop: $backdrop)
                        } else {
                            Text(greeting).font(.system(size: 64, weight: .bold)).padding([.horizontal, .top], Theme.edge)
                        }
                        personalRails
                        ForEach(shelves) { shelf in
                            Rail(title: shelf.name) {
                                ForEach(shelf.titles.prefix(30)) { title in
                                    NavigationLink(value: title) {
                                        PosterCard(title: title.name, art: title.art, rating: title.rating)
                                    }
                                    .buttonStyle(CardStyle())
                                }
                            }
                        }
                        if !loaded { ProgressView().frame(maxWidth: .infinity) }
                    }
                    .padding(.bottom, 100)
                }
                .ignoresSafeArea()
            }
            .navigationDestination(for: Title.self) { DetailView(title: $0) }
        }
        .task(id: model.generation) { await load() }
    }

    @ViewBuilder private var personalRails: some View {
        let library = model.library
        if !library.resume.isEmpty {
            Rail(title: "Continue watching") {
                ForEach(library.resume) { point in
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
        if !library.favourites.isEmpty {
            Rail(title: "Favourites") { cards(library.favourites) }
        }
        if !library.recentChannels.isEmpty {
            Rail(title: "Recent channels") { cards(library.recentChannels) }
        }
    }

    private func cards(_ items: [Playable]) -> some View {
        ForEach(items) { item in
            Button {
                let live = items.filter(\.isLive)
                if let i = live.firstIndex(of: item) { model.play(live, at: i) } else { model.play(item) }
            } label: { WideCard(item: item) }
            .buttonStyle(CardStyle())
            .contextMenu { FavouriteButton(item: item) }
        }
    }

    private var greeting: String {
        switch Calendar.current.component(.hour, from: Date()) {
        case 5..<12: return "Good morning"
        case 12..<18: return "Good afternoon"
        default: return "Good evening"
        }
    }

    private func load() async {
        loaded = false
        shelves = []
        featured = []
        for section in [Catalogue.movies, .series] {
            guard let categories = try? await model.categories(section) else { continue }
            for category in categories.prefix(3) {
                guard let titles = try? await model.titles(section, category.id), !titles.isEmpty else { continue }
                if Task.isCancelled { return }
                shelves.append(Shelf(id: "\(section.rawValue)-\(category.id)", name: category.name, titles: titles))
                if featured.count < 6 {
                    let fresh = titles.filter { $0.art != nil && !featured.contains($0) }.prefix(3)
                    featured = Array((featured + fresh).prefix(6))
                }
            }
        }
        loaded = true
    }
}

/// Full-width artwork that moves on by itself, with the title's facts over it.
struct Hero: View {
    let titles: [Title]
    @Binding var current: Int
    @Binding var backdrop: String?
    @Environment(AppModel.self) private var model
    @State private var detail: TitleDetail?

    private var title: Title { titles[min(current, titles.count - 1)] }

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            Art(url: detail?.backdrop ?? title.art, maxPixel: 1920) { Color.clear }
                .frame(height: 860)
                .frame(maxWidth: .infinity)
                .mask(LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black, location: 0.5),
                                             .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom))
                .overlay(LinearGradient(colors: [Theme.canvas.opacity(0.92), Theme.canvas.opacity(0.5), .clear],
                                        startPoint: .leading, endPoint: .init(x: 0.72, y: 0.5))
                    .mask(LinearGradient(colors: [.black, .black, .clear], startPoint: .top, endPoint: .bottom)))
                .id(title.id)
                .transition(.opacity)

            VStack(alignment: .leading, spacing: 22) {
                Text(title.name)
                    .font(.system(size: 82, weight: .bold))
                    .lineLimit(2)
                    .minimumScaleFactor(0.6)
                    .shadow(color: .black.opacity(0.4), radius: 14, y: 4)
                Facts(items: [title.rating.map { "★ \($0)" }, detail?.year, detail?.genre, detail?.duration])
                Text(detail?.plot ?? " ")
                    .font(.system(size: 27))
                    .foregroundStyle(Theme.secondary)
                    .lineLimit(3, reservesSpace: true)
                HStack(spacing: 26) {
                    if case .movie(let movie) = title {
                        Button { model.play(movie) } label: { Label("Play", systemImage: "play.fill") }
                            .buttonStyle(PillStyle(primary: true))
                    }
                    NavigationLink(value: title) { Label("Details", systemImage: "info.circle") }
                        .buttonStyle(PillStyle())
                    if titles.count > 1 {
                        Button { step() } label: { Image(systemName: "chevron.right") }
                            .buttonStyle(PillStyle())
                            .accessibilityLabel("Next title")
                        HStack(spacing: 9) {
                            ForEach(titles.indices, id: \.self) { i in
                                Capsule().fill(.white.opacity(i == current ? 1 : 0.32))
                                    .frame(width: i == current ? 30 : 9, height: 9)
                            }
                        }
                        .padding(.leading, 12)
                    }
                }
                .padding(.top, 8)
            }
            .frame(maxWidth: 1000, alignment: .leading)
            .padding(.leading, Theme.edge)
        }
        .frame(height: 860)
        .focusSection()
        .animation(.easeInOut(duration: 0.7), value: current)
        .task(id: title.id) {
            detail = nil
            backdrop = title.art
            let found = try? await model.detail(title)
            guard !Task.isCancelled else { return }
            withAnimation(.easeInOut(duration: 0.5)) { detail = found }
            guard titles.count > 1, !Demo.isOn else { return }
            try? await Task.sleep(for: .seconds(12))
            if !Task.isCancelled { step() }
        }
    }

    private func step() { current = (current + 1) % titles.count }
}

struct FavouriteButton: View {
    let item: Playable
    @Environment(AppModel.self) private var model

    var body: some View {
        let on = model.library.isFavourite(item)
        Button { model.toggleFavourite(item) } label: {
            Label(on ? "Remove from favourites" : "Add to favourites", systemImage: on ? "heart.slash" : "heart")
        }
    }
}
