import SwiftUI

struct DetailView: View {
    let title: Title
    @Environment(AppModel.self) private var model
    @State private var detail: TitleDetail?
    @State private var season: Int?
    @State private var failed = false

    var body: some View {
        ZStack {
            AmbientBackground(art: title.art)
            backdrop
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 56) {
                    header
                    if case .series(let series) = title { episodes(series) }
                }
                .padding(.vertical, 90)
            }
            .ignoresSafeArea()
        }
        .task {
            do {
                let found = try await model.detail(title)
                withAnimation(.easeOut(duration: 0.35)) { detail = found }
                // Coming back from an episode, the season that was open stays open.
                if season == nil { season = found.seasons.first(where: { $0.number > 0 })?.number ?? found.seasons.first?.number }
            } catch { failed = !Task.isCancelled }
        }
    }

    private var backdrop: some View {
        Art(url: detail?.backdrop, maxPixel: 1920) { Color.clear }
            .mask(LinearGradient(colors: [.clear, .black.opacity(0.75), .black], startPoint: .leading, endPoint: .trailing))
            .mask(LinearGradient(colors: [.black, .black.opacity(0.7), .clear], startPoint: .top, endPoint: .bottom))
            .opacity(0.75)
            .ignoresSafeArea()
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 70) {
            Art(url: title.art, maxPixel: 900) { TitlePlaceholder(title: title.name) }
                .frame(width: 400, height: 600)
                .cardFrame()
            VStack(alignment: .leading, spacing: 26) {
                Text(title.name).font(.system(size: 74, weight: .bold)).lineLimit(3).minimumScaleFactor(0.6)
                Facts(items: [title.rating.map { "★ \($0)" }, detail?.year, detail?.genre, detail?.duration])
                if let plot = detail?.plot {
                    Text(plot).font(.system(size: 28)).foregroundStyle(.white.opacity(0.8)).lineLimit(6)
                }
                if let cast = detail?.cast {
                    Text(cast).font(.system(size: 24)).foregroundStyle(Theme.faint).lineLimit(2)
                }
                actions.padding(.top, 14)
            }
            .frame(maxWidth: 1000, alignment: .leading)
            .padding(.top, 30)
        }
        .padding(.horizontal, Theme.edge)
        .frame(minHeight: 640, alignment: .top)
    }

    private var actions: some View {
        HStack(spacing: 26) {
            switch title {
            case .movie(let movie):
                let resume = model.library.resumeSeconds(movie)
                Button { model.play(movie) } label: {
                    Label(resume.map { "Resume at \(Clock.text($0))" } ?? "Play", systemImage: "play.fill")
                }
                .buttonStyle(PillStyle(primary: true))
                if resume != nil {
                    Button { model.play(movie, fromStart: true) } label: { Label("Start over", systemImage: "arrow.counterclockwise") }
                        .buttonStyle(PillStyle())
                }
            case .series(let series):
                if let next = nextUp(series) {
                    Button { model.play(next.queue, at: next.index) } label: { Label(next.label, systemImage: "play.fill") }
                        .buttonStyle(PillStyle(primary: true))
                } else if failed {
                    Text("The provider didn't send any episodes.").font(.system(size: 26)).foregroundStyle(Theme.faint)
                }
            }
            let saved = model.library.isFavourite(title.playable)
            Button { model.toggleFavourite(title.playable) } label: { Image(systemName: saved ? "heart.fill" : "heart").contentTransition(.symbolEffect(.replace)).symbolEffect(.bounce, value: saved) }
                .buttonStyle(PillStyle())
                .accessibilityLabel(saved ? "Remove from favorites" : "Add to favorites")
        }
        .focusSection()
    }

    private func queue(_ series: Series) -> [Playable] {
        (detail?.seasons ?? []).flatMap(\.episodes).map { $0.playable(of: series, tmdb: detail?.tmdb, year: detail?.year.flatMap { Int($0) }) }
    }

    /// The latest half-watched episode, or the first one.
    private func nextUp(_ series: Series) -> (queue: [Playable], index: Int, label: String)? {
        let all = queue(series)
        guard !all.isEmpty else { return nil }
        for point in model.library.resume {
            if let i = all.firstIndex(where: { $0.id == point.id }) { return (all, i, "Resume") }
        }
        let first = detail?.seasons.first(where: { $0.number > 0 })?.episodes.first
        return (all, all.firstIndex { $0.streamID == first?.id } ?? 0, "Play")
    }

    @ViewBuilder private func episodes(_ series: Series) -> some View {
        let seasons = detail?.seasons ?? []
        if seasons.count > 1 {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 22) {
                    ForEach(seasons) { s in
                        Button(s.number == 0 ? "Specials" : "Season \(s.number)") { season = s.number }
                            .buttonStyle(PillStyle(primary: s.number == season))
                    }
                }
                .padding(.horizontal, Theme.edge)
                .padding(.vertical, 12)
            }
            .scrollClipDisabled()
            .focusSection()
        }
        let all = queue(series)
        LazyVStack(spacing: 8) {
            ForEach(seasons.first { $0.number == season }?.episodes ?? []) { episode in
                Button {
                    if let i = all.firstIndex(where: { $0.streamID == episode.id }) { model.play(all, at: i) }
                } label: { EpisodeRow(episode: episode, resume: model.library.resume.first { $0.id == episode.playable(of: series).id }) }
                .buttonStyle(RowStyle())
            }
        }
        .padding(.horizontal, Theme.edge - 22)
        .focusSection()
    }
}

struct EpisodeRow: View {
    let episode: Episode
    let resume: ResumePoint?

    var body: some View {
        HStack(spacing: 32) {
            Art(url: episode.art, maxPixel: 520) {
                ZStack {
                    Color(white: 0.14)
                    Text("\(episode.number)").font(.system(size: 52, weight: .bold)).foregroundStyle(Theme.faint)
                }
            }
            .frame(width: 256, height: 144)
            .overlay(alignment: .bottom) {
                if let resume { ProgressLine(value: resume.fraction).padding(12) }
            }
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            VStack(alignment: .leading, spacing: 8) {
                Text("\(episode.number). \(episode.title)").font(.system(size: 30, weight: .semibold)).lineLimit(1)
                if let duration = episode.duration {
                    Text(duration).font(.system(size: 22)).opacity(0.6)
                }
                if let plot = episode.plot {
                    Text(plot).font(.system(size: 24)).opacity(0.7).lineLimit(2)
                }
            }
        }
    }
}
