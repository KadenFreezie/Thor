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

    private struct Raw { let name: String; let titles: [ListedTitle]; let at: Date }

    private(set) var rows: [Row] = []
    /// Those in the rows that a list says are anime.
    private(set) var anime: Set<String> = []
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
    /// In a row. Fewer than `least` look like a mistake.
    private static let most = 30, least = 4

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
        "\(model.profile.id)|\(model.titleSource)|\(model.generation)|\(model.listRound)|\(model.shows(.movie))|\(model.shows(.series))|\(model.preferences.listsOff)|\(links(for: model.profile.id).map(\.id))|\(model.tracker.isOn(.trakt, model.profile.id))"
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
        }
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
        let lists = order.compactMap { key in raw[key].map { (key: key, name: $0.name, titles: $0.titles) } }
        let most = Self.most, least = Self.least
        let made = await Task.detached(priority: .userInitiated) { () -> (rows: [Row], anime: Set<String>) in
            let index = ListIndex(names)
            var anime = Set<String>()
            let rows = lists.compactMap { list -> Row? in
                var out: [Entry] = [], seen = Set<String>()
                for one in list.titles where out.count < most && (one.isSeries ? series : movies) {
                    let entry: Entry? = index.place(of: one).map { Entry.title(titles[$0]) } ?? (looks ? Entry.listed(one) : nil)
                    if one.isAnime, case .title(let title)? = entry { anime.insert(title.id) }
                    if let entry, seen.insert(entry.id).inserted { out.append(entry) }
                }
                return out.count >= least ? Row(id: list.key, name: list.name, entries: out) : nil
            }
            return (rows: rows, anime: anime)
        }.value
        guard !Task.isCancelled, wanted == stamp(model) else { return }
        if anime != made.anime { anime = made.anime }
        if rows != made.rows { rows = made.rows }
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
    @Environment(AppModel.self) private var model

    var body: some View {
        Rail(title: row.name) {
            ForEach(row.entries) { entry in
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
            words("They update by themselves\(own ? "" : ". Connect Trakt in Settings > Movies and TV to see your watchlist too"). Thor uses Trakt but is not endorsed or certified by Trakt.")
        }
        ForEach(links) { link in
            PanelHeading(text: link.name)
            ForEach(link.lists, id: \.idInLink) { list in row(list.title(among: link.lists), link.key(list)) }
            PanelRow(title: "Remove these lists", icon: "trash") { model.rearrange(); model.lists.remove(link, for: model.profile.id) }
        }
        PanelHeading(text: "Add lists with a link")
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
