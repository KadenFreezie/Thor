import SwiftUI
import Security

/// What the big picture on the movie page says about a title, from the list itself. It is there at once.
struct TitleGlance: Equatable, Sendable {
    var backdrop: String?
    var logo: String?
    var plot: String?
    var minutes: Int?
    var age: String?
}

/// Someone's own Jellyfin server. While a profile is signed in to one, its movies and shows stand where the provider's would.
///
/// Favorites, "Continue watching" and what was watched are the server's own and stay there: none of it goes into Thor's library, its backups or its sync.
@MainActor @Observable
final class JellyfinHome {
    /// By profile.
    private(set) var links: [String: JellyfinLogin] = [:]
    /// Favorites, what was started and what was finished, as the server has it.
    private(set) var own = Library()
    /// What the server says was watched, beyond what was watched just now.
    private(set) var played: Set<String> = []
    /// Everything that was watched to the end, also what is in none of the lists, by title.
    private(set) var history: Set<String> = []
    /// Movies and episodes that were watched to the end since Thor was opened.
    private(set) var done: Set<String> = []
    /// Marked watched or unwatched by hand since Thor was opened. It counts over what a title's page was told before.
    private(set) var marked: [String: Bool] = [:]
    /// Whose things are here now.
    private(set) var login: JellyfinLogin?
    @ObservationIgnored private var shelf: Shelf?
    @ObservationIgnored private var asking: (mark: String, task: Task<Shelf, Error>)?
    @ObservationIgnored private var glances: [String: TitleGlance] = [:]
    /// How far into an episode someone is. The list to continue only has the latest of each show.
    private var places: [String: ResumePoint] = [:]
    @ObservationIgnored private var beat = JellyfinBeat()
    @ObservationIgnored private var line: Task<Void, Never>?
    @ObservationIgnored private var fresh: Task<Void, Never>?
    @ObservationIgnored private var reading: Task<Void, Never>?
    /// When all of the history was read.
    @ObservationIgnored private var readAt: Date?
    @ObservationIgnored private var answers: [String: Answer] = [:]
    @ObservationIgnored private var looking: [String: Task<Answer, Error>] = [:]
    /// The source picked by hand, by title, and the family it is from, for the next episodes of that show.
    private var picks: [String: String] = [:]
    @ObservationIgnored private var family: (show: String, name: String)?
    /// Whether what was picked before the last start counts too.
    @ObservationIgnored var wantsPrevious: () -> Bool = { false }
    @ObservationIgnored var wantsSharpness: () -> String = { "" }
    /// Picks that outlast a start: the source by title, and the family by show.
    private static let pickedKey = "jellyfinPicked", familyKey = "jellyfinFamily"
    private static func kept(_ key: String) -> [String: String] { UserDefaults.standard.dictionary(forKey: key) as? [String: String] ?? [:] }
    private static func keep(_ value: String, _ id: String, _ key: String) {
        var all = kept(key)
        if all[id] == nil, all.count >= 500, let any = all.keys.first { all[any] = nil }
        all[id] = value
        UserDefaults.standard.set(all, forKey: key)
    }

    /// Whether this one, or an episode of its show, was played from a source that was picked.
    func remembers(_ item: Playable) -> Bool {
        Self.kept(Self.pickedKey)[item.id] != nil || item.show.map { Self.kept(Self.familyKey)[$0] != nil } == true
    }
    /// The lists on the server are not what they were.
    @ObservationIgnored var changed: () -> Void = {}

    struct Shelf {
        var made = Date()
        var groups: [Catalogue: [Category]] = [:]
        /// The titles of each group in the server's order, by their IDs. One can be in several.
        var members: [String: [String]] = [:]
        var titles: [Catalogue: [Title]] = [:]
        /// The same by their IDs, made once: a page asks for one group after another.
        var byID: [Catalogue: [String: Title]] = [:]
        var played: Set<String> = []
        var anime: Set<String> = []
        var glances: [String: TitleGlance] = [:]
    }

    struct Answer { let sources: [JellyfinSource]; let session: String?; let notes: [String]; let at: Date }

    /// The picture and the name for the page with the sources.
    struct Face { let art: String?; let name: String; let year: Int? }

    /// Something to open.
    struct Stream {
        let url: URL
        let source: JellyfinSource
        let session: String?
        let converted: Bool
        /// Whether there is another source to go on to.
        let another: Bool
        let texts: [(name: String, url: URL)]
    }

    private static let droppedKey = "jellyfinDropped"

    /// The episode after one that was just finished. A server made of catalogs may not name it, or not for a while,
    /// and the show would be gone from "Continue watching". So Thor keeps it until the server says something itself.
    private struct UpNext: Codable { let after: String; let item: Playable }

    private var upNext: [UpNext] {
        get { login.flatMap { UserDefaults.standard.data(forKey: "jellyfinNext-\($0.mark)") }.flatMap { try? JSONDecoder().decode([UpNext].self, from: $0) } ?? [] }
        set { if let login { UserDefaults.standard.set(try? JSONEncoder().encode(Array(newValue.suffix(20))), forKey: "jellyfinNext-\(login.mark)") } }
    }

    private func dropNext(_ item: Playable) {
        let show = Library.watchedID(item)
        upNext.removeAll { Library.watchedID($0.item) == show }
    }

    init() { links = Demo.isOn ? [:] : Vault.load([String: JellyfinLogin].self, "jellyfin") ?? [:] }

    /// Made up once, so that the server lists this Apple TV once.
    static let device: String = {
        if let known = UserDefaults.standard.string(forKey: "jellyfinDevice") { return known }
        let new = UUID().uuidString
        UserDefaults.standard.set(new, forKey: "jellyfinDevice")
        return new
    }()

    static func client(_ server: String) -> JellyfinClient { JellyfinClient(server: server, device: device, version: AppModel.version) }

    var client: JellyfinClient? { login.map { JellyfinClient($0, device: Self.device, version: AppModel.version) } }

    func keep(_ login: JellyfinLogin?, for profile: String) {
        links[profile] = login
        Vault.save(links.isEmpty ? nil : links, "jellyfin")
    }

    /// Another profile, or somebody signed in or out.
    func attach(_ next: JellyfinLogin?) {
        JellyfinArt.use(next?.server)
        guard next != login else { return }
        login = next
        own = Library()
        played = []
        history = []
        reading?.cancel()
        reading = nil
        readAt = nil
        done = []
        marked = [:]
        glances = [:]
        places = [:]
        // What was kept on this Apple TV, for a server that doesn't keep the place itself, or hasn't answered yet.
        if let next, let saved = Self.saved(next.mark) {
            own.take(resume: saved)
            for point in saved { places[point.id] = point }
        }
        answers = [:]
        looking = [:]
        picks = [:]
        family = nil
        beat = JellyfinBeat()
        forgetLists()
        if next != nil { bringIn() }
    }

    /// At every opening: what was started, what comes next and what was watched, before any page asks for it.
    private func bringIn() {
        refresh()
        reading?.cancel()
        reading = Task { [weak self] in
            await self?.readHistory()
            // A server made of catalogs answers with what it has, and only then asks Trakt, Simkl and the like for what is new. Another one may
            // not have been reached yet, right after the Apple TV woke up.
            try? await Task.sleep(for: .seconds(15))
            guard !Task.isCancelled, let self, self.login?.catalogs == true || self.readAt == nil else { return }
            self.refresh()
            await self.readHistory()
        }
    }

    /// All of it once an hour, as that also finds what was unmarked. In between the latest is enough.
    private func readHistory() async {
        guard let client, let login else { return }
        let everything = readAt.map { Date().timeIntervalSince($0) > 3600 } ?? true
        do {
            let found = try await client.history(catalogs: login.catalogs, everything: everything)
            guard !Task.isCancelled, self.login?.mark == login.mark else { return }
            let titles = JellyfinItem.seen(found.items, login.mark), whole = everything && found.whole
            let new = whole ? titles : history.union(titles)
            if new != history { history = new }
            if whole { readAt = Date() }
            testLog("Jellyfin: \(found.items.count) watched, \(whole ? "all of them" : "the latest")")
        } catch {
            if !(error is CancellationError) { testLog("Jellyfin: no watch history, \(error.localizedDescription)") }
        }
    }

    func forgetLists() {
        shelf = nil
        asking?.task.cancel()
        asking = nil
    }

    // MARK: Lists

    /// Everything there is. From memory after the first time, and asked for again behind the scenes once it is an hour old.
    func lists() async throws -> Shelf {
        guard let login else { throw JellyfinError.signedOut }
        if let shelf {
            if Date().timeIntervalSince(shelf.made) > 3600 { renew() }
            return shelf
        }
        // What the last start got is there at once, and the server is asked again behind it. A catalog server takes minutes to answer for all of it.
        if asking == nil {
            let mark = login.mark
            let kept = await Task.detached(priority: .userInitiated) { Self.remembered(mark) }.value
            if shelf == nil, let kept, self.login?.mark == mark {
                shelf = kept
                glances.merge(kept.glances) { _, b in b }
                testLog("Jellyfin: \(kept.titles[.movies]?.count ?? 0) movies and \(kept.titles[.series]?.count ?? 0) shows from the last start")
                renew()
            }
        }
        if let shelf { return shelf }
        return try await ask(login)
    }

    var members: [String: [String]] { shelf?.members ?? [:] }
    var anime: Set<String> { shelf?.anime ?? [] }

    private func ask(_ login: JellyfinLogin) async throws -> Shelf {
        if let asking, asking.mark == login.mark { return try await asking.task.value }
        guard let client else { throw JellyfinError.signedOut }
        let mark = login.mark, catalogs = login.catalogs
        let task = Task.detached(priority: .userInitiated) { () -> Shelf in
            let found = try await client.gather(catalogs: catalogs)
            Self.keep(found.map(\.pile), mark)
            return Self.sort(found.map(\.group), mark)
        }
        asking = (mark, task)
        defer { if asking?.mark == mark { asking = nil } }
        let new = try await task.value
        guard self.login?.mark == mark else { throw CancellationError() }
        shelf = new
        glances.merge(new.glances) { _, b in b }
        if played != new.played { played = new.played }
        testLog("Jellyfin: \(new.titles[.movies]?.count ?? 0) movies and \(new.titles[.series]?.count ?? 0) shows in \(new.members.count) groups")
        return new
    }

    private func renew() {
        guard let login, asking == nil, let old = shelf else { return }
        Task {
            guard let new = try? await ask(login) else { return }
            if new.members != old.members { changed() }
        }
    }

    /// Thor is on screen again.
    func wake() {
        guard login != nil else { return }
        bringIn()
        if let shelf, Date().timeIntervalSince(shelf.made) > 3600 { renew() }
    }

    /// What the server sent, kept on disk with the rest of what loads faster (Settings > Storage) for the next start.
    private nonisolated static func keep(_ piles: [JellyfinPile], _ mark: String) {
        guard !piles.isEmpty else { return }
        for pile in piles { Kept.shelf.write(pile, "jellyfin|\(mark)|\(pile.id)") }
        Kept.shelf.write(piles.map(\.id), "jellyfin|\(mark)|groups")
    }

    private nonisolated static func remembered(_ mark: String) -> Shelf? {
        guard let kept = Kept.shelf.read("jellyfin|\(mark)|groups", as: [String].self) else { return nil }
        let groups = kept.list.compactMap { Kept.shelf.read("jellyfin|\(mark)|\($0)", as: JellyfinPile.self)?.list.group }.filter { !$0.items.isEmpty }
        guard !groups.isEmpty else { return nil }
        var shelf = sort(groups, mark)
        shelf.made = kept.saved
        return shelf
    }

    private nonisolated static func sort(_ groups: [JellyfinGroup], _ mark: String) -> Shelf {
        var out = Shelf(), seen = Set<String>()
        for group in groups {
            let id = Playlist.wrap(group.id, mark)
            var inside: [String] = [], here = Set<String>()
            for item in group.items {
                guard let title = title(item, mark, group: id), here.insert(title.id).inserted else { continue }
                inside.append(title.id)
                if item.isAnime || Anime.names(group.name) { out.anime.insert(title.id) }
                guard seen.insert(title.id).inserted else { continue }
                let section: Catalogue
                if case .series = title { section = .series } else { section = .movies }
                out.titles[section, default: []].append(title)
                out.byID[section, default: [:]][title.id] = title
                out.glances[title.id] = glance(item)
                if item.played { out.played.insert(title.id) }
            }
            guard !inside.isEmpty else { continue }
            out.members[id] = inside
            for (section, type) in [(Catalogue.movies, "Movie"), (Catalogue.series, "Series")] where group.items.contains(where: { $0.type == type }) {
                out.groups[section, default: []].append(Category(id: id, name: group.name))
            }
        }
        return out
    }

    private nonisolated static func title(_ item: JellyfinItem, _ mark: String, group: String? = nil) -> Title? {
        if let series = item.series(mark, group: group) { return .series(series) }
        guard item.type == "Movie" else { return nil }
        return item.playable(mark, group: group).map(Title.movie)
    }

    private nonisolated static func glance(_ item: JellyfinItem) -> TitleGlance {
        TitleGlance(backdrop: item.backdrop, logo: item.logo, plot: item.overview, minutes: item.seconds.map { max(1, $0 / 60) }, age: item.age)
    }

    func glance(_ title: Title) -> TitleGlance? { glances[title.id] }

    /// What the server itself finds, which for a catalog is far more than what is in the lists.
    func search(_ words: String, movies: Bool, series: Bool) async throws -> [Title] {
        guard let client, let login, movies || series else { return [] }
        let found = try await client.search(words, types: [movies ? "Movie" : nil, series ? "Series" : nil].compactMap { $0 }.joined(separator: ","))
        guard self.login == login else { return [] }
        return take(found, login.mark)
    }

    func works(_ name: String, studio: Bool) async throws -> [Title] {
        guard let client, let login else { return [] }
        let found = try await client.works(name, studio: studio)
        guard self.login == login else { return [] }
        return take(found, login.mark)
    }

    private func take(_ items: [JellyfinItem], _ mark: String) -> [Title] {
        var seen = Set<String>()
        return items.compactMap { item in
            guard let title = Self.title(item, mark), seen.insert(title.id).inserted else { return nil }
            glances[title.id] = Self.glance(item)
            return title
        }
    }

    // MARK: One title

    func detail(_ title: Title) async throws -> (detail: TitleDetail, extra: TitleExtra) {
        guard let client, let login, let id = title.remote else { throw JellyfinError.signedOut }
        let item = try await client.item(id, sources: !login.catalogs)
        var out = TitleDetail(plot: item.overview, genre: item.genres.isEmpty ? nil : item.genres.joined(separator: ", "), year: item.year.map(String.init), backdrop: item.backdrop, tmdb: item.tmdb)
        out.age = item.age
        out.badges = item.badges
        out.imdb = item.imdb
        out.trailer = item.trailer
        out.studio = item.studio
        if case .series = title {
            let list = try await client.episodes(of: id)
            guard self.login == login else { throw CancellationError() }
            out.seasons = JellyfinItem.seasons(list)
            for one in list { place(one, login.mark) }
        } else { place(item, login.mark) }
        glances[title.id] = Self.glance(item)
        return (out, item.extra)
    }

    private func place(_ item: JellyfinItem, _ mark: String) {
        guard let playable = item.playable(mark) else { return }
        places[playable.id] = item.position > 0 ? ResumePoint(item: playable, seconds: item.position, duration: max(item.seconds ?? 0, item.position + 60)) : nil
    }

    // MARK: Favorites and places

    func point(_ item: Playable) -> ResumePoint? { own.resume.first { $0.id == item.id && $0.seconds > 0 } ?? places[item.id] }

    /// Asks for what the server knows about this user. What doesn't answer stays as it was.
    func refresh(after wait: Double = 0) {
        fresh?.cancel()
        fresh = Task { [weak self] in
            if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
            guard !Task.isCancelled, let self, let client = self.client, let mark = self.login?.mark else { return }
            async let starts = try? await client.resume()
            async let nexts = try? await client.nextUp()
            async let hearts = try? await client.favorites()
            let (resume, next, favorites) = await (starts, nexts, hearts)
            guard !Task.isCancelled, self.login?.mark == mark else { return }
            var copy = self.own
            if let favorites { copy.take(favourites: self.take(favorites, mark).map(\.playable)) }
            if let resume {
                let dropped = Set(UserDefaults.standard.stringArray(forKey: Self.droppedKey) ?? [])
                var points = JellyfinItem.points(resume: resume, next: next ?? [], mark).filter { $0.seconds > 0 || !dropped.contains($0.id) }
                // A place kept here that the server lacks, or is behind on, stays.
                for local in self.own.resume where local.seconds > 0 && !self.done.contains(local.id) {
                    if let i = points.firstIndex(where: { $0.id == local.id }) {
                        if local.seconds > points[i].seconds { points[i].seconds = local.seconds }
                    } else if !dropped.contains(local.id), !points.contains(where: { Library.watchedID($0.item) == Library.watchedID(local.item) }) { points.append(local) }
                }
                for kept in self.upNext {
                    let show = Library.watchedID(kept.item), point = ResumePoint(item: kept.item, seconds: 0, duration: 0)
                    if let i = points.firstIndex(where: { Library.watchedID($0.item) == show }) {
                        // Still the one that was finished: the server hasn't caught up.
                        if points[i].id == kept.after { points[i] = point }
                    } else { points.insert(point, at: 0) }
                }
                copy.take(resume: points)
                for item in resume { self.place(item, mark) }
            }
            if copy != self.own { self.own = copy }
        }
    }

    func toggleFavourite(_ item: Playable) {
        guard let client, let id = item.remote else { return }
        own.toggleFavourite(item)
        let on = own.isFavourite(item)
        Task {
            do { try await client.setFavorite(id, on) } catch {
                testLog("Jellyfin: the favorite wasn't saved, \(error.localizedDescription)")
                if own.isFavourite(item) == on { own.toggleFavourite(item) }
            }
        }
    }

    func progress(_ item: Playable, seconds: Int, duration: Int) {
        own.progress(item, seconds: seconds, duration: duration)
        places[item.id] = own.resume.first { $0.id == item.id && $0.seconds > 0 }
        saveSpots()
    }

    /// The places, kept on this Apple TV as well, so that closing Thor without leaving the film doesn't lose them.
    private func saveSpots() {
        guard let mark = login?.mark else { return }
        UserDefaults.standard.set(try? JSONEncoder().encode(own.resume.filter { $0.seconds > 0 }), forKey: "jellyfinSpots-\(mark)")
    }

    private static func saved(_ mark: String) -> [ResumePoint]? {
        UserDefaults.standard.data(forKey: "jellyfinSpots-\(mark)").flatMap { try? JSONDecoder().decode([ResumePoint].self, from: $0) }
    }

    func finish(_ item: Playable, next: Playable?) {
        own.finish(item, next: next)
        saveSpots()
        places[item.id] = nil
        done.insert(item.id)
        marked[item.id] = nil
        // Without a next one this may still be the same ending, reported again, so what was kept stays.
        if let next {
            dropNext(item)
            upNext.append(UpNext(after: item.id, item: next))
        } else if upNext.contains(where: { $0.item.id == item.id }) { dropNext(item) }
    }

    /// Episodes marked by hand, as seen or not. They show at once, and the server is told one after the other.
    func mark(_ items: [Playable], watched: Bool) {
        guard let client, let login else { return }
        var before: [String: Bool?] = [:]
        for item in items {
            before[item.id] = .some(marked[item.id])
            marked[item.id] = watched
            if !watched { done.remove(item.id) }
            own.forget(item)
            places[item.id] = nil
            dropNext(item)
        }
        saveSpots()
        let last = line, stay = Stay(), was = before
        line = Task {
            await last?.value
            var failed = 0
            for item in items {
                guard let id = item.remote, self.login?.mark == login.mark else { continue }
                do {
                    if watched { try await client.watch(id) } else { try await client.unwatch(id) }
                } catch {
                    failed += 1
                    // Back to how it showed, as the server still has it that way.
                    if marked[item.id] == watched, let old = was[item.id] { marked[item.id] = old }
                }
            }
            testLog("Jellyfin: \(items.count) marked \(watched ? "watched" : "unwatched") by hand\(failed == 0 ? "" : ", \(failed) weren't taken")")
            stay.end()
            refresh(after: 1)
        }
    }

    /// Taken out of "Continue watching". The server has no way to pass over an episode that is next, so Thor remembers those itself.
    func forget(_ item: Playable) {
        let started = own.resume.contains { $0.id == item.id && $0.seconds > 0 }
        own.forget(item)
        saveSpots()
        places[item.id] = nil
        dropNext(item)
        guard let client, let id = item.remote else { return }
        if started { Task { try? await client.unwatch(id) } } else {
            let old = UserDefaults.standard.stringArray(forKey: Self.droppedKey) ?? []
            UserDefaults.standard.set(Array((old + [item.id]).suffix(200)), forKey: Self.droppedKey)
        }
    }

    // MARK: Playing

    /// The sources of a movie or episode, the server's favorite first. Asked for once, as some servers have to go looking for them. `again` has them look anew.
    func versions(of item: Playable, again: Bool = false) async throws -> Answer {
        guard let client, let login, let id = item.remote else { throw JellyfinError.signedOut }
        if !again, let known = answers[id], Date().timeIntervalSince(known.at) < 600 { return known }
        if let running = looking[id] { return try await running.value }
        let task = Task { () -> Answer in
            let found = try await client.sources(of: id, from: 0, convert: false, ask: login.catalogs ? .list(again: again) : nil)
            return Answer(sources: found.sources, session: found.session, notes: found.notes, at: Date())
        }
        looking[id] = task
        defer { looking[id] = nil }
        let answer = try await task.value
        guard self.login == login else { throw CancellationError() }
        testLog("Jellyfin: \(answer.sources.count) sources")
        if !answer.sources.isEmpty { answers[id] = answer }
        return answer
    }

    /// The next episode's, while this one ends.
    func prepare(_ item: Playable) {
        guard let id = item.remote, answers[id] == nil, looking[id] == nil else { return }
        Task { _ = try? await versions(of: item) }
    }

    func picked(_ item: Playable) -> String? { picks[item.id] }

    func pick(_ source: JellyfinSource, of item: Playable) {
        picks[item.id] = source.id
        family = source.family.flatMap { name in item.show.map { (show: $0, name: name) } }
        Self.keep(source.id, item.id, Self.pickedKey)
        if let family { Self.keep(family.name, family.show, Self.familyKey) }
    }

    /// What Thor would play by itself: the one that was picked, one like it from the episode before, or else the server's favorite.
    func expected(_ item: Playable, in sources: [JellyfinSource]) -> JellyfinSource? {
        let before = wantsPrevious()
        let like = family.flatMap { $0.show == item.show ? $0.name : nil } ?? (before ? item.show.flatMap { Self.kept(Self.familyKey)[$0] } : nil)
        let id = picks[item.id] ?? (before ? Self.kept(Self.pickedKey)[item.id] : nil)
        let wanted = wantsSharpness()
        return sources.first { $0.id == id } ?? sources.first { like != nil && $0.family == like } ?? sources.first { !wanted.isEmpty && $0.sharpness == wanted } ?? Self.sharpest(sources).first
    }

    /// 4K, then 1080p, then 720p, and the server's order among equals. Without a sharpness picked in Settings, Play takes the first of these.
    static func sharpest(_ sources: [JellyfinSource]) -> [JellyfinSource] {
        let rank = ["720p": 1, "1080p": 2, "4K": 3]
        return sources.enumerated().sorted { a, b in
            let x = rank[a.element.sharpness ?? ""] ?? 0, y = rank[b.element.sharpness ?? ""] ?? 0
            return x != y ? x > y : a.offset < b.offset
        }.map(\.element)
    }

    func face(_ item: Playable) async -> Face? {
        guard let client, let id = item.remote, let one = try? await client.item(id, sources: false) else { return nil }
        return Face(art: item.kind == .episode ? one.poster ?? one.backdrop : one.backdrop ?? one.poster, name: one.name, year: one.year)
    }

    /// How many versions are tried before giving up.
    private static let tries = 5

    /// What to open: the version that was picked or else the best one, then the next ones, and at last what the server can convert. Nil when there is nothing left.
    func stream(_ item: Playable, version place: Int, language: PlayerSettings.Language) async throws -> Stream? {
        guard let client, let login, let id = item.remote else { throw JellyfinError.signedOut }
        let answer = try await versions(of: item)
        let first = expected(item, in: answer.sources)
        // If it doesn't play, the next ones are the next sharpest, unless a sharpness was picked in Settings.
        let rest = wantsSharpness().isEmpty ? Self.sharpest(answer.sources) : answer.sources
        let order = Array(([first].compactMap { $0 } + rest.filter { $0 != first }).prefix(Self.tries))
        func made(_ source: JellyfinSource, _ session: String?, converted: Bool) -> Stream? {
            guard let url = client.address(of: source, item: id, session: session, converted: converted) else { return nil }
            return Stream(url: url, source: source, session: session, converted: converted, another: place + 1 < order.count,
                          texts: source.texts(language).compactMap { text in client.address(of: text).map { (name: text.name, url: $0) } })
        }
        if order.indices.contains(place) {
            let source = order[place]
            guard login.catalogs else { return made(source, answer.session, converted: false) }
            // Such a server only keeps the first few of a long list ready. The others play once they were asked for by name.
            let named = try? await client.sources(of: id, from: 0, convert: false, ask: .one(source.id), patience: 25)
            try Task.checkCancellation()
            if let ready = named?.sources.first(where: { $0.id == source.id }) { return made(ready, named?.session ?? answer.session, converted: false) }
            return made(source, answer.session, converted: false)
        }
        // Catalogs only pass on what others have.
        guard place == order.count, !order.isEmpty, !login.catalogs else {
            // Trying again asks again.
            answers[id] = nil
            return nil
        }
        let other = try await client.sources(of: id, from: 0, convert: true)
        testLog("Jellyfin: asked for a converted version, \(other.sources.contains { $0.converted != nil } ? "there is one" : "there is none")")
        return other.sources.first { $0.converted != nil }.flatMap { made($0, other.session, converted: true) }
    }

    /// The player calls this all the time. What matters goes to the server, one thing after the other.
    func report(_ item: Playable, _ state: TrackSession.State, seconds: Int, duration: Int, _ stream: Stream?) {
        guard let client, let id = item.remote, let moment = beat.next(id, state) else { return }
        if moment == .start, let dropped = UserDefaults.standard.stringArray(forKey: Self.droppedKey), dropped.contains(item.id) {
            UserDefaults.standard.set(dropped.filter { $0 != item.id }, forKey: Self.droppedKey)
        }
        let before = line, stay = moment == .stop ? Stay() : nil
        line = Task {
            await before?.value
            do {
                try await client.report(moment, item: id, source: stream?.source.id, session: stream?.session, seconds: seconds, duration: duration, paused: state == .paused, converted: stream?.converted ?? false)
            } catch { testLog("Jellyfin: \(moment) wasn't taken, \(error.localizedDescription)") }
            stay?.end()
        }
        // The server has worked out by then what comes next.
        if moment == .stop { refresh(after: 4) }
    }
}

extension Title {
    /// What a Jellyfin server calls it.
    var remote: String? {
        switch self {
        case .movie(let m): return m.remote
        case .series(let s): return s.remote
        }
    }
}

/// Keys that belong to this Apple TV alone: never in a backup, in sync or in the log. Where a sideloading certificate allows no keychain,
/// the app's own preferences hold them.
enum Vault {
    private static func query(_ name: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "OdinTV", kSecAttrAccount as String: name]
    }

    static func load<T: Decodable>(_ type: T.Type, _ name: String) -> T? {
        var q = query(name)
        q[kSecReturnData as String] = true
        var out: CFTypeRef?
        let found = SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess ? out as? Data : nil
        return (found ?? UserDefaults.standard.data(forKey: "vault-" + name)).flatMap { try? JSONDecoder().decode(type, from: $0) }
    }

    /// Nil takes it out.
    static func save<T: Encodable>(_ value: T?, _ name: String) {
        guard !Demo.isOn else { return }
        let standby = "vault-" + name, query = Self.query(name)
        guard let value, let data = try? JSONEncoder().encode(value) else {
            SecItemDelete(query as CFDictionary)
            UserDefaults.standard.removeObject(forKey: standby)
            return
        }
        let new: [String: Any] = [kSecValueData as String: data, kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]
        var saved = SecItemUpdate(query as CFDictionary, new as CFDictionary) == errSecSuccess
        if !saved {
            SecItemDelete(query as CFDictionary)
            saved = SecItemAdd(query.merging(new) { $1 } as CFDictionary, nil) == errSecSuccess
        }
        if saved { UserDefaults.standard.removeObject(forKey: standby) } else { UserDefaults.standard.set(data, forKey: standby) }
    }
}
