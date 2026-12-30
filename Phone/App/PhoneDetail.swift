import SwiftUI

/// A film's or a show's own page.
struct PhoneDetail: View {
    let title: Title
    @Environment(PhoneModel.self) private var model
    @Environment(\.horizontalSizeClass) private var size
    @State private var detail: TitleDetail?
    @State private var problem: String?
    @State private var season: Int?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Color.white.opacity(0.06)
                    .frame(height: size == .regular ? 480 : 300)
                    .overlay { PhoneArt(address: detail?.backdrop ?? model.glance(title)?.backdrop ?? title.art, symbol: "film", fill: true, pixels: 1200) }
                    .clipped()
                    .overlay { LinearGradient(colors: [.clear, .black], startPoint: .center, endPoint: .bottom) }
                    // Pulled down, the picture grows.
                    .visualEffect { content, space in
                        let pull = max(0, space.frame(in: .scrollView).minY)
                        return content.scaleEffect(1 + pull / 300, anchor: .bottom)
                    }
                VStack(alignment: .leading, spacing: 14) {
                    Text(title.name).font(.largeTitle.bold())
                    if !facts.isEmpty { Text(facts).font(.subheadline).foregroundStyle(.secondary) }
                    buttons
                    if let plot = detail?.plot ?? model.glance(title)?.plot { Text(plot).font(.body).foregroundStyle(.white.opacity(0.85)) }
                    if let cast = detail?.cast, !cast.isEmpty { Text("With \(cast)").font(.footnote).foregroundStyle(.secondary) }
                    if let director = detail?.director, !director.isEmpty { Text("Directed by \(director)").font(.footnote).foregroundStyle(.secondary) }
                    if let problem { Text(problem).font(.footnote).foregroundStyle(.secondary) }
                }
                .padding(.horizontal)
                // Lines of text stay short enough to read across.
                .frame(maxWidth: 760, alignment: .leading)
                episodes
            }
            .padding(.bottom)
        }
        .background(Color.black)
        .ignoresSafeArea(edges: .top)
        .navigationBarTitleDisplayMode(.inline)
        .task {
            do { detail = try await model.detail(title) } catch is CancellationError {
            } catch { problem = error.localizedDescription }
        }
        .animation(.easeOut(duration: 0.3), value: detail?.plot)
    }

    private var facts: String {
        [detail?.year, detail?.age, detail?.duration, title.rating.map { "★ \($0)" }, detail?.genre, detail?.badges.joined(separator: " ")]
            .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
    }

    @ViewBuilder private var buttons: some View {
        HStack(spacing: 10) {
            switch title {
            case .movie(let movie):
                let resume = model.resumeSeconds(movie) != nil
                play(resume ? "Resume" : "Play") { model.play(movie) }
                    .contextMenu {
                        if movie.remote != nil, !model.asksSource(movie) {
                            Button("Choose a Source", systemImage: "square.stack.3d.up") { model.chooseSource(movie) }
                        }
                    }
                if resume {
                    Button("From Beginning", systemImage: "arrow.counterclockwise") { model.play(movie, fromStart: true) }
                        .labelStyle(.iconOnly).buttonStyle(.glass)
                }
            case .series:
                if let next = upNext {
                    play("Play S\(next.season) E\(next.number)") { start(next) }
                }
            }
            let kept = model.isFavourite(title.playable)
            Button(kept ? "Remove from My List" : "Add to My List", systemImage: kept ? "heart.fill" : "heart") { model.toggleFavourite(title.playable) }
                .labelStyle(.iconOnly).buttonStyle(.glass)
                .contentTransition(.symbolEffect(.replace))
                .sensoryFeedback(.selection, trigger: kept)
        }
        .controlSize(.large)
    }

    private func play(_ words: String, _ act: @escaping () -> Void) -> some View {
        Button(action: act) { Label(words, systemImage: "play.fill").font(.headline).foregroundStyle(model.onTint).frame(maxWidth: .infinity) }
            .buttonStyle(.glassProminent)
            .tint(model.tint)
    }

    private var all: [Episode] { detail?.seasons.flatMap(\.episodes) ?? [] }

    private func item(_ episode: Episode) -> Playable? {
        guard case .series(let series) = title else { return nil }
        return episode.playable(of: series, tmdb: detail?.tmdb, year: detail?.year.flatMap { Int($0) })
    }

    /// The one that was started, or else the first that wasn't watched.
    private var upNext: Episode? {
        all.first { item($0).map { model.resumeSeconds($0) != nil } == true } ?? all.first { !$0.played } ?? all.first
    }

    private func start(_ episode: Episode) {
        guard case .series(let series) = title, let detail, let one = item(episode) else { return }
        model.play(one, in: detail.queue(of: series))
    }

    @ViewBuilder private var episodes: some View {
        if let seasons = detail?.seasons, !seasons.isEmpty {
            let chosen = season ?? upNext?.season ?? seasons[0].number
            ScrollView(.horizontal) {
                HStack {
                    ForEach(seasons) { one in
                        Button("Season \(one.number)") { withAnimation(.snappy) { season = one.number } }
                            .buttonStyle(.glass)
                            .opacity(one.number == chosen ? 1 : 0.55)
                    }
                }
                .padding(.horizontal)
            }
            .scrollIndicators(.hidden)
            LazyVStack(spacing: 14) {
                ForEach(seasons.first { $0.number == chosen }?.episodes ?? []) { episode in
                    Button { start(episode) } label: { row(episode) }.buttonStyle(PhonePress())
                        .contextMenu {
                            if let one = item(episode), one.remote != nil, !model.asksSource(one) {
                                Button("Choose a Source", systemImage: "square.stack.3d.up") { model.chooseSource(one) }
                            }
                        }
                }
            }
            .padding(.horizontal)
        } else if case .series = title, detail == nil, problem == nil {
            ShieldWait(height: 80).frame(maxWidth: .infinity)
        }
    }

    private func row(_ episode: Episode) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Color.white.opacity(0.08)
                .frame(width: 128, height: 72)
                .overlay { PhoneArt(address: episode.art, symbol: "tv", fill: true) }
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            VStack(alignment: .leading, spacing: 4) {
                Text("\(episode.number). \(episode.title)").font(.subheadline.bold()).lineLimit(2)
                if let plot = episode.plot { Text(plot).font(.caption).foregroundStyle(.secondary).lineLimit(2) }
                if let one = item(episode), let done = model.resumeSeconds(one) {
                    Text("\(max(1, done / 60)) min watched").font(.caption2).foregroundStyle(model.tint)
                } else if episode.played {
                    Label("Watched", systemImage: "checkmark").font(.caption2).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
        }
    }
}
