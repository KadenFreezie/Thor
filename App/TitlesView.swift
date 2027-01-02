import SwiftUI

/// Movies and TV shows together: a search field, the same big picture as Home, and rows below it.
/// A genre opens a page with a filter bar and a grid.
struct TitlesView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.pageInset) private var inset
    @State private var text = ""
    @State private var filter = TitleFilter()
    @State private var answer = TitleAnswer()
    /// The last answer for the page's own rows. They stay behind a genre or a search, so that Back finds them as they were left.
    @State private var found = TitleAnswer()
    @State private var round = 0
    /// The rows from lists that are on the page, see takeLists.
    @State private var listed: [ListStore.Row] = []
    /// Pages opened from this one, such as a genre. Back leaves them one by one.
    @State private var steps: [Step] = []
    /// How much of the grid there is so far. It grows as the end comes near.
    @State private var most = Self.batch
    /// Kept apart, as on Home: a new picture must not draw the whole page again while it scrolls.
    @State private var behind = HomeView.Behind()
    /// The big picture's first button.
    @FocusState private var leading: Bool
    /// What a Jellyfin server found, and for which words.
    @State private var far = Far()
    @FocusState private var spot: Spot?
    /// The search field has the highlight, which is what brings it into sight.
    @FocusState private var searching: Bool
    /// Where the highlight was before it went to the menu.
    @State private var last: Spot?
    /// Where it was last among the page's own rows.
    @State private var home: Spot?

    private static let batch = 180

    private struct Step {
        let look: TitleLook
        let name: String
        /// How the page was that it was opened from.
        let filter: TitleFilter
        let spot: Spot?
    }

    enum Spot: Hashable {
        case resume(String)
        case title(shelf: String, id: String)
        case tile(String)
    }

    private struct Far { var words = ""; var titles: [Title] = [] }

    private var store: TitleStore { model.titleStore }
    private var look: TitleLook { steps.last?.look ?? .shelves }
    private var page: Page { .movies }
    private var both: Bool { model.shows(.movie) && model.shows(.series) }
    private var words: String { let typed = text.trimmingCharacters(in: .whitespaces); return typed.count >= 2 ? typed : "" }
    private var query: TitleQuery { TitleQuery(stamp: store.stamp, look: look, filter: filter, words: words, seen: filter.unseen ? model.seenTitles.count : 0, byGroup: model.titlesByGroup) }

    /// What the page's own rows go by, also while a genre with filters of its own is open over them.
    private var base: TitleFilter { steps.first?.filter ?? filter }

    private var points: [ResumePoint] {
        model.resumePoints.filter { point in
            guard model.shows(point.item.kind), !point.item.isRecording, point.item.past == nil else { return false }
            return base.kind == .all || (point.item.kind == .episode) == (base.kind == .series)
        }
    }

    private var saved: [Title] {
        model.favourites.filter { model.shows($0.kind) && (base.kind == .all || ($0.kind == .series) == (base.kind == .series)) }.compactMap(Title.init)
    }

    var body: some View {
        ZStack {
            Theme.canvas.ignoresSafeArea()
            if onShelves { HomeView.Backdrop(behind: behind, picks: !picks.isEmpty) }
            layout
                .ignoresSafeArea()
                .besideMenu()
                // The last card keeps its picture while the highlight is on something without one.
                .environment(\.light, { stage, on in if on { behind.lit = stage } })
                .onChange(of: model.lists.rows, initial: true) { _, _ in takeLists() }
        }
        .task(id: "\(model.generation)|\(model.listRound)|\(model.titleSource)|\(model.shows(.movie))|\(model.shows(.series))") { await store.load(model) }
        .task(id: query) { await find() }
        .task(id: genreKey) { await loadGenre() }
        .task(id: model.lists.stamp(model)) { await model.lists.keepFresh(model) }
        .task(id: "\(model.titleSource)|\(words)") { await searchServer() }
        .onChange(of: store.source) { old, _ in if !old.isEmpty { startAgain() } }
        .onChange(of: spot) { _, now in
            if let now { last = now; if onShelves { home = now } }
            takeLists()
        }
        // On the big picture the page has no card to come back to.
        .onChange(of: leading) { _, on in if on { last = nil; home = nil } }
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
            ZStack(alignment: .topLeading) {
                shelves
                    .opacity(onShelves ? 1 : 0)
                    .disabled(!onShelves)
                    .accessibilityHidden(!onShelves)
                if !words.isEmpty {
                    scrolling { results }
                } else if look != .shelves {
                    scrolling { genreRows; bar; grid(6, spacing: 45).padding(.leading, inset) }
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
            // Here, and not among the filters: the page's own rows have none.
            .overlay(alignment: .trailing) {
                if words.isEmpty {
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
        guard early, !Task.isCancelled, model.lists.shelved[key]?.isEmpty == false, !model.menuOpen, model.drawer == nil else { return }
        if spot == nil || spot == answer.titles.first.map({ Spot.title(shelf: "", id: $0.id) }) || searching && text.isEmpty { enter(nil) }
    }

    /// The big picture and the rows, which scroll under it as on Home. Its picture is behind the page, see HomeView.Backdrop.
    private var shelves: some View {
        TitleRows(points: points, saved: saved, listed: listed, found: found, round: round, foot: foot(found.shelves.isEmpty), picks: picks, behind: behind, lead: $leading, spot: $spot,
                  open: { name, next in go(to: .bar, name, next) }, retry: { retry() })
            .equatable()
    }

    /// A title from each row in turn, as on Home.
    private var picks: [Spotlight.Pick] {
        Spotlight.mix(found.shelves.map { Spotlight.Row(name: $0.name, titles: $0.titles) }, most: 8, model)
    }

    /// The big picture has the highlight first, and comes back to it, as on Home.
    private var heroFirst: Bool { steps.isEmpty && look == .shelves && words.isEmpty && !picks.isEmpty }

    private func rail(_ id: String, _ name: String, _ titles: [Title]) -> some View {
        Rail(title: name) {
            ForEach(titles) { PosterLink(title: $0).focused($spot, equals: .title(shelf: id, id: $0.id)) }
        }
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
            TitleFoot(what: foot(answer.titles.isEmpty && (genreKey.map { model.lists.shelved[$0]?.isEmpty == true } ?? true)), retry: { retry() })
        }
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

    /// What stands where there is nothing to show.
    private func foot(_ empty: Bool) -> TitleFoot.What {
        guard empty else { return .nothing }
        if let error = store.error { return .failed(error) }
        if store.stamp.isEmpty || store.loading || answer.query != query { return .loading }
        guard store.titles.isEmpty else { return .words("Nothing fits these filters") }
        return .words("Nothing here. Your \(model.jellyfin == nil ? "playlist" : "Jellyfin server") has none, or all of it is hidden in Settings")
    }

    private func retry() { Task { await store.load(model) } }

    // MARK: What happens

    private func find() async {
        let asked = query
        guard !asked.stamp.isEmpty else { return }
        if !asked.words.isEmpty { try? await Task.sleep(for: .milliseconds(120)) }
        guard !Task.isCancelled else { return }
        let titles = store.titles, facts = store.facts, groups = store.groups, seen = asked.filter.unseen ? model.seenTitles : []
        let year = Calendar.current.component(.year, from: Date())
        let anime = store.anime.union(model.jelly.anime)
        let new = await Task.detached(priority: .userInitiated) { TitleAnswer.find(asked, titles, facts, groups, seen, anime: anime, now: year) }.value
        guard !Task.isCancelled else { return }
        most = Self.batch
        let early = answer.query == nil
        answer = new
        if asked.look == .shelves, asked.words.isEmpty {
            found = new
            round += 1
        }
        // While nothing was there yet, the hidden search field and the Calendar were all there was to highlight.
        if early, spot == nil, text.isEmpty { settle(nil) }
    }

    /// Rows from lists often come a little later than the rest, and stand above it. They wait while the highlight is further down, or they
    /// would push it off the screen.
    private func takeLists() {
        let new = model.lists.rows
        guard new != listed else { return }
        let start = first
        if onShelves, !new.isEmpty, new.map(\.id) != listed.map(\.id), let now = spot, now != start, case .title(let shelf, _) = now,
           found.shelves.contains(where: { $0.id == shelf }) { return }
        let atStart = spot != nil && spot == start
        listed = new
        // Nobody has moved the highlight yet, so it goes up to where the page now starts.
        if atStart, first != start { settle(nil) }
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
        found = TitleAnswer()
        round += 1
        listed = model.lists.rows
        last = nil
        home = nil
    }

    private func pick(_ kind: TitleKind) {
        filter.kind = kind
        // Movies and shows have categories of their own.
        filter.group = nil
    }

    private func go(to look: TitleLook, _ name: String, _ next: TitleFilter) {
        model.rearrange()
        // View all has no name of its own. The title it was reached from is right beside it.
        steps.append(Step(look: look, name: name, filter: filter, spot: spot ?? home))
        filter = next
        settle(nil)
    }

    private func stepBack() {
        if !text.isEmpty {
            model.rearrange()
            text = ""
            // The rows are as they were left, and the first card of a row may be far off.
            settle(steps.isEmpty ? home : nil)
        } else if let step = steps.popLast() {
            model.rearrange()
            filter = step.filter
            settle(step.spot)
        }
    }

    /// Puts the highlight on `wanted`, or where the page starts.
    private func enter(_ wanted: Spot?) {
        if let wanted { spot = wanted } else if heroFirst { leading = true } else if let first { spot = first }
    }

    /// Where the highlight starts out.
    private var first: Spot? {
        if !words.isEmpty || heroFirst { return nil }
        if steps.isEmpty, let point = points.first { return .resume(point.id) }
        switch look {
        case .shelves:
            if let one = saved.first { return .title(shelf: "saved", id: one.id) }
            if let row = listed.first, let one = row.entries.first { return .title(shelf: row.id, id: one.id) }
            return found.shelves.first.flatMap { shelf in shelf.titles.first.map { Spot.title(shelf: shelf.id, id: $0.id) } }
        default:
            if let row = genreKey.flatMap({ model.lists.shelved[$0]?.first }), let one = row.entries.first { return .title(shelf: row.id, id: one.id) }
            return answer.titles.first.map { Spot.title(shelf: "", id: $0.id) }
        }
    }

    /// Another layout is on its way, and has to be on screen before anything in it can be highlighted.
    private func settle(_ wanted: Spot?) {
        Task {
            for (turn, wait) in [80, 200, 300, 400].enumerated() {
                try? await Task.sleep(for: .milliseconds(wait))
                guard !model.menuOpen, model.drawer == nil, turn < 2 || spot == nil else { return }
                // What was wanted may be gone.
                enter(turn < 3 ? wanted : nil)
            }
        }
    }

    private var onShelves: Bool { look == .shelves && words.isEmpty }
}
