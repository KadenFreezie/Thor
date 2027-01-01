import SwiftUI

/// A movie's or show's own page: its picture over the whole screen, everything there is to know, episodes, cast and more like it.
///
/// What the provider sends is there first. The Movie Database adds to it a moment later, where this version of Thor has a key for it.
struct DetailView: View {
    let title: Title
    @Environment(AppModel.self) private var model
    @State private var detail: TitleDetail?
    @State private var extra: TitleExtra?
    /// The cast again, with the faces that were found for it.
    @State private var faces: [CastMember]?
    @State private var faced = false
    @State private var stills: [Int: String] = [:]
    @State private var kin: [Title] = []
    @State private var season: Int?
    @State private var failed = false
    @State private var noYouTube = false

    var body: some View {
        ZStack {
            Theme.canvas.ignoresSafeArea()
            backdrop
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 56) {
                    header
                    if case .series(let series) = title { episodes(series) }
                    if !credits.isEmpty { small }
                    if !cast.isEmpty {
                        Rail(title: "Cast") { ForEach(cast) { PersonCard(person: $0, server: title.remote != nil) } }
                    }
                    if !kin.isEmpty {
                        Rail(title: "More like this") { ForEach(kin) { PosterLink(title: $0) } }
                    }
                }
                .padding(.vertical, 90)
            }
            .ignoresSafeArea()
        }
        .environment(\.pageInset, Theme.edge)
        .task {
            // Coming back from an episode or another title, everything is still there.
            if detail == nil {
                do {
                    let found = try await model.detail(title)
                    withAnimation(.easeOut(duration: 0.35)) { detail = found }
                    if season == nil { season = firstSeason(found) }
                } catch { failed = !Task.isCancelled }
            }
            guard !Task.isCancelled else { return }
            if extra == nil, let more = await model.extra(title, detail), !Task.isCancelled {
                withAnimation(.easeOut(duration: 0.35)) { extra = more }
            }
            guard !Task.isCancelled else { return }
            await findFaces()
        }
        .task {
            // A movie's sources are asked for while its page is being read, so that Play has less to wait for.
            guard case .movie(let movie) = title, movie.remote != nil, !model.isDemo else { return }
            try? await Task.sleep(for: .seconds(1.5))
            if !Task.isCancelled { model.jelly.prepare(movie) }
        }
        .task { await findKin() }
        .task(id: detail?.imdb) { await findStills() }
    }

    private func findStills() async {
        guard case .series = title, let found = detail, let url = found.imdb.flatMap(EpisodeStills.find) else { return }
        func ask(_ url: URL) async -> Data? {
            guard let answer = try? await URLSession.shared.data(for: URLRequest(url: url, timeoutInterval: 10)),
                  (answer.1 as? HTTPURLResponse)?.statusCode == 200 else { return nil }
            return answer.0
        }
        guard let show = await ask(url).flatMap(EpisodeStills.show), let list = EpisodeStills.list(show), let data = await ask(list) else { return }
        stills = EpisodeStills.match(found.seasons, data)
    }

    /// Faces for those of the cast who came without one. Trakt is asked about the title, then TVmaze about each one still missing.
    private func findFaces() async {
        guard !faced, !model.isDemo, detail != nil || title.remote == nil else { return }
        var people = cast
        guard people.isEmpty || people.contains(where: { $0.photo == nil }) else { return }
        func ask(_ request: URLRequest) async -> Data? {
            guard let answer = try? await URLSession.shared.data(for: request),
                  (answer.1 as? HTTPURLResponse)?.statusCode == 200 else { return nil }
            return answer.0
        }
        func show() { withAnimation(.easeOut(duration: 0.35)) { faces = people } }

        if let client = TrackService.trakt.client {
            func trakt(_ path: String, _ query: [(String, String)] = []) async -> Data? {
                await ask(TrackService.look(path, query, client: client, version: AppModel.version))
            }
            let series: Bool
            if case .series = title { series = true } else { series = false }
            let kind = series ? "show" : "movie"
            // It takes an IMDb number as it is. Any other has to be looked up first, by number or else by name.
            var id = detail?.imdb.flatMap { $0.hasPrefix("tt") ? $0 : nil }
            if id == nil, let tmdb = detail?.tmdb ?? extra?.tmdb {
                id = await trakt("search/tmdb/\(tmdb)", [("type", kind)]).flatMap { TrackService.looked(up: $0) }.map(String.init)
            }
            if id == nil {
                let name = Watched.name(title.name), year = name.year ?? detail?.year.flatMap { Int($0) }
                id = await trakt("search/\(kind)", [("query", TrackService.searchable(name.title))])
                    .flatMap { TrackService.pick($0, title: name.title, year: year) }.map(String.init)
            }
            if let id, let data = await trakt("\(kind)s/\(id)/people", [("extended", "full")]) {
                people = CastPhotos.fill(people, from: CastPhotos.trakt(data))
                if Task.isCancelled { return }
                show()
            }
        }
        for i in people.indices where people[i].photo == nil {
            guard !Task.isCancelled, let url = CastPhotos.search(people[i].name) else { return }
            // It stops answering after some twenty in ten seconds.
            guard let data = await ask(URLRequest(url: url, timeoutInterval: 10)) else { break }
            if let photo = CastPhotos.picture(data, of: people[i].name) {
                people[i].photo = photo
                show()
            }
        }
        faced = !Task.isCancelled
    }

    /// The season of the episode that is next, or else the first one.
    private func firstSeason(_ found: TitleDetail) -> Int? {
        if case .series(let series) = title, let point = nextPoint(found.queue(of: series)) {
            if let open = found.seasons.first(where: { $0.episodes.contains { $0.id == point.item.streamID } }) { return open.number }
        }
        return found.seasons.first(where: { $0.number > 0 })?.number ?? found.seasons.first?.number
    }

    private func findKin() async {
        guard kin.isEmpty else { return }
        let store = model.titleStore
        await store.load(model)
        let facts = store.facts, titles = store.titles, id = title.id
        let places = await Task.detached(priority: .utility) { TitleKin.places(of: id, in: facts) }.value
        guard !Task.isCancelled else { return }
        withAnimation(.easeOut(duration: 0.35)) { kin = places.filter { titles.indices.contains($0) }.map { titles[$0] } }
    }

    // MARK: What is known

    private var cast: [CastMember] {
        if let faces { return faces }
        if let known = extra?.cast, !known.isEmpty { return known }
        return CastMember.list(detail?.cast)
    }

    private var plot: String? { detail?.plot ?? extra?.plot }

    private var rating: String? {
        let score = extra?.score ?? title.rating.flatMap(Double.init)
        return score.map { String(format: "★ %.1f", $0) }
    }

    private var length: String? {
        guard let minutes = extra?.minutes else { return detail?.duration }
        return minutes >= 60 ? "\(minutes / 60) h \(minutes % 60) min" : "\(minutes) min"
    }

    private var count: String? {
        let seasons = (detail?.seasons ?? []).filter { $0.number > 0 }
        guard !seasons.isEmpty else { return nil }
        return seasons.count == 1 ? "\(seasons[0].episodes.count) episodes" : "\(seasons.count) seasons"
    }

    private var genres: String? { extra.flatMap { $0.genres.isEmpty ? nil : $0.genres.prefix(4).joined(separator: ", ") } ?? detail?.genre }

    private var badges: [String] { [detail?.age ?? extra?.age].compactMap { $0 } + (detail?.badges ?? []) }

    /// The small print, line by line.
    private var credits: [(name: String, value: String)] {
        var out: [(name: String, value: String)] = []
        func add(_ name: String, _ value: String?) { if let value, !value.isEmpty { out.append((name: name, value: value)) } }
        let series: Bool
        if case .series = title { series = true } else { series = false }
        let directors = extra.map { $0.directors.joined(separator: ", ") } ?? ""
        add(series && !directors.isEmpty ? "Created by" : "Director", directors.isEmpty ? detail?.director : directors)
        add("Written by", extra?.writers.joined(separator: ", "))
        add("Network", extra?.network)
        add("Country", extra.flatMap { $0.countries.isEmpty ? nil : $0.countries.prefix(3).joined(separator: ", ") } ?? detail?.country)
        if series { add("Status", extra?.status) }
        return out
    }

    // MARK: The top

    private var backdrop: some View {
        Art(url: detail?.backdrop ?? extra?.backdrop, maxPixel: 1920) { Color.clear }
            .mask(LinearGradient(colors: [.black.opacity(0.55), .black], startPoint: .leading, endPoint: .trailing))
            .mask(LinearGradient(colors: [.black, .black.opacity(0.75), .clear], startPoint: .top, endPoint: .bottom))
            .ignoresSafeArea()
    }

    /// The picture stays clear at the top: the name, what it is and the buttons stand below it on the left, the story beside them.
    private var header: some View {
        VStack(alignment: .leading, spacing: 20) {
            if let logo = extra?.logo {
                Art(url: logo, maxPixel: 900, fit: true, anchor: .leading) { name }
                    .frame(width: 560, height: 160)
                    .accessibilityLabel(title.name)
            } else { name.frame(maxWidth: 1100, alignment: .leading) }
            HStack(spacing: 18) {
                Facts(items: [rating, detail?.year, genres, length, count])
                ForEach(badges, id: \.self) { badge in
                    Text(badge).font(.system(size: 20, weight: .bold)).padding(.horizontal, 11).padding(.vertical, 4)
                        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Color.white.opacity(0.45), lineWidth: 1.5))
                }
            }
            HStack(alignment: .bottom, spacing: 60) {
                actions.frame(width: 560, alignment: .leading)
                if let plot { Text(plot).font(.system(size: 27)).foregroundStyle(.white.opacity(0.85)).lineLimit(4).frame(maxWidth: 1050, alignment: .leading) }
            }
        }
        .padding(.horizontal, Theme.edge)
        .frame(maxWidth: .infinity, minHeight: 560, alignment: .bottomLeading)
        // The buttons are narrow, so from the far end of a row below, up would find nothing without this.
        .focusSection()
    }

    private var small: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(credits, id: \.name) { line in
                HStack(alignment: .firstTextBaseline, spacing: 18) {
                    Text(line.name).foregroundStyle(Theme.faint).frame(width: 150, alignment: .leading)
                    Text(line.value).foregroundStyle(.white.opacity(0.85)).lineLimit(1)
                }
            }
        }
        .font(.system(size: 24, weight: .medium))
        .padding(.horizontal, Theme.edge)
    }

    private var name: some View { Text(title.name).font(.system(size: 70, weight: .bold)).lineLimit(2).minimumScaleFactor(0.6) }

    private var actions: some View {
        VStack(alignment: .leading, spacing: 18) {
            switch title {
            case .movie(let movie):
                let resume = model.resumeSeconds(movie)
                HStack(spacing: 18) {
                    play(resume.map { "Resume at \(Clock.text($0))" } ?? "Play", [movie], 0) { model.play(movie) }
                    heart
                }
                HStack(spacing: 18) {
                    if resume != nil {
                        Button { model.play(movie, fromStart: true) } label: { Image(systemName: "arrow.counterclockwise") }
                            .buttonStyle(PillStyle())
                            .accessibilityLabel("Start over")
                    }
                    trailer
                }
            case .series(let series):
                if let next = nextUp(series) {
                    HStack(spacing: 18) {
                        play(next.label, next.queue, next.index) { model.play(next.queue, at: next.index) }
                        heart
                    }
                } else {
                    if failed {
                        Text(title.remote == nil ? "The provider didn't send any episodes." : "Your Jellyfin server didn't send any episodes.").font(.system(size: 26)).foregroundStyle(Theme.faint)
                    }
                    heart
                }
                trailer
            }
            if let studio = detail?.studio {
                NavigationLink(value: Maker(name: studio, studio: true)) { Text(studio).lineLimit(1) }.buttonStyle(PillStyle())
            }
        }
        .focusSection()
        .alert("The trailer didn't open", isPresented: $noYouTube) {} message: { Text("Trailers play in the YouTube app. Install it from the App Store on this Apple TV.") }
    }

    /// Only where the provider or the server names one. tvOS can't show YouTube inside Thor.
    @ViewBuilder private var trailer: some View {
        if let video = detail?.trailer, let url = URL(string: "youtube://www.youtube.com/watch?v=\(video)") {
            Button("Trailer") {
                model.trailerAt = Date()
                UIApplication.shared.open(url) { opened in if !opened { model.trailerAt = nil; noYouTube = true } }
            }
                .buttonStyle(PillStyle())
        }
    }

    private var heart: some View {
        let saved = model.isFavourite(title.playable)
        return Button { model.toggleFavourite(title.playable) } label: { MovingSymbol(saved ? "heart.fill" : "heart") }
            .buttonStyle(PillStyle())
            .accessibilityLabel(saved ? "Remove from favorites" : "Add to favorites")
    }

    /// A Jellyfin server can have the same thing several times over. Where Play takes one by itself, holding the click lets the viewer pick.
    private func play(_ label: String, _ queue: [Playable], _ index: Int, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Label(label, systemImage: "play.fill").lineLimit(1).frame(width: 330) }
            .buttonStyle(PillStyle(primary: true))
            .contextMenu {
                if queue[index].remote != nil, !model.asksSource(queue[index]) {
                    Button { model.chooseSource(queue, at: index) } label: { Label("Choose a source", systemImage: "square.stack.3d.up") }
                }
            }
    }

    // MARK: Episodes

    private func isWatched(_ episode: Episode, _ series: Series) -> Bool {
        let id = episode.playable(of: series).id
        return model.jelly.marked[id] ?? (episode.played || model.jelly.done.contains(id))
    }

    /// Only a Jellyfin server keeps what was watched, so only its episodes can be marked.
    @ViewBuilder private func marking(_ all: [Playable], at i: Int) -> some View {
        // Specials are counted by themselves: "up to here" in the show doesn't take them along.
        let seasons = detail?.seasons ?? []
        let season = seasons.first { $0.episodes.contains { $0.id == all[i].streamID } }
        let special = season?.number == 0
        let line = Set(seasons.filter { ($0.number == 0) == special }.flatMap(\.episodes).map(\.id))
        let mine = Set(season?.episodes.map(\.id) ?? [])
        let upTo = Array(all[...i].filter { line.contains($0.streamID) })
        let whole = all.filter { mine.contains($0.streamID) }
        Button { model.jelly.mark(upTo, watched: true) } label: { Label("Watched up to here", systemImage: "checkmark.circle") }
        Button { model.jelly.mark(whole, watched: true) } label: { Label("Season watched", systemImage: "checkmark.circle.fill") }
        Button { model.jelly.mark(whole, watched: false) } label: { Label("Season unwatched", systemImage: "circle") }
    }

    /// The number at The Movie Database goes along with each episode: it is what skipping intros and Trakt go by.
    private func queue(_ series: Series) -> [Playable] {
        guard var all = detail else { return [] }
        all.tmdb = all.tmdb ?? extra?.tmdb
        return all.queue(of: series)
    }

    private func nextPoint(_ all: [Playable]) -> ResumePoint? {
        let ids = Set(all.map(\.id))
        return model.resumePoints.first { ids.contains($0.id) }
    }

    /// The latest half-watched episode, or the first one.
    private func nextUp(_ series: Series) -> (queue: [Playable], index: Int, label: String)? {
        let all = queue(series)
        guard !all.isEmpty else { return nil }
        func place(_ i: Int) -> String { Watched.place(all[i].subtitle).map { " S\($0.season) E\($0.number)" } ?? "" }
        if let point = nextPoint(all), let i = all.firstIndex(where: { $0.id == point.id }) {
            return (all, i, (point.seconds > 0 ? "Resume" : "Play") + place(i))
        }
        let proper = (detail?.seasons ?? []).filter { $0.number > 0 }.flatMap(\.episodes)
        // After the last one that was watched, where the server knows about that.
        let later = title.remote == nil ? nil : proper.lastIndex { isWatched($0, series) }.flatMap { proper.indices.contains($0 + 1) ? proper[$0 + 1] : nil }
        let first = later ?? proper.first
        let i = all.firstIndex { $0.streamID == first?.id } ?? 0
        return (all, i, "Play" + place(i))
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
        let shown = seasons.first { $0.number == season }?.episodes ?? []
        // Where the viewer is: the episode that is next.
        let at = nextPoint(all).flatMap { point in shown.first { $0.id == point.item.streamID }?.id }
        ScrollViewReader { scroll in
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 30) {
                    ForEach(shown) { episode in
                        Button {
                            if let i = all.firstIndex(where: { $0.streamID == episode.id }) { model.play(all, at: i) }
                        } label: { EpisodeCard(episode: episode, still: stills[episode.id], fallback: detail?.backdrop ?? title.art, resume: model.resumePoint(episode.playable(of: series)), watched: isWatched(episode, series)) }
                        .buttonStyle(CardStyle())
                        .contextMenu {
                            if let i = all.firstIndex(where: { $0.streamID == episode.id }), all[i].remote != nil {
                                marking(all, at: i)
                                if !model.asksSource(all[i]) {
                                    Button("Choose a source") { model.chooseSource(all, at: i) }
                                }
                            }
                        }
                        .id(episode.id)
                    }
                }
                .padding(.horizontal, Theme.edge)
                .padding(.vertical, 20)
            }
            .scrollClipDisabled()
            .onChange(of: at, initial: true) { _, now in if let now { scroll.scrollTo(now, anchor: .leading) } }
        }
        .focusSection()
    }
}

/// Someone from the cast: a face where there is one, or else the initials. It does nothing when clicked, but the highlight has to
/// be able to go there, or the row couldn't be scrolled.
private struct PersonCard: View {
    let person: CastMember

    /// Only a Jellyfin server knows what else someone is in.
    var server = false

    var body: some View {
        if server {
            NavigationLink(value: Maker(name: person.name, photo: person.photo)) { Face(person: person) }.buttonStyle(CardStyle())
        } else {
            Button {} label: { Face(person: person) }.buttonStyle(CardStyle())
        }
    }

    private struct Face: View {
        let person: CastMember
        @Environment(\.cardFocused) private var focused

        var body: some View {
            VStack(spacing: 14) {
                Art(url: person.photo, maxPixel: 540) {
                    ZStack {
                        Color(white: 0.15)
                        Text(person.initials).font(.system(size: 46, weight: .bold)).foregroundStyle(Theme.secondary)
                    }
                }
                .frame(width: 180, height: 270)
                .cardFrame()
                VStack(spacing: 3) {
                    Text(person.name).font(.system(size: 23, weight: .semibold)).foregroundStyle(focused ? Color.white : Color.white.opacity(0.85))
                    if let role = person.role { Text(role).font(.system(size: 20)).foregroundStyle(Theme.faint) }
                }
                .lineLimit(1)
                .frame(width: 180)
            }
        }
    }
}

struct EpisodeCard: View {
    let episode: Episode
    /// One from TVmaze, and the show's picture, for an episode the server or provider has none of.
    var still: String?
    var fallback: String?
    let resume: ResumePoint?
    var watched = false

    private var facts: [String?] {
        // "2019-10-04" becomes "Oct 4, 2019".
        let day = episode.released.flatMap { try? Date.ISO8601FormatStyle().year().month().day().parse(String($0.prefix(10))) }
        // In the time zone it was read in, or it would be the day before in America.
        return [day?.formatted(Date.FormatStyle(date: .abbreviated, time: .omitted, timeZone: .gmt)), episode.duration, episode.rating.flatMap(Double.init).map { String(format: "★ %.1f", $0) }]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // A Jellyfin server gives the show's picture for an episode without one. TVmaze's own of the episode goes before that.
            let shared = still != nil && episode.art?.contains("/Backdrop?") == true
            Art(url: shared ? nil : episode.art, maxPixel: 700) {
                Art(url: still, maxPixel: 700) {
                    ZStack {
                        Color(white: 0.14)
                        Art(url: fallback, maxPixel: 700) { Color.clear }.opacity(0.45)
                        Text("\(episode.number)").font(.system(size: 64, weight: .bold)).foregroundStyle(.white.opacity(0.85)).shadow(radius: 8)
                    }
                }
                .frame(width: 420, height: 236)
                .clipped()
            }
            .frame(width: 420, height: 236)
            .overlay(alignment: .bottom) {
                if let resume { ProgressLine(value: resume.fraction).padding(14) }
            }
            .overlay(alignment: .topTrailing) {
                if watched, resume == nil {
                    Image(systemName: "checkmark.circle.fill").font(.system(size: 30)).foregroundStyle(.white).shadow(radius: 6).padding(12).accessibilityLabel("Watched")
                }
            }
            .cardFrame()
            Text("\(episode.number). \(episode.title)").font(.system(size: 26, weight: .semibold)).lineLimit(1)
            let line = facts.compactMap { $0 }.joined(separator: "  ·  ")
            if !line.isEmpty { Text(line).font(.system(size: 20)).opacity(0.6).lineLimit(1) }
            if let plot = episode.plot { Text(plot).font(.system(size: 21)).opacity(0.7).lineLimit(2, reservesSpace: true) }
        }
        .frame(width: 420, alignment: .leading)
    }
}
