import SwiftUI

/// The rows from Trakt and from the viewer's own links, for Home and Discover. They are asked for again every few hours,
/// and the old ones stay until the new ones are there.
@MainActor @Observable
final class ListStore {
    enum Entry: Identifiable, Equatable {
        /// Something that can be played.
        case title(Title)
        /// Only known by name. The viewer's server is asked for it once it is clicked.
        case listed(ListedTitle)
        var id: String {
            switch self {
            case .title(let one): return one.id
            case .listed(let one): return "listed-" + one.id
            }
        }
    }

    struct Row: Identifiable, Equatable {
        let id: String
        let name: String
        let entries: [Entry]
        var titles: [Title] { entries.compactMap { if case .title(let one) = $0 { return one } else { return nil } } }
    }

    private struct Raw { let name: String; let titles: [ListedTitle]; let at: Date; var least = 4 }
    /// A Simkl watchlist as it was last read, so that it is asked for again only after a change.
    private struct Kept: Codable { let stamp: String; let titles: [ListedTitle] }

    private(set) var rows: [Row] = []
    /// A genre page's rows, by what it shows. Empty when nothing could be had.
    private(set) var shelved: [String: [Row]] = [:]
    /// Kept from one genre to the next: indexing a large library takes seconds.
    @ObservationIgnored private var index: (stamp: String, index: ListIndex)?
    /// Those in the rows that a list says are anime.
    private(set) var anime: Set<String> = []
    /// The lists each profile made at Trakt.
    private(set) var mine: [String: [TraktList.Own]] = [:]
    @ObservationIgnored private var mineAt: [String: Date] = [:]
    /// By profile.
    private(set) var links: [String: [ListLink]] = Demo.isOn ? [:] : Vault.load([String: [ListLink]].self, "lists") ?? [:]
    /// The title being looked for on the server, and those it doesn't have.
    private(set) var seeking: String?
    private(set) var missing: Set<String> = []
    /// Whose rows these are.
    @ObservationIgnored private var owner = ""
    @ObservationIgnored private var raw: [String: Raw] = [:]
    /// Keeps nothing on disk: the addresses can hold keys.
    @ObservationIgnored private let web = URLSession(configuration: .ephemeral)

    private static let fresh: TimeInterval = 3 * 3600
    /// In a row. Fewer than `Raw.least` look like a mistake.
    private static let most = 30
    /// Of the viewer's own lists.
    private static let mostOwn = 10

    func links(for profile: String) -> [ListLink] { links[profile] ?? [] }

    // MARK: Links

    /// Nil when it worked, or what to tell the viewer.
    func add(_ typed: String, for profile: String) async -> String? {
        guard let address = ListLink.clean(typed), let page = ListLink.page(address) else { return "That isn't a link." }
        guard !links(for: profile).contains(where: { $0.address == address }) else { return "This link is there already." }
        guard let data = await get(URLRequest(url: page, timeoutInterval: 20)) else { return "Nothing answered there. Check the link and try again." }
        guard let link = ListLink.read(data, address: address) else { return "There are no lists behind this link." }
        guard !link.lists.isEmpty else { return "“\(link.name)” has no lists of movies or TV shows." }
        keep(links(for: profile) + [link], for: profile)
        return nil
    }

    func remove(_ link: ListLink, for profile: String) { keep(links(for: profile).filter { $0.id != link.id }, for: profile) }

    /// The profile is gone.
    func forget(_ profile: String) { keep([], for: profile) }

    private func keep(_ all: [ListLink], for profile: String) {
        links[profile] = all.isEmpty ? nil : all
        Vault.save(links.isEmpty ? nil : links, "lists")
    }

    // MARK: Rows

    /// What the rows depend on, for a page's task.
    func stamp(_ model: AppModel) -> String {
        "\(model.profile.id)|\(model.titleSource)|\(model.generation)|\(model.listRound)|\(model.shows(.movie))|\(model.shows(.series))|\(model.preferences.listsOff)|\(links(for: model.profile.id).map(\.id))|\(model.tracker.isOn(.trakt, model.profile.id))|\(model.tracker.isOn(.simkl, model.profile.id))"
    }

    func load(_ model: AppModel) async {
        guard model.showsTitles, !Demo.isOn else { rows = []; return }
        let wanted = stamp(model), profile = model.profile.id, off = Set(model.preferences.listsOff)
        if owner != "\(profile)|\(model.titleSource)" {
            // The old ones can't be opened any more, and may be somebody else's.
            owner = "\(profile)|\(model.titleSource)"
            missing = []
            if !rows.isEmpty { model.rearrange(); rows = [] }
        }
        var order: [String] = []
        for list in TraktList.allCases where !off.contains(list.key) && model.shows(list.isSeries ? .series : .movie) {
            guard !list.isOwn || model.tracker.isOn(.trakt, profile) else { continue }
            // One profile's watchlist is nobody else's.
            let key = list.isOwn ? "\(profile)|\(list.key)" : list.key
            order.append(key)
            await refresh(key, list.name) { [web] in
                guard let request = model.tracker.request(list, profile), let data = await Self.get(request, web) else { return nil }
                return TraktList.titles(data, series: list.isSeries)
            }
            // The viewer's own count however few they are.
            if list.isOwn { raw[key]?.least = 1 }
        }
        await own(model, profile, off, &order)
        await simkl(model, profile, off, &order)
        for old in links(for: profile) {
            var link = old
            // Someone may have added a list there since.
            if stale("link|" + link.id), let page = ListLink.page(link.address), let data = await get(URLRequest(url: page, timeoutInterval: 20)),
               let new = ListLink.read(data, address: link.address), !new.lists.isEmpty {
                raw["link|" + link.id] = Raw(name: new.name, titles: [], at: Date())
                if new != link {
                    link = new
                    keep(links(for: profile).map { $0.id == new.id ? new : $0 }, for: profile)
                }
            }
            for list in link.lists where !off.contains(link.key(list)) {
                guard !Task.isCancelled else { return }
                let key = link.key(list)
                order.append(key)
                await refresh(key, list.title(among: link.lists)) { [web] in
                    guard let page = link.page(of: list), let data = await Self.get(URLRequest(url: page, timeoutInterval: 25), web) else { return nil }
                    return ListLink.titles(data, type: list.type)
                }
            }
        }
        guard !Task.isCancelled else { return }
        await model.titleStore.load(model)
        guard !Task.isCancelled, wanted == stamp(model) else { return }
        // Without a list there is nothing to look up, and indexing a large library takes seconds.
        if order.allSatisfy({ raw[$0] == nil }) {
            if !anime.isEmpty { anime = [] }
            if !rows.isEmpty { rows = [] }
            return
        }
        let titles = model.titleStore.titles
        let names = titles.map { title -> (name: String, year: Int?, isSeries: Bool) in
            switch title {
            case .movie(let m): return (name: m.title, year: m.year, isSeries: false)
            case .series(let s): return (name: s.title, year: s.year, isSeries: true)
            }
        }
        // A server made of catalogs can look for anything. Everyone else sees only what they have.
        let looks = model.titlesByGroup, movies = model.shows(.movie), series = model.shows(.series)
        let lists = order.compactMap { key in raw[key].map { (key: key, name: $0.name, titles: $0.titles, least: $0.least) } }
        let most = Self.most, drawn = model.titleStore.anime.union(model.jelly.anime)
        let made = await Task.detached(priority: .userInitiated) { () -> (rows: [Row], anime: Set<String>) in
            let index = ListIndex(names)
            var anime = Set<String>()
            let rows = lists.compactMap { list -> Row? in
                var out: [Entry] = [], seen = Set<String>()
                // What is trending and popular is for everything else: anime has a list of its own.
                let general = list.key.hasPrefix("trakt|trending") || list.key.hasPrefix("trakt|popular")
                for one in list.titles where out.count < most && (one.isSeries ? series : movies) {
                    let entry = Self.entry(one, index, titles, looks)
                    if one.isAnime, case .title(let title)? = entry { anime.insert(title.id) }
                    if general, one.isAnime || entry.map({ drawn.contains($0.id) }) == true { continue }
                    if let entry, seen.insert(entry.id).inserted { out.append(entry) }
                }
                return out.count >= list.least ? Row(id: list.key, name: list.name, entries: out) : nil
            }
            return (rows: rows, anime: anime)
        }.value
        guard !Task.isCancelled, wanted == stamp(model) else { return }
        if anime != made.anime { anime = made.anime }
        if rows != made.rows { rows = made.rows }
    }

    private nonisolated static func entry(_ one: ListedTitle, _ index: ListIndex, _ titles: [Title], _ looks: Bool) -> Entry? {
        index.place(of: one).map { Entry.title(titles[$0]) } ?? (looks ? Entry.listed(one) : nil)
    }

    // MARK: A genre's page

    /// New releases, trending and popular of one genre. `key` says which page asks, and for what.
    func load(_ genre: Genre, _ kind: TitleKind, _ key: String, _ model: AppModel) async {
        guard let client = TrackService.trakt.client, !Demo.isOn else { shelved[key] = []; return }
        let now = Calendar.current.component(.year, from: Date())
        let kinds = [false, true].filter { series in (kind == .all || series == (kind == .series)) && model.shows(series ? .series : .movie) }
        let wanted = GenreRow.allCases.flatMap { row in
            kinds.map { series in (row: row, series: series, key: "genre|\(genre.rawValue)|\(row.rawValue)|\(series)") }
        }
        // All at once: one after the other is a long wait in front of an empty page.
        let web = web
        let answers = await withTaskGroup(of: (String, [ListedTitle]?).self) { group -> [String: [ListedTitle]] in
            for one in wanted where stale(one.key) {
                let request = TrackService.look(one.row.path(series: one.series), one.row.query(genre, now: now), client: client, version: AppModel.version)
                group.addTask { (one.key, await Self.get(request, web).map { TraktList.titles($0, series: one.series) }) }
            }
            var found: [String: [ListedTitle]] = [:]
            for await (key, titles) in group { found[key] = titles }
            return found
        }
        guard !Task.isCancelled else { return }
        for (key, titles) in answers { raw[key] = Raw(name: "", titles: titles, at: Date()) }
        // Movies and shows take turns in a row.
        let lists = GenreRow.allCases.map { row -> (id: String, name: String, titles: [ListedTitle]) in
            let both = wanted.filter { $0.row == row }.map { raw[$0.key]?.titles ?? [] }
            let turns: [ListedTitle] = (0..<(both.map(\.count).max() ?? 0)).flatMap { i in both.compactMap { i < $0.count ? $0[i] : nil } }
            // Anime has rows of its own, and counts as animation only.
            return (id: "\(key)|\(row.rawValue)", name: row.name, titles: genre == .animation ? turns : turns.filter { !$0.isAnime })
        }
        let titles = model.titleStore.titles, stamp = model.titleStore.stamp, looks = model.titlesByGroup, most = Self.most
        let kept = index?.stamp == stamp ? index?.index : nil
        // What the library or a list knows to be anime, where Trakt doesn't say so.
        let drawn = genre == .animation ? [] : model.titleStore.anime.union(model.jelly.anime).union(anime)
        let made = await Task.detached(priority: .userInitiated) { () -> (rows: [Row], index: ListIndex) in
            let index = kept ?? ListIndex(titles.map { title -> (name: String, year: Int?, isSeries: Bool) in
                switch title {
                case .movie(let m): return (name: m.title, year: m.year, isSeries: false)
                case .series(let s): return (name: s.title, year: s.year, isSeries: true)
                }
            })
            // No title in two of the rows.
            var seen = Set<String>()
            let rows = lists.compactMap { list -> Row? in
                var out: [Entry] = []
                for one in list.titles where out.count < most {
                    if let entry = Self.entry(one, index, titles, looks), !drawn.contains(entry.id), seen.insert(entry.id).inserted { out.append(entry) }
                }
                return out.isEmpty ? nil : Row(id: list.id, name: list.name, entries: out)
            }
            return (rows: rows, index: index)
        }.value
        guard !Task.isCancelled else { return }
        index = (stamp, made.index)
        shelved[key] = made.rows
    }

    private func own(_ model: AppModel, _ profile: String, _ off: Set<String>, _ order: inout [String]) async {
        guard model.tracker.isOn(.trakt, profile) else { mine[profile] = nil; mineAt[profile] = nil; return }
        if mineAt[profile].map({ Date().timeIntervalSince($0) > Self.fresh }) ?? true, let request = model.tracker.read(.trakt, "users/me/lists", [], profile),
           let data = await get(request), let lists = TraktList.own(data) {
            mine[profile] = Array(lists.prefix(Self.mostOwn))
            mineAt[profile] = Date()
        }
        for list in mine[profile] ?? [] where !off.contains(list.key) {
            guard !Task.isCancelled else { return }
            let key = "\(profile)|\(list.key)"
            order.append(key)
            await refresh(key, list.name) { [web] in
                guard let request = model.tracker.read(.trakt, list.path, [("limit", "100"), ("extended", "full,images")], profile),
                      let data = await Self.get(request, web) else { return nil }
                return TraktList.titles(data, series: false)
            }
            raw[key]?.least = 1
        }
    }

    private func simkl(_ model: AppModel, _ profile: String, _ off: Set<String>, _ order: inout [String]) async {
        guard model.tracker.isOn(.simkl, profile) else { raw["\(profile)|simkl"] = nil; return }
        let wanted = Self.simklRows.filter { !off.contains($0.key) && model.shows($0.series ? .series : .movie) }
        guard !wanted.isEmpty else { return }
        let whole = "\(profile)|simkl"
        await refresh(whole, "Simkl") { await self.watchlist(model, profile) }
        guard let all = raw[whole] else { return }
        for row in wanted {
            let key = "\(profile)|\(row.key)"
            order.append(key)
            raw[key] = Raw(name: row.name, titles: all.titles.filter { $0.isSeries == row.series }, at: all.at, least: 1)
        }
    }

    static let simklRows = [(key: "simkl|movies", name: "Movies on your Simkl watchlist", series: false),
                            (key: "simkl|shows", name: "TV shows on your Simkl watchlist", series: true)]

    private func watchlist(_ model: AppModel, _ profile: String) async -> [ListedTitle]? {
        var kept = Vault.load([String: Kept].self, "simkl.watchlist") ?? [:]
        let old = kept[profile]
        guard let check = model.tracker.read(.simkl, "sync/activities", [], profile), let changes = await get(check),
              let stamp = SimklList.stamp(changes) else { return old?.titles }
        if let old, old.stamp == stamp { return old.titles }
        guard let request = model.tracker.read(.simkl, "sync/all-items/all/plantowatch", [], profile), let data = await get(request),
              let titles = SimklList.titles(data) else { return old?.titles }
        kept[profile] = Kept(stamp: stamp, titles: titles)
        Vault.save(kept, "simkl.watchlist")
        return titles
    }

    /// Asks again after a few hours for as long as a page is open.
    func keepFresh(_ model: AppModel) async {
        while !Task.isCancelled {
            await load(model)
            try? await Task.sleep(for: .seconds(Self.fresh + 60))
        }
    }

    private func stale(_ key: String) -> Bool { raw[key].map { Date().timeIntervalSince($0.at) > Self.fresh } ?? true }

    private func refresh(_ key: String, _ name: String, _ ask: () async -> [ListedTitle]?) async {
        guard stale(key), let titles = await ask(), !Task.isCancelled else { return }
        raw[key] = Raw(name: name, titles: titles, at: Date())
    }

    private func get(_ request: URLRequest) async -> Data? { await Self.get(request, web) }

    private nonisolated static func get(_ request: URLRequest, _ web: URLSession) async -> Data? {
        guard let (data, response) = try? await web.data(for: request), (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return data
    }

    // MARK: Opening one that is only known by name

    func open(_ one: ListedTitle, _ model: AppModel) async {
        guard seeking == nil else { return }
        seeking = one.id
        defer { seeking = nil }
        let found = await model.searchTitles(one.name)
        let names = found.map { title -> (name: String, year: Int?, isSeries: Bool) in
            switch title {
            case .movie(let m): return (name: m.title, year: m.year, isSeries: false)
            case .series(let s): return (name: s.title, year: s.year, isSeries: true)
            }
        }
        if let place = ListIndex(names).place(of: one) { model.going = .title(found[place]) } else { missing.insert(one.id) }
    }
}

/// One of those rows.
struct ListRail: View {
    let row: ListStore.Row

    var body: some View {
        Rail(title: row.name) {
            ForEach(row.entries) { ListCard(entry: $0) }
        }
    }
}

/// One poster in such a row.
struct ListCard: View {
    let entry: ListStore.Entry
    @Environment(AppModel.self) private var model

    var body: some View {
        switch entry {
        case .title(let title): PosterLink(title: title)
        case .listed(let one):
            Button { Task { await model.lists.open(one, model) } } label: {
                PosterCard(title: name(one), art: one.art, width: 232)
            }
            .buttonStyle(CardStyle())
            .passing()
        }
    }

    private func name(_ one: ListedTitle) -> String {
        if model.lists.seeking == one.id { return "Looking for it" }
        return model.lists.missing.contains(one.id) ? "Not on your server" : one.name
    }
}

/// Settings > Movies and TV > Lists.
struct ListRows: View {
    @Environment(AppModel.self) private var model
    @State private var typed = ""
    @State private var trouble: String?
    @State private var busy = false

    var body: some View {
        let own = model.tracker.isOn(.trakt, model.profile.id), links = model.lists.links(for: model.profile.id)
        if TrackService.trakt.client != nil {
            PanelHeading(text: "From Trakt")
            ForEach(TraktList.allCases.filter { !$0.isOwn || own }, id: \.self) { row($0.name, $0.key) }
            if own { ForEach(model.lists.mine[model.profile.id] ?? [], id: \.key) { row($0.name, $0.key) } }
            words("They update by themselves\(own ? "" : ". Connect Trakt in Settings > Movies and TV to see your watchlist and your own lists too"). Thor uses Trakt but is not endorsed or certified by Trakt.")
        }
        if model.tracker.isOn(.simkl, model.profile.id) {
            PanelHeading(text: "From Simkl")
            ForEach(ListStore.simklRows, id: \.key) { row($0.name, $0.key) }
        }
        ForEach(links) { link in
            PanelHeading(text: link.name)
            ForEach(link.lists, id: \.idInLink) { list in row(list.title(among: link.lists), link.key(list)) }
            PanelRow(title: "Remove these lists", icon: "trash") { model.rearrange(); model.lists.remove(link, for: model.profile.id) }
        }
        PanelHeading(text: "Add lists with a link")
        HStack(spacing: 34) {
            PhoneCode(size: 210, page: "lists")
            Text("Scan this to paste the link from your phone. Use the same Wi-Fi.")
                .font(.system(size: 24)).foregroundStyle(Theme.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 14)
        TextField("Link to the lists", text: $typed)
            .keyboardType(.URL)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .fieldBase("Link to the lists", typed)
            .onSubmit(add)
        PanelRow(title: "Add", note: "The link your list service gives you, which ends in manifest.json", value: busy ? "Looking" : nil, icon: "plus", action: add)
        if let trouble { words(trouble) }
        words("Thor reads only the lists there. What plays always comes from your own playlist or server, so titles you don't have are left out.")
    }

    private func row(_ name: String, _ key: String) -> some View {
        let off = model.preferences.listsOff.contains(key)
        return PanelRow(title: name, value: off ? "Off" : "On") {
            model.setPreferences { if off { $0.listsOff.removeAll { $0 == key } } else { $0.listsOff.append(key) } }
        }
    }

    private func words(_ text: String) -> some View {
        Text(text).font(.system(size: 24)).foregroundStyle(Theme.faint).fixedSize(horizontal: false, vertical: true).padding(.horizontal, 34).padding(.top, 10)
    }

    private func add() {
        guard !busy, !typed.isEmpty else { return }
        busy = true
        trouble = nil
        Task {
            trouble = await model.lists.add(typed, for: model.profile.id)
            if trouble == nil { typed = "" }
            busy = false
        }
    }
}

private extension ListHead {
    var idInLink: String { type + "|" + id }
}
