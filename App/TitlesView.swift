import SwiftUI

/// Movies and TV shows together: a search field, what was being watched, and then one of four layouts.
/// Discover is the same page with another start: a big picture that changes by itself, the genres, and the rows.
struct TitlesView: View {
    var discover = false
    @Environment(AppModel.self) private var model
    @Environment(\.pageInset) private var inset
    @Environment(\.moves) private var moves
    @State private var text = ""
    @State private var filter = TitleFilter()
    @State private var answer = TitleAnswer()
    /// Pages opened from this one, such as a genre. Back leaves them one by one.
    @State private var steps: [Step] = []
    /// How much of the grid there is so far. It grows as the end comes near.
    @State private var most = Self.batch
    @State private var lit: Lit?
    /// What was found out about it since.
    @State private var more = Known()
    /// What a Jellyfin server found, and for which words.
    @State private var far = Far()
    @State private var tab = Tab.genres
    @FocusState private var spot: Spot?
    /// The search field has the highlight, which is what brings it into sight.
    @FocusState private var searching: Bool
    /// The big picture's first button on Discover.
    @FocusState private var leading: Bool
    @State private var scene = Spotlight.Stage()
    /// The rows have come up over the big picture.
    @State private var lower = false
    /// Where the highlight was before it went to the menu.
    @State private var last: Spot?

    private static let batch = 180

    private struct Step {
        let look: TitleLook
        let name: String
        /// How the page was that it was opened from.
        let filter: TitleFilter
        let spot: Spot?
    }

    private enum Tab: String, CaseIterable {
        case genres = "Genres", years = "Years", playlist = "Your playlist"
    }

    enum Spot: Hashable {
        case resume(String)
        case title(shelf: String, id: String)
        case tile(String)
    }

    /// What the top of the shelves is about.
    private enum Lit: Equatable {
        case title(Title), point(ResumePoint)
        var id: String {
            switch self {
            case .title(let one): return one.id
            case .point(let one): return "resume-" + one.id
            }
        }
    }

    private struct Known { var id: String?; var detail: TitleDetail?; var extra: TitleExtra? }

    private struct Far { var words = ""; var titles: [Title] = [] }

    private var store: TitleStore { model.titleStore }
    private var look: TitleLook { steps.last?.look ?? (discover ? .shelves : model.preferences.titleLook) }
    private var onDiscover: Bool { discover && steps.isEmpty }
    private var page: Page { discover ? .discover : .movies }
    private var picks: [Spotlight.Pick] { Spotlight.mix(answer.shelves.map { Spotlight.Row(name: $0.name, titles: $0.titles) }, most: 8, model) }
    private var both: Bool { model.shows(.movie) && model.shows(.series) }
    private var words: String { let typed = text.trimmingCharacters(in: .whitespaces); return typed.count >= 2 ? typed : "" }
    private var query: TitleQuery { TitleQuery(stamp: store.stamp, look: look, filter: filter, words: words, seen: filter.unseen ? model.seenTitles.count : 0, byGroup: model.titlesByGroup, discover: onDiscover) }

    private var points: [ResumePoint] {
        model.resumePoints.filter { point in
            guard model.shows(point.item.kind), !point.item.isRecording, point.item.past == nil else { return false }
            return filter.kind == .all || (point.item.kind == .episode) == (filter.kind == .series)
        }
    }

    private var saved: [Title] {
        model.favourites.filter { model.shows($0.kind) && (filter.kind == .all || ($0.kind == .series) == (filter.kind == .series)) }.compactMap(Title.init)
    }

    var body: some View {
        ZStack {
            Theme.canvas.ignoresSafeArea()
            if onShelves, model.preferences.rowArt { HeroBackdrop(wide: wide, poster: art) }
            if onDiscover, words.isEmpty { HeroBackdrop(wide: scene.wide, poster: scene.poster).opacity(!lower ? 1 : model.preferences.rowArt ? 0.25 : 0).animation(.easeOut(duration: 0.25), value: lower) }
            layout
                .ignoresSafeArea()
                .besideMenu()
        }
        .task(id: "\(model.generation)|\(model.listRound)|\(model.titleSource)|\(model.shows(.movie))|\(model.shows(.series))") { await store.load(model) }
        .task(id: query) { await find() }
        .task(id: genreKey) { await loadGenre() }
        .task(id: discover ? model.lists.stamp(model) : "") { if discover { await model.lists.keepFresh(model) } }
        .task(id: "\(model.titleSource)|\(words)") { await searchServer() }
        .task(id: onShelves ? lit?.id : nil) { await learn() }
        .onChange(of: store.source) { old, _ in if !old.isEmpty { startAgain() } }
        .onChange(of: spot) { _, now in if let now { last = now }; light(now) }
        .onChange(of: leading) { _, now in if now { last = nil } }
        .onChange(of: model.entries) { _, _ in enter(last) }
        // Back clears the search, then leaves a genre, then opens the menu.
        .onChange(of: !steps.isEmpty || !text.isEmpty, initial: true) { _, deep in if deep { model.stepPage = page } else if model.stepPage == page { model.stepPage = nil } }
        .onChange(of: model.steps) { _, _ in stepBack() }
        .onDisappear { if model.stepPage == page { model.stepPage = nil } }
    }

    // MARK: Layouts

    /// The search field stays the same one whatever is below it. It used to belong to each layout, so the change to the results
    /// after two letters put a new one in its place, and the keyboard closed in the middle of a word.
    private var layout: some View {
        VStack(alignment: .leading, spacing: 0) {
            header.padding(.top, 60)
            if !words.isEmpty {
                scrolling { results }
            } else if onDiscover {
                discovery
            } else {
                switch look {
                case .shelves: shelves
                case .bar: scrolling { continuing; genreRows; bar; grid(6, spacing: 45).padding(.leading, inset) }
                case .side: side
                case .tiles: scrolling { continuing; tiles }
                }
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
    }

    private func scrolling<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 44) {
                if let step = steps.last, words.isEmpty { Text(step.name).font(.system(size: 52, weight: .bold)).lineLimit(1).padding(.leading, inset) }
                content()
            }
            .padding(.top, 40)
            .padding(.bottom, 100)
        }
    }

    /// The same on every layout, so that searching is always in one place. Out of sight until the highlight goes up to it from the first row.
    private var header: some View {
        TextField(prompt, text: $text)
            .autocorrectionDisabled()
            .fieldBase(prompt, text, icon: "magnifyingglass")
            .focused($searching)
            .frame(width: 760)
            .tourSpot("search")
            // Not quite 0: what can't be seen at all can't be highlighted either.
            .opacity(searching || !text.isEmpty || Tour.shared.step == .search ? 1 : 0.02)
            .animation(.easeOut(duration: 0.18), value: searching)
            .frame(maxWidth: .infinity)
            .frame(height: 74)
            // Here, and not among the filters: two of the four layouts have none.
            .overlay(alignment: .trailing) {
                if !onDiscover, words.isEmpty {
                    NavigationLink(value: CalendarRoute()) { Label("Calendar", systemImage: "calendar") }
                        .buttonStyle(PillStyle())
                        .padding(.trailing, Theme.edge)
                }
            }
            .focusSection()
    }

    private var prompt: String {
        guard both else { return model.shows(.movie) ? "Search movies" : "Search TV shows" }
        switch filter.kind {
        case .all: return "Search movies and TV shows"
        case .movies: return "Search movies"
        case .series: return "Search TV shows"
        }
    }

    /// Which genre page is open, for its rows. Nil anywhere else, and with filters that the rows don't know.
    private var genreKey: String? {
        guard !steps.isEmpty, look == .bar, words.isEmpty, filter.years == nil, filter.group == nil, !filter.unseen, !store.stamp.isEmpty,
              let genre = filter.genre else { return nil }
        return "\(store.stamp)|\(genre.rawValue)|\(filter.kind.rawValue)"
    }

    /// New releases, trending and popular, above everything there is of the genre.
    @ViewBuilder private var genreRows: some View {
        if let key = genreKey {
            if let rows = model.lists.shelved[key] {
                ForEach(rows) { row in
                    Rail(title: row.name) {
                        ForEach(row.entries) { ListCard(entry: $0).focused($spot, equals: .title(shelf: row.id, id: $0.id)) }
                    }
                }
            } else {
                ShieldWait().frame(maxWidth: .infinity, minHeight: 200)
            }
        }
    }

    private func loadGenre() async {
        guard let key = genreKey, let genre = filter.genre else { return }
        let early = model.lists.shelved[key] == nil
        await model.lists.load(genre, filter.kind, key, model)
        // The rows come in above where the highlight is, so it goes up to them unless it has been moved.
        guard early, !Task.isCancelled, model.lists.shelved[key]?.isEmpty == false, !model.menuOpen else { return }
        if spot == nil || spot == answer.titles.first.map({ Spot.title(shelf: "", id: $0.id) }) || searching && text.isEmpty { enter(nil) }
    }

    /// First on every layout: going on is what most visits are for.
    @ViewBuilder private var continuing: some View {
        if steps.isEmpty, !points.isEmpty {
            Rail(title: "Continue watching") {
                ForEach(points) { ResumeCard(point: $0).focused($spot, equals: .resume($0.id)) }
            }
        }
    }

    private static let goingRow = "continue"

    /// The row the highlight is in, on the shelves.
    private var litRow: String? {
        switch spot {
        case .resume?: return Self.goingRow
        case .title(let shelf, _)?: return shelf
        default: return nil
        }
    }

    /// The highlighted title over the whole screen, and below it one row at a time. Its picture is behind the page, see HeroBackdrop.
    private var shelves: some View {
        VStack(alignment: .leading, spacing: 0) {
            HeroFacts(title: about, point: litPoint, glance: about.flatMap { model.glance($0) }, detail: known?.detail, extra: known?.extra)
                .frame(height: 344, alignment: .topLeading)
                .padding(.leading, inset)
                .padding(.top, 112)
            ScrollViewReader { scroll in
                ScrollView(showsIndicators: false) {
                    LazyVStack(alignment: .leading, spacing: 46) {
                        continuing.id(Self.goingRow)
                        if !saved.isEmpty { rail("saved", "Saved to watch", saved).id("saved") }
                        ForEach(answer.shelves) { shelf in
                            rail(shelf.id, shelf.name, shelf.titles) { go(to: .bar, shelf.name, shelf.filter) }
                        }
                        waiting(answer.shelves.isEmpty)
                    }
                }
                .contentMargins(.top, 20, for: .scrollContent)
                .contentMargins(.bottom, 80, for: .scrollContent)
                // The highlight alone only brings the posters into view. The row it lands on comes to the top whole, with its name.
                .onChange(of: litRow) { _, row in
                    guard let row else { return }
                    // After the highlight's own scrolling has started, which would otherwise win.
                    Task { withAnimation(moves ? .easeOut(duration: 0.25) : nil) { scroll.scrollTo(row, anchor: .top) } }
                }
            }
            // The row above fades out: a hard edge would cut through the picture.
            .mask {
                VStack(spacing: 0) {
                    LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: 18)
                    Color.black
                }
            }
        }
    }

    /// Discover's first page.
    private var discovery: some View {
        ScrollView(showsIndicators: false) {
            LazyVStack(alignment: .leading, spacing: 46) {
                if !picks.isEmpty { Spotlight(picks: picks, scene: $scene, focus: $leading) }
                if !answer.tiles.isEmpty {
                    Rail(title: "Browse by genre") {
                        ForEach(Array(answer.tiles.enumerated()), id: \.element.id) { turn, tile in
                            Button { go(to: .bar, tile.name, tile.filter) } label: { Text(tile.name) }
                                .buttonStyle(TitleTileStyle(arts: tile.arts, turn: turn, count: answer.tiles.count))
                                .frame(width: 330)
                                .focused($spot, equals: .tile(tile.id))
                        }
                    }
                }
                ForEach(model.lists.rows) { ListRail(row: $0) }
                ForEach(answer.shelves) { shelf in
                    rail(shelf.id, shelf.name, shelf.titles) { go(to: .bar, shelf.name, shelf.filter) }
                }
                waiting(answer.shelves.isEmpty)
            }
            .padding(.top, 60)
            .padding(.bottom, 80)
        }
        .onScrollGeometryChange(for: Bool.self) { $0.contentOffset.y > 260 } action: { _, now in lower = now }
        .mask {
            VStack(spacing: 0) {
                LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: 18)
                Color.black
            }
        }
    }

    private func rail(_ id: String, _ name: String, _ titles: [Title], all: (() -> Void)? = nil) -> some View {
        Rail(title: name, viewAll: all) {
            ForEach(titles) { PosterLink(title: $0).focused($spot, equals: .title(shelf: id, id: $0.id)) }
        }
    }

    private var side: some View {
        HStack(alignment: .top, spacing: 20) {
            panel
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 44) {
                    continuing.environment(\.pageInset, 24)
                    grid(5, spacing: 20).padding(.leading, 24)
                }
                .padding(.top, 20)
                .padding(.bottom, 100)
            }
            .focusSection()
        }
        .padding(.top, 30)
        .padding(.leading, inset)
    }

    private var panel: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 5) {
                controls(rows: true)
                PanelHeading(text: "Genre")
                genreRow("All", nil)
                ForEach(genres, id: \.self) { genreRow($0.name, $0) }
            }
            .padding(18)
        }
        .frame(width: 396)
        .clipShape(RoundedRectangle(cornerRadius: Theme.panelRadius, style: .continuous))
        .solidPanel()
        .padding(.bottom, 24)
        .focusSection()
    }

    private func genreRow(_ name: String, _ genre: Genre?) -> some View {
        Button { filter.genre = genre } label: {
            HStack {
                Text(name).font(.system(size: 27, weight: .semibold)).lineLimit(1)
                Spacer(minLength: 0)
                if let genre { Text("\(answer.genres[genre] ?? 0)").font(.system(size: 23, weight: .medium)).opacity(0.65) }
            }
        }
        .buttonStyle(RowStyle(selected: filter.genre == genre))
    }

    private var bar: some View {
        HStack(spacing: 14) {
            controls(rows: false)
            TitleMenu(name: "Genre", value: filter.genre?.name ?? "All", row: false, options: choices("All", genres.map { ("\($0.name) (\(answer.genres[$0] ?? 0))", $0) }), now: filter.genre) { filter.genre = $0 }
            Spacer(minLength: 0)
        }
        .padding(.leading, inset)
        .padding(.trailing, Theme.edge)
        .focusSection()
    }

    /// The genres there are, the fullest first, and the picked one even when nothing fits it any more.
    private var genres: [Genre] {
        Genre.allCases.filter { answer.genres[$0] != nil || $0 == filter.genre }.sorted { answer.genres[$0, default: 0] > answer.genres[$1, default: 0] }
    }

    /// Sorting and the other filters, as a row of buttons or as rows of the panel.
    @ViewBuilder private func controls(rows: Bool) -> some View {
        let year = Calendar.current.component(.year, from: Date())
        if both { TitleMenu(name: "Show", value: filter.kind.name, row: rows, options: TitleKind.allCases.map { ($0.name, $0) }, now: filter.kind) { pick($0) } }
        TitleMenu(name: "Sort", value: filter.sort.name, row: rows, options: TitleSort.allCases.filter { $0 != .listed || model.jellyfin != nil }.map { ($0.name, $0) }, now: filter.sort) { filter.sort = $0 }
        TitleMenu(name: "Year", value: filter.years?.name ?? "Any", row: rows, options: choices("Any", YearSpan.choices(now: year).map { ($0.name, $0) }), now: filter.years) { filter.years = $0 }
        TitleMenu(name: "Category", value: store.groups.first { $0.id == filter.group }?.name ?? "All", row: rows,
                  options: choices("All", store.groups.filter { filter.kind == .all || $0.series == (filter.kind == .series) }.map { ($0.name, $0.id) }), now: filter.group) { filter.group = $0 }
        TitleSwitch(name: "Not watched", on: filter.unseen, row: rows) { filter.unseen.toggle() }
    }

    private func choices<Value>(_ everything: String, _ list: [(String, Value)]) -> [(String, Value?)] {
        let first: [(String, Value?)] = [(everything, nil)]
        return first + list.map { ($0.0, $0.1) }
    }

    private func grid(_ across: Int, spacing: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(232), spacing: spacing, alignment: .top), count: across), alignment: .leading, spacing: 50) {
                ForEach(answer.titles.prefix(most)) { title in
                    PosterLink(title: title)
                        .focused($spot, equals: .title(shelf: "", id: title.id))
                        .onAppear { if most < answer.titles.count, title.id == answer.titles[most - across * 3].id { most += Self.batch } }
                }
            }
            .focusSection()
            // A genre page whose rows have titles isn't empty, whatever the grid has.
            waiting(answer.titles.isEmpty && (genreKey.map { model.lists.shelved[$0]?.isEmpty == true } ?? true))
        }
    }

    @ViewBuilder private var tiles: some View {
        HStack(spacing: 6) { ForEach(Tab.allCases, id: \.self) { one in chip(one == .playlist && model.jellyfin != nil ? "Your libraries" : one.rawValue, tab == one) { tab = one } } }
            .padding(.leading, inset)
            .focusSection()
        let list = tab == .genres ? answer.tiles : tab == .years ? answer.years : answer.groups
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 24), count: 4), spacing: 24) {
            ForEach(Array(list.enumerated()), id: \.element.id) { turn, tile in
                Button { go(to: .bar, tile.name, tile.filter) } label: { Text(tile.name) }
                    .buttonStyle(TitleTileStyle(arts: tile.arts, turn: turn, count: list.count))
                    .focused($spot, equals: .tile(tile.id))
            }
        }
        .padding(.leading, inset)
        .padding(.trailing, Theme.edge)
        .focusSection()
        waiting(list.isEmpty)
    }

    @ViewBuilder private var results: some View {
        // What was found a letter ago stays until there is something newer.
        let near = answer.query?.words.isEmpty == false ? answer.titles : []
        let found = near + beyond(near)
        let movies = found.filter { if case .movie = $0 { return true } else { return false } }
        let series = found.filter { if case .series = $0 { return true } else { return false } }
        if found.isEmpty, answer.query?.words != words || model.jellyfin != nil && far.words != words {
            ShieldWait().frame(maxWidth: .infinity, minHeight: 400)
        } else if found.isEmpty {
            Text("Nothing found for “\(words)”").font(.system(size: 30)).foregroundStyle(Theme.faint).padding(.leading, inset)
        } else {
            if !movies.isEmpty { rail("movies", "Movies", movies) }
            if !series.isEmpty { rail("series", "TV shows", series) }
        }
    }

    /// In place of what isn't there: still loading, not reachable, or nothing that fits.
    @ViewBuilder private func waiting(_ empty: Bool) -> some View {
        if empty {
            if let error = store.error {
                Notice(icon: "wifi.exclamationmark", title: "Movies & TV didn't load", message: error) { Task { await store.load(model) } }
            } else if store.stamp.isEmpty || store.loading || answer.query != query {
                ShieldWait().frame(maxWidth: .infinity, minHeight: 400)
            } else {
                Text(store.titles.isEmpty ? "Nothing here. Your \(model.jellyfin == nil ? "playlist" : "Jellyfin server") has none, or all of it is hidden in Settings" : "Nothing fits these filters")
                    .font(.system(size: 28)).foregroundStyle(Theme.faint).frame(maxWidth: .infinity, minHeight: 300)
            }
        }
    }

    private func chip(_ name: String, _ on: Bool, action: @escaping () -> Void) -> some View {
        Button(name, action: action).buttonStyle(ChipStyle(on: on)).accessibilityAddTraits(on ? .isSelected : [])
    }

    // MARK: What happens

    private func find() async {
        let asked = query
        guard !asked.stamp.isEmpty else { return }
        if !asked.words.isEmpty { try? await Task.sleep(for: .milliseconds(120)) }
        guard !Task.isCancelled else { return }
        let titles = store.titles, facts = store.facts, groups = store.groups, seen = asked.filter.unseen ? model.seenTitles : []
        let year = Calendar.current.component(.year, from: Date())
        let anime = store.anime.union(model.jelly.anime)
        let found = await Task.detached(priority: .userInitiated) { TitleAnswer.find(asked, titles, facts, groups, seen, anime: anime, now: year) }.value
        guard !Task.isCancelled else { return }
        most = Self.batch
        let early = answer.query == nil
        answer = found
        if lit == nil { light(first) }
        // While nothing was there yet, the hidden search field was all there was to highlight.
        if early, searching, text.isEmpty { settle(nil) }
    }

    /// What only the server found. The answer to fewer letters stays until the next one is there, as far as it still fits.
    private func beyond(_ near: [Title]) -> [Title] {
        guard !far.titles.isEmpty else { return [] }
        let ids = Set(near.map(\.id)), wanted = far.words == words ? [] : TitleWords.of(words)
        return far.titles.filter { title in
            guard !ids.contains(title.id), filter.kind == .all || (title.playable.kind == .series) == (filter.kind == .series) else { return false }
            guard !wanted.isEmpty else { return true }
            let plain = TitleWords.plain(title.name)
            return wanted.allSatisfy { plain.contains($0) }
        }
    }

    private func searchServer() async {
        let asked = words
        guard !asked.isEmpty, model.jellyfin != nil else { far = Far(); return }
        // Not for every letter.
        try? await Task.sleep(for: .milliseconds(350))
        guard !Task.isCancelled else { return }
        let found = await model.searchTitles(asked)
        guard !Task.isCancelled else { return }
        far = Far(words: asked, titles: found)
    }

    /// The titles come from somewhere else now, so nothing that was picked or found here still means anything.
    private func startAgain() {
        model.rearrange()
        steps = []
        filter = TitleFilter()
        answer = TitleAnswer()
        lit = nil
        last = nil
        more = Known()
    }

    private func pick(_ kind: TitleKind) {
        filter.kind = kind
        // Movies and shows have categories of their own.
        filter.group = nil
    }

    private func go(to look: TitleLook, _ name: String, _ next: TitleFilter) {
        model.rearrange()
        steps.append(Step(look: look, name: name, filter: filter, spot: spot))
        filter = next
        settle(nil)
    }

    private func stepBack() {
        if !text.isEmpty {
            model.rearrange()
            text = ""
            settle(nil)
        } else if let step = steps.popLast() {
            model.rearrange()
            filter = step.filter
            settle(step.spot)
        }
    }

    /// Puts the highlight on `wanted`, or where the page starts.
    private func enter(_ wanted: Spot?) {
        if let wanted { spot = wanted } else if onDiscover, words.isEmpty, !picks.isEmpty { leading = true } else if let first { spot = first }
    }

    /// Where the highlight starts out.
    private var first: Spot? {
        if !words.isEmpty { return nil }
        if steps.isEmpty, !discover, let point = points.first { return .resume(point.id) }
        switch look {
        case .shelves:
            if !discover, let one = saved.first { return .title(shelf: "saved", id: one.id) }
            return answer.shelves.first.flatMap { shelf in shelf.titles.first.map { Spot.title(shelf: shelf.id, id: $0.id) } }
        case .bar, .side:
            if let row = genreKey.flatMap({ model.lists.shelved[$0]?.first }), let one = row.entries.first { return .title(shelf: row.id, id: one.id) }
            return answer.titles.first.map { Spot.title(shelf: "", id: $0.id) }
        case .tiles: return (tab == .genres ? answer.tiles : tab == .years ? answer.years : answer.groups).first.map { Spot.tile($0.id) }
        }
    }

    /// Another layout is on its way, and has to be on screen before anything in it can be highlighted.
    private func settle(_ wanted: Spot?) {
        Task {
            for (turn, wait) in [80, 200, 300, 400].enumerated() {
                try? await Task.sleep(for: .milliseconds(wait))
                guard !model.menuOpen, turn < 2 || spot == nil && !leading else { return }
                enter(wanted)
            }
        }
    }

    // MARK: The highlighted title

    private var onShelves: Bool { look == .shelves && words.isEmpty && !discover }
    private var litPoint: ResumePoint? { if case .point(let one)? = lit { return one } else { return nil } }
    private var art: String? { about?.art ?? litPoint?.item.art }

    /// What the hero is about: the title itself, or the one that an episode belongs to.
    private var about: Title? {
        switch lit {
        case .title(let one)?: return one
        case .point(let point)?:
            guard point.item.kind == .episode else { return Title(point.item) }
            guard let id = point.item.series else { return nil }
            var series = Series(id: id, title: point.item.title, art: point.item.art, source: point.item.source)
            series.remote = point.item.show
            return .series(series)
        case nil: return nil
        }
    }

    private var known: Known? { more.id != nil && more.id == lit?.id ? more : nil }
    private var wide: String? { about.flatMap { model.glance($0) }?.backdrop ?? known?.detail?.backdrop ?? known?.extra?.backdrop }

    /// Asks for the rest once the highlight stays somewhere. Going past a row of posters asks for nothing: many providers answer slowly.
    private func learn() async {
        guard onShelves, let id = lit?.id, let title = about, more.id != id else { return }
        // A Jellyfin server has sent nearly all of it with the list. Only what is in the file is missing.
        let film: Bool
        if case .movie = title { film = true } else { film = false }
        guard title.remote == nil || model.glance(title) == nil || film && !model.titlesByGroup else { return }
        try? await Task.sleep(for: .milliseconds(450))
        guard !Task.isCancelled else { return }
        let detail = try? await model.detail(title)
        guard !Task.isCancelled else { return }
        more = Known(id: id, detail: detail)
        try? await Task.sleep(for: .milliseconds(450))
        guard !Task.isCancelled, let extra = await model.extra(title, detail), !Task.isCancelled else { return }
        more = Known(id: id, detail: detail, extra: extra)
    }

    /// Keeps the last one while the highlight is up in the header.
    private func light(_ spot: Spot?) {
        guard look == .shelves else { return }
        switch spot {
        case .resume(let id)?: if let point = points.first(where: { $0.id == id }) { lit = .point(point) }
        case .title(let shelf, let id)?:
            let list = shelf == "saved" ? saved : answer.shelves.first { $0.id == shelf }?.titles ?? []
            if let one = list.first(where: { $0.id == id }) { lit = .title(one) }
        default: break
        }
    }
}

/// Name, facts and plot of the highlighted title. What the list says is there at once, the rest follows.
struct HeroFacts: View {
    let title: Title?
    let point: ResumePoint?
    let glance: TitleGlance?
    let detail: TitleDetail?
    let extra: TitleExtra?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let logo = glance?.logo ?? extra?.logo {
                Art(url: logo, maxPixel: 900, fit: true, anchor: .leading) { name }
                    .frame(width: 560, height: 124)
                    .accessibilityLabel(title?.name ?? "")
            } else {
                name.frame(height: 124, alignment: .leading)
            }
            HStack(spacing: 18) {
                if let point {
                    Facts(items: [point.item.subtitle, point.seconds == 0 ? "Next episode" : "\(max(1, (point.duration - point.seconds) / 60)) minutes left"])
                } else {
                    Facts(items: [rating, year, length, genre])
                }
                ForEach(badges, id: \.self) { badge in
                    Text(badge).font(.system(size: 20, weight: .bold)).fixedSize().padding(.horizontal, 11).padding(.vertical, 4)
                        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Color.white.opacity(0.45), lineWidth: 1.5))
                }
            }
            if let plot = glance?.plot ?? detail?.plot ?? extra?.plot {
                Text(plot).font(.system(size: 26)).foregroundStyle(.white.opacity(0.85)).lineLimit(3)
            }
        }
        .frame(width: 960, alignment: .leading)
        .shadow(color: .black.opacity(0.6), radius: 12, y: 2)
    }

    private var name: some View {
        Text(title?.name ?? point?.item.title ?? "").font(.system(size: 60, weight: .heavy)).lineLimit(2).minimumScaleFactor(0.6)
    }

    private var rating: String? { (title?.rating.flatMap(Double.init) ?? extra?.score).flatMap { $0 > 0 ? String(format: "★ %.1f", $0) : nil } }

    private var year: String? {
        switch title {
        case .movie(let one)?: return one.year.map(String.init) ?? detail?.year
        case .series(let one)?: return one.year.map(String.init) ?? detail?.year
        case nil: return nil
        }
    }

    private var length: String? {
        guard let minutes = glance?.minutes ?? extra?.minutes else { return detail?.duration }
        return minutes >= 60 ? "\(minutes / 60) h \(minutes % 60) min" : "\(minutes) min"
    }

    /// The first two: some titles come with ten.
    private var genre: String? {
        let own: String?
        switch title {
        case .movie(let one)?: own = one.genre
        case .series(let one)?: own = one.genre
        case nil: own = nil
        }
        return (own ?? detail?.genre).map { $0.split(separator: ",").prefix(2).map { $0.trimmingCharacters(in: .whitespaces) }.joined(separator: ", ") }
    }

    private var badges: [String] { [glance?.age ?? detail?.age ?? extra?.age].compactMap { $0 } + (detail?.badges ?? []) }
}

/// The highlighted title's picture over the whole screen, darker to the left and towards the rows. Without one, its poster lights the page.
/// The last picture stays until the next one is there, so the screen never goes black in between.
struct HeroBackdrop: View {
    let wide: String?
    let poster: String?
    @Environment(\.moves) private var moves
    @State private var shown: Shown?

    private struct Shown {
        let url: String
        let image: UIImage
        let soft: Bool
    }

    private struct Wish: Equatable { let wide: String?; let poster: String? }

    var body: some View {
        ZStack {
            if let shown {
                // The clear base takes the screen's size, so the picture can't push it around.
                Color.clear
                    .overlay {
                        Image(uiImage: shown.image).resizable().interpolation(.high).aspectRatio(contentMode: .fill)
                            .blur(radius: shown.soft ? 50 : 0, opaque: true)
                    }
                    .clipped()
                    .opacity(shown.soft ? 0.45 : 0.9)
                    .id(shown.url)
                    .transition(.opacity)
            }
            LinearGradient(stops: [.init(color: Theme.canvas.opacity(0.92), location: 0), .init(color: Theme.canvas.opacity(0.6), location: 0.36), .init(color: .clear, location: 0.72)],
                           startPoint: .leading, endPoint: .trailing)
            LinearGradient(stops: [.init(color: Theme.canvas.opacity(0.55), location: 0), .init(color: .clear, location: 0.2), .init(color: .clear, location: 0.36),
                                   .init(color: Theme.canvas.opacity(0.9), location: 0.68), .init(color: Theme.canvas, location: 1)],
                           startPoint: .top, endPoint: .bottom)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .task(id: Wish(wide: wide, poster: poster)) { await load() }
    }

    private func load() async {
        // Going past a row of posters loads nothing.
        try? await Task.sleep(for: .milliseconds(180))
        guard !Task.isCancelled else { return }
        if let wide, let image = await ArtLoader.shared.load(wide, 1920) {
            show(Shown(url: wide, image: image, soft: false))
        } else if !Task.isCancelled, let poster, let image = await ArtLoader.shared.load(poster, 48) {
            show(Shown(url: poster, image: image, soft: true))
        } else {
            show(nil)
        }
    }

    private func show(_ next: Shown?) {
        guard !Task.isCancelled, next?.url != shown?.url else { return }
        withAnimation(moves ? Animation.easeInOut(duration: 0.45) : nil) { shown = next }
    }
}

/// A choice of the page. The one that counts is a little lighter.
private struct ChipStyle: ButtonStyle {
    let on: Bool

    func makeBody(configuration: Configuration) -> some View { Chip(configuration: configuration, on: on) }

    private struct Chip: View {
        let configuration: Configuration
        let on: Bool
        @Environment(\.isFocused) private var focused

        var body: some View {
            configuration.label
                .font(.system(size: 26, weight: .semibold))
                .lineLimit(1)
                .foregroundStyle(Theme.filled(focused) ? Theme.onAccent : Color.white)
                .padding(.horizontal, 26)
                .frame(height: 58)
                .background(Theme.filled(focused) ? Theme.accent : Color.white.opacity(on ? 0.17 : 0), in: Theme.chip)
                .rainbow(focused, Theme.chip)
                .animation(Theme.spring, value: focused)
        }
    }
}

/// A filter that opens its choices, as a button in the bar or as a row of the panel.
private struct TitleMenu<Value: Hashable>: View {
    let name: String
    let value: String
    let row: Bool
    let options: [(String, Value)]
    let now: Value
    let pick: (Value) -> Void

    var body: some View {
        if row { menu.buttonStyle(RowStyle()) } else { menu.buttonStyle(PillStyle()) }
    }

    private var menu: some View {
        Menu {
            ForEach(options.indices, id: \.self) { i in
                Button { pick(options[i].1) } label: {
                    if options[i].1 == now { Label(options[i].0, systemImage: "checkmark") } else { Text(options[i].0) }
                }
            }
        } label: {
            HStack(spacing: 14) {
                Text(name).font(.system(size: 27, weight: .semibold)).opacity(row ? 1 : 0.65)
                if row { Spacer(minLength: 0) }
                Text(value.count > 26 ? "\(value.prefix(25))…" : value).font(.system(size: row ? 25 : 27, weight: .semibold)).opacity(row ? 0.72 : 1).lineLimit(1)
                if !row { Image(systemName: "chevron.down").font(.system(size: 20, weight: .bold)) }
            }
        }
        .menuStyle(.button)
        .accessibilityLabel("\(name): \(value)")
    }
}

private struct TitleSwitch: View {
    let name: String
    let on: Bool
    let row: Bool
    let action: () -> Void

    var body: some View {
        if row { button.buttonStyle(RowStyle()) } else { button.buttonStyle(PillStyle(primary: on)) }
    }

    private var button: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Text(name).font(.system(size: 27, weight: .semibold))
                if row { Spacer(minLength: 0); Text(on ? "On" : "Off").font(.system(size: 25, weight: .semibold)).opacity(0.72) }
                if !row, on { Image(systemName: "checkmark").font(.system(size: 22, weight: .bold)) }
            }
        }
        .accessibilityLabel("\(name), \(on ? "on" : "off")")
    }
}

/// A genre, a year or a category, filled by a poster from it.
private struct TitleTileStyle: ButtonStyle {
    let arts: [String]
    /// Its place among the tiles and how many there are: they change their posters in turn.
    let turn: Int
    let count: Int

    func makeBody(configuration: Configuration) -> some View { Tile(configuration: configuration, arts: arts, turn: turn, count: count) }

    private struct Tile: View {
        let configuration: Configuration
        let arts: [String]
        let turn: Int
        let count: Int
        @Environment(\.isFocused) private var focused
        @Environment(\.moves) private var moves
        @State private var shown = 0

        var body: some View {
            let shape = RoundedRectangle(cornerRadius: 34, style: .continuous), filled = Theme.filled(focused)
            let art = arts.isEmpty ? nil : arts[shown % arts.count]
            configuration.label
                .font(.system(size: 30, weight: .bold))
                .lineLimit(3)
                .foregroundStyle(Color.white)
                .shadow(color: .black.opacity(0.7), radius: 6, y: 2)
                .padding(26)
                .frame(maxWidth: .infinity, alignment: .bottomLeading)
                .frame(height: 196, alignment: .bottomLeading)
                .background {
                    ZStack {
                        if let art {
                            Art(url: art, maxPixel: 600) { Color(white: 0.16) }.id(art).transition(.opacity)
                            LinearGradient(stops: [.init(color: .clear, location: 0.3), .init(color: .black.opacity(0.85), location: 1)], startPoint: .top, endPoint: .bottom)
                        }
                    }
                    .animation(moves ? .easeInOut(duration: 0.9) : nil, value: shown)
                }
                .background(Color(white: focused ? 0.14 : 0.086))
                .clipShape(shape)
                .overlay(shape.strokeBorder(Theme.hairline, lineWidth: 1).opacity(filled ? 0 : 1))
                // The poster covers the tile, so an accent that fills goes around it here.
                .overlay(shape.strokeBorder(Theme.accent, lineWidth: 6).opacity(filled ? 1 : 0))
                .rainbow(focused, shape)
                .scaleEffect(configuration.isPressed ? 0.98 : focused ? 1.045 : 1)
                .shadow(color: .black.opacity(focused ? 0.5 : 0), radius: 24, y: 14)
                .animation(Theme.lift, value: focused)
                .task(id: arts) { await turnOver() }
        }

        /// One tile at a time, so that a row never changes all at once.
        private func turnOver() async {
            guard arts.count > 1 else { return }
            let apart = 3.0, round = max(15, Double(count) * apart)
            try? await Task.sleep(for: .seconds(8 + Double(turn) * apart))
            var next = shown
            while !Task.isCancelled {
                next = (next + 1) % arts.count
                // Fetched before it takes over, or the tile would be blank for a moment.
                let ready = await ArtLoader.shared.load(arts[next], 600) != nil
                if ready, !Task.isCancelled { shown = next }
                try? await Task.sleep(for: .seconds(round))
            }
        }
    }
}

// MARK: Settings

/// The four layouts. The one with the highlight is drawn beside them.
struct LayoutRows: View {
    @Binding var shown: TitleLook?
    @Environment(AppModel.self) private var model
    @FocusState private var focus: TitleLook?

    var body: some View {
        PanelHeading(text: "Layout of Movies & TV")
        ForEach(TitleLook.allCases, id: \.self) { one in
            PanelRow(title: one.name, note: one.note, icon: radio(model.preferences.titleLook == one)) { model.setPreferences { $0.titleLook = one } }
                .focused($focus, equals: one)
        }
        .onChange(of: focus) { _, now in if let now { shown = now } }
        Text("The search field and Continue watching are at the top of each.")
            .font(.system(size: 22)).foregroundStyle(Theme.faint).padding(.horizontal, 34).padding(.top, 10)
    }
}

/// A small copy of the page in the highlighted layout.
struct LayoutStage: View {
    let look: TitleLook
    @Environment(\.moves) private var moves

    private static let colors = [Color(red: 0.55, green: 0.29, blue: 0.20), Color(red: 0.25, green: 0.22, blue: 0.45), Color(red: 0.72, green: 0.42, blue: 0.24), Color(red: 0.42, green: 0.12, blue: 0.10),
                                 Color(red: 0.25, green: 0.47, blue: 0.54), Color(red: 0.62, green: 0.53, blue: 0.36), Color(red: 0.12, green: 0.36, blue: 0.35), Color(red: 0.33, green: 0.22, blue: 0.30)]

    var body: some View {
        ZStack(alignment: .topLeading) {
            Theme.canvas
            if look == .shelves {
                LinearGradient(colors: [.clear, Self.colors[0]], startPoint: .leading, endPoint: .trailing)
                    .mask(LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom)).frame(width: 400, height: 210).frame(maxWidth: .infinity, alignment: .trailing)
            }
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 10) {
                    RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.white.opacity(0.14)).frame(width: 210, height: 26)
                    ForEach(0..<3, id: \.self) { i in RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.white.opacity(i == 0 ? 0.25 : 0.08)).frame(width: 60, height: 22) }
                }
                layout
            }
            .padding(24)
        }
        .id(look)
        .transition(.opacity)
        .frame(width: 640, height: 400)
        .clipShape(RoundedRectangle(cornerRadius: 40, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 40, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 2))
        .animation(moves ? Animation.easeOut(duration: 0.2) : nil, value: look)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    @ViewBuilder private var layout: some View {
        switch look {
        case .shelves:
            VStack(alignment: .leading, spacing: 8) { line(240, 20, 0.8); line(180, 9, 0.35); line(260, 9, 0.35) }
            going(128, 4)
            posters(7, 70, from: 0)
        case .bar:
            going(128, 4)
            HStack(spacing: 10) { ForEach(0..<4, id: \.self) { _ in RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.white.opacity(0.14)).frame(width: 88, height: 26) } }
            posters(7, 70, from: 0)
            posters(7, 70, from: 3)
        case .side:
            HStack(alignment: .top, spacing: 16) {
                VStack(alignment: .leading, spacing: 9) {
                    ForEach(0..<9, id: \.self) { i in
                        RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.white.opacity(i == 3 ? 0.85 : 0.1)).frame(width: 126, height: 24)
                    }
                }
                .padding(10)
                .background(Color(white: 0.086), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                VStack(alignment: .leading, spacing: 16) {
                    going(128, 3)
                    posters(5, 72, from: 0)
                    posters(5, 72, from: 3)
                }
            }
        case .tiles:
            going(128, 4)
            VStack(spacing: 10) {
                ForEach(0..<4, id: \.self) { row in
                    HStack(spacing: 10) {
                        ForEach(0..<4, id: \.self) { i in
                            RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color(white: row == 0 && i == 0 ? 0.9 : 0.12))
                                .overlay(alignment: .bottomTrailing) { RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Self.colors[(row * 3 + i) % 8]).frame(width: 34, height: 48).rotationEffect(.degrees(7)).offset(x: -10, y: 10) }
                                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                                .frame(height: 64)
                        }
                    }
                }
            }
        }
    }

    private func line(_ width: CGFloat, _ height: CGFloat, _ light: Double) -> some View { Capsule().fill(Color.white.opacity(light)).frame(width: width, height: height) }

    /// Continue watching: wide cards with how far each has got.
    private func going(_ width: CGFloat, _ count: Int) -> some View {
        HStack(spacing: 12) {
            ForEach(0..<count, id: \.self) { i in
                RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Self.colors[(i + 4) % 8]).frame(width: width, height: 72)
                    .overlay(alignment: .bottomLeading) { Capsule().fill(Color.white).frame(width: width * [0.6, 0.3, 0.7, 0.45][i % 4], height: 4).padding(8) }
            }
        }
        .fixedSize()
    }

    private func posters(_ count: Int, _ width: CGFloat, from first: Int) -> some View {
        HStack(spacing: 12) {
            ForEach(0..<count, id: \.self) { i in RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Self.colors[(i + first) % 8]).frame(width: width, height: width * 1.5) }
        }
        .fixedSize()
    }
}
