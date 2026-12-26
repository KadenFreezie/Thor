import SwiftUI
import Security

struct PlayRequest: Identifiable {
    /// The same for every request, so going from one kind of player to another swaps the screen in place.
    var id: Int { 0 }
    let token = UUID()
    let queue: [Playable]
    let index: Int
    var startAt: Int?
    /// The queue holds channels showing the same thing: if one dies, the next takes over.
    var backups = false
    /// Several channels side by side, starting with the queue's current one.
    var multi = false
}

/// A place in the guide to go to.
struct GuideTarget: Equatable {
    let channel: Playable
    /// Nil for what's on now.
    var start: Date?
}

enum Page: String { case home, live, sports, favorites, search, movies, series, settings }

/// The glass panel that slides over the right-hand side.
enum Drawer: Equatable {
    case categories(Catalogue)
    /// Choosing which categories, and which channels, are shown at all.
    case manage(Catalogue)
    /// Putting categories in order or, with a category, its channels.
    case arrange(Catalogue, Category?)
    /// Teams and leagues to follow; with a league path, that league's teams.
    case follow(String?)
}

/// A film or a series, as shown on shelves, in the hero and on the details page.
enum Title: Hashable, Identifiable {
    case movie(Playable)
    case series(Series)

    var id: String {
        switch self {
        case .movie(let m): return m.id
        case .series(let s): return "series-\(s.id)"
        }
    }
    var name: String {
        switch self {
        case .movie(let m): return m.title
        case .series(let s): return s.title
        }
    }
    var art: String? {
        switch self {
        case .movie(let m): return m.art
        case .series(let s): return s.art
        }
    }
    var rating: String? {
        switch self {
        case .movie(let m): return m.rating
        case .series(let s): return s.rating
        }
    }
    var group: String? {
        switch self {
        case .movie(let m): return m.group
        case .series(let s): return s.group
        }
    }
}

extension Title {
    /// How favourites store it.
    var playable: Playable {
        switch self {
        case .movie(let m): return m
        case .series(let s):
            return Playable(kind: .series, streamID: s.id, title: s.title, art: s.art, fileExtension: "", rating: s.rating)
        }
    }

    init?(_ item: Playable) {
        switch item.kind {
        case .movie: self = .movie(item)
        case .series: self = .series(Series(id: item.streamID, title: item.title, art: item.art, rating: item.rating))
        case .live, .episode: return nil
        }
    }
}

struct TitleDetail {
    var plot: String?
    var genre: String?
    var cast: String?
    var duration: String?
    var year: String?
    var backdrop: String?
    var seasons: [Season] = []
}

@MainActor @Observable
final class AppModel {
    private(set) var accounts: [Account]
    private(set) var account: Account?
    private(set) var info: AccountInfo?
    private(set) var library: Library
    private(set) var preferences: Preferences
    var playing: PlayRequest?
    var page = Demo.page ?? .home
    var drawer: Drawer?
    var addingPlaylist = false
    /// Counts the moves from the sidebar into the page.
    var entries = 0
    var guideTarget: GuideTarget?
    /// The sleep timer ended playback, so the guide's preview stays off until someone picks up the remote.
    var dozing = false
    private(set) var household: Household
    /// The "Who's watching?" screen is up.
    var choosingProfile = false
    /// That screen came up by itself, at the start.
    private(set) var launching = false
    /// The screen with the code for the phone.
    var settingUp = false
    var pinAsk: PinAsk?
    /// The PIN was given, so going between the grown-ups' profiles doesn't ask again.
    @ObservationIgnored private var unlocked = false
    /// The page that has a step of its own to go back to before the sidebar, and a count of such steps.
    var stepPage: Page?
    var steps = 0
    /// What the reminder on screen is about, and whether it is showing.
    private(set) var due: Reminder?
    var reminding = false
    @ObservationIgnored private var remindedAt = Date()
    /// Counts restored backups, so everything reads its settings again.
    private(set) var restores = 0
    @ObservationIgnored private var started = false
    /// The app is in front and ready to show things.
    @ObservationIgnored var awake = false
    /// Something picked on the home screen, waiting for the app to be ready for it.
    var link: URL?
    /// How the home screen row reaches its extension: nil until tried, empty when the certificate allows no way.
    var homeRowWay: String?
    var homeRowCount = 0

    struct PinAsk { let then: () -> Void }
    var profile: Profile { household.active }
    /// The category last opened on each page.
    var category: [Catalogue: String] = [:]

    @ObservationIgnored private var categoryCache: [Catalogue: [Category]] = [:]
    @ObservationIgnored private var channelCache: [String: [Playable]] = [:]
    @ObservationIgnored private var titleCache: [String: [Title]] = [:]
    @ObservationIgnored private var detailCache: [String: TitleDetail] = [:]
    @ObservationIgnored private var hidingChanged = false
    @ObservationIgnored private var finder: (version: String, finder: GameFinder)?
    @ObservationIgnored private var finderTask: (version: String, task: Task<GameFinder?, Never>)?
    @ObservationIgnored private var matchCache: [String: [ChannelMatch]] = [:]
    @ObservationIgnored private var search: (version: String, index: GuideSearch)?
    @ObservationIgnored private var searchTask: (version: String, task: Task<GuideSearch, Never>)?
    @ObservationIgnored private var guideFile: GuideFile?
    @ObservationIgnored private var extraFile: GuideFile?
    @ObservationIgnored private var guideCache: [Int: (fetched: Date, programmes: [Programme])] = [:]
    /// Changes whenever cached lists are thrown away, so visible pages reload.
    private(set) var generation = 0
    /// Changes whenever fresh guide data arrives.
    private(set) var guideVersion = 0
    private(set) var guideStatus = "Not loaded yet"

    init() {
        let saved = Demo.isOn ? [Demo.account] : Keychain.load()
        let active = saved.first { $0.id == UserDefaults.standard.string(forKey: "activePlaylist") } ?? saved.first
        let home = Demo.isOn ? Demo.household : Self.stored("household") ?? Household()
        accounts = saved
        account = active
        household = home
        library = Demo.isOn ? Demo.library : Self.stored(Self.libraryKey(active, home.activeID)) ?? Library()
        preferences = Demo.isOn ? Demo.preferences : Self.stored("preferences") ?? Preferences()
        choosingProfile = Demo.isOn ? Demo.showsProfiles : home.profiles.count > 1
        launching = choosingProfile
        settingUp = Demo.showsPhone
        guard !Demo.isOn else { return }
        switch Trail.begin() {
        case .lastChannel?: preferences.openLast = false
        case .frameRate?: preferences.matchRate = false
        case nil: break
        }
        // Versions before 3.3.9 left no trail, so one stuck crashing at every start can't be recognised.
        // Both are switched off once, before anything plays. Switched on again, they stay on.
        if !UserDefaults.standard.bool(forKey: "calmStart") {
            UserDefaults.standard.set(true, forKey: "calmStart")
            preferences.openLast = false
            preferences.matchRate = false
        }
        Self.store(preferences, "preferences")
    }

    private static func stored<T: Decodable>(_ key: String) -> T? {
        UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode(T.self, from: $0) }
    }

    private static func store<T: Encodable>(_ value: T, _ key: String) {
        guard !Demo.isOn, let data = try? JSONEncoder().encode(value) else { return }
        UserDefaults.standard.set(data, forKey: key)
    }

    /// Each playlist keeps its own favourites, because channel numbers mean nothing to another provider, and so does each profile.
    private static func libraryKey(_ account: Account?, _ profile: String) -> String {
        "library|\(account?.id ?? "")" + (profile == Household.first ? "" : "|\(profile)")
    }

    private var client: XtreamClient {
        get throws {
            guard let account else { throw XtreamError.badLogin }
            return makeClient(account)
        }
    }

    private func makeClient(_ account: Account) -> XtreamClient {
        XtreamClient(account: account, session: Demo.isOn ? Demo.session : .shared)
    }

    // MARK: Playlists

    func signIn(_ candidate: Account, fromPhone: Bool = false) async throws {
        let fresh = try await makeClient(candidate).login()
        accounts = accounts.filter { $0.id != candidate.id } + [candidate]
        Keychain.save(accounts)
        use(candidate)
        info = fresh
        addingPlaylist = false
        guard fromPhone, !settingUp else { return }
        // On to the profiles, once the login screen has gone.
        try? await Task.sleep(for: .seconds(0.8))
        settingUp = true
    }

    func use(_ next: Account?) {
        account = next
        info = nil
        library = Self.stored(Self.libraryKey(next, household.activeID)) ?? Library()
        fence()
        category = [:]
        guideFile = nil
        extraFile = nil
        page = .home
        UserDefaults.standard.set(next?.id, forKey: "activePlaylist")
        clearCaches()
    }

    /// Forgets the playlist in use, with its favourites, and moves to another if there is one.
    func removePlaylist() {
        guard let account else { return }
        for profile in household.profiles { UserDefaults.standard.removeObject(forKey: Self.libraryKey(account, profile.id)) }
        accounts.removeAll { $0.id == account.id }
        Keychain.save(accounts)
        drawer = nil
        use(accounts.first)
    }

    func refreshInfo() async { info = (try? await client.login()) ?? info }

    func setPreferences(_ edit: (inout Preferences) -> Void) {
        let shift = preferences.guideShift
        edit(&preferences)
        if preferences.guideShift != shift { guideVersion += 1 }
        if page == .movies && !preferences.movies || page == .series && !preferences.series { page = .home }
        Self.store(preferences, "preferences")
    }

    /// Whether this kind of thing is part of the app at all right now.
    func shows(_ kind: Playable.Kind) -> Bool {
        switch kind {
        case .live: return true
        case .movie: return preferences.movies && !profile.kids
        case .series, .episode: return preferences.series && !profile.kids
        }
    }

    func clearCaches() {
        categoryCache = [:]; channelCache = [:]; titleCache = [:]; detailCache = [:]; guideCache = [:]
        generation += 1
    }

    // MARK: Catalogue

    /// The guide group made of the user's own favorite channels.
    static let favoritesGroup = Category(id: "favorites", name: "Favorites")

    /// What the category lists offer: the visible ones, with favorite channels first for live TV.
    func groups(_ section: Catalogue) async throws -> [Category] {
        let visible = library.arranged(section, try await categories(section).filter { !library.isHidden(section, group: $0.id) })
        let starred = section == .live && library.favourites.contains(where: \.isLive)
        return starred ? [Self.favoritesGroup] + visible : visible
    }

    /// Every category, hidden ones included.
    func categories(_ section: Catalogue) async throws -> [Category] {
        if let hit = categoryCache[section] { return hit }
        let list = try await client.categories(section)
        categoryCache[section] = list
        return list
    }

    /// Visible channels of one group, or of all visible groups.
    func channels(_ category: String?) async throws -> [Playable] {
        if category == Self.favoritesGroup.id { return library.favourites.filter(\.isLive) }
        let key = category ?? "all"
        var list: [Playable]
        if let hit = channelCache[key] { list = hit } else {
            list = try await client.channels(category: category)
            channelCache[key] = list
        }
        if let category { list = library.arranged(channels: list, in: category) }
        let hidden = Set(library.hiddenChannels.map(\.id))
        guard !hidden.isEmpty || category == nil && library.hidesGroups else { return list }
        return list.filter { !hidden.contains($0.id) && (category != nil || !library.isHidden(.live, group: $0.group)) }
    }

    func titles(_ section: Catalogue, _ category: String?) async throws -> [Title] {
        let key = "\(section.rawValue)|\(category ?? "all")"
        func visible(_ list: [Title]) -> [Title] {
            category != nil || !library.hidesGroups ? list : list.filter { !library.isHidden(section, group: $0.group) }
        }
        if let hit = titleCache[key] { return visible(hit) }
        let list: [Title]
        if section == .series {
            list = try await client.series(category: category).map(Title.series)
        } else {
            list = try await client.movies(category: category).map(Title.movie)
        }
        titleCache[key] = list
        return visible(list)
    }

    func detail(_ title: Title) async throws -> TitleDetail {
        if let hit = detailCache[title.id] { return hit }
        let result: TitleDetail
        switch title {
        case .movie(let movie):
            let d = try await client.movieDetail(movie.streamID)
            result = TitleDetail(plot: d.plot, genre: d.genre, cast: d.cast, duration: d.duration,
                                 year: d.released.map { String($0.prefix(4)) }, backdrop: d.backdrop)
        case .series(let series):
            let d = try await client.seriesDetail(series.id)
            result = TitleDetail(plot: d.plot ?? series.plot, genre: d.genre, cast: d.cast,
                                 backdrop: d.backdrop, seasons: d.seasons)
        }
        detailCache[title.id] = result
        return result
    }

    // MARK: Profiles

    /// Runs `action`, after the PIN if there is one.
    func withPin(_ action: @escaping () -> Void) {
        if household.pin == nil || unlocked { action() } else { pinAsk = PinAsk(then: action) }
    }

    /// In a kids profile, asks for the PIN first.
    func guarded(_ action: @escaping () -> Void) { if profile.kids { withPin(action) } else { action() } }

    func choose(_ next: Profile) {
        if next.kids { enter(next) } else { withPin { self.unlocked = true; self.enter(next) } }
    }

    private func enter(_ next: Profile) {
        if next.kids { unlocked = false }
        if next.id != household.activeID {
            household.activate(next.id)
            saveHousehold()
            library = Self.stored(Self.libraryKey(account, next.id)) ?? Library()
            fence()
            startOver()
        }
        choosingProfile = false
        launching = false
    }

    private func startOver() {
        category = [:]
        drawer = nil
        guideTarget = nil
        page = .home
        finder = nil
        generation += 1
    }

    private func saveHousehold() { Self.store(household, "household") }

    /// A kids profile never opens without its limits, even with a playlist it hasn't seen before.
    private func fence() { if profile.kids, library.allowedGroups == nil { library.allowOnly(live: []) } }

    /// Changes the saved favourites of any profile, in use or not.
    private func edit(library id: String, _ edit: (inout Library) -> Void) {
        if id == household.activeID { change(edit); return }
        var other: Library = Self.stored(Self.libraryKey(account, id)) ?? Library()
        edit(&other)
        Self.store(other, Self.libraryKey(account, id))
    }

    func allowedGroups(of id: String) -> [String]? {
        let own = id == household.activeID ? library : Self.stored(Self.libraryKey(account, id)) ?? Library()
        return own.allowedGroups.map { $0.compactMap { $0.hasPrefix("live|") ? String($0.dropFirst(5)) : nil } }
    }

    /// Adds a profile, or changes one. Returns its ID, or nil if it can't be done.
    func saveProfile(_ id: String?, name: String, color: Int, kids: Bool, groups: [String]?) -> String? {
        var home = household
        let saved: String
        if let id {
            guard home.profiles.contains(where: { $0.id == id }) else { return nil }
            home.edit(id) { $0.name = name; $0.color = color; $0.kids = kids }
            saved = id
        } else {
            guard let new = home.add(name: name, color: color, kids: kids) else { return nil }
            saved = new.id
        }
        household = home
        saveHousehold()
        let limited = home.profiles.first { $0.id == saved }?.kids == true
        edit(library: saved) { $0.allowOnly(live: limited ? groups ?? [] : nil) }
        if saved == home.activeID { startOver() }
        return saved
    }

    func setPhoto(_ photo: ProfilePhoto.Ready, for id: String) {
        guard let old = household.profiles.first(where: { $0.id == id }) else { return }
        var new = old
        new.photo = photo.still
        new.step = photo.step
        new.stamp += 1
        // The file first: the picture on screen looks for it as soon as the profile changes.
        ProfilePhoto.keep(photo.strip, for: new, replacing: old)
        household.edit(id) { $0 = new }
        saveHousehold()
    }

    func removeProfile(_ id: String) -> Bool {
        guard let old = household.profiles.first(where: { $0.id == id }) else { return false }
        let wasActive = id == household.activeID
        guard household.remove(id) else { return false }
        for account in accounts { UserDefaults.standard.removeObject(forKey: Self.libraryKey(account, id)) }
        UserDefaults.standard.removeObject(forKey: SportsModel.key(id))
        ProfilePhoto.keep(nil, for: old, replacing: old)
        saveHousehold()
        if wasActive {
            library = Self.stored(Self.libraryKey(account, household.activeID)) ?? Library()
            startOver()
        }
        return true
    }

    func setPin(_ pin: String?) {
        household.setPin(pin)
        saveHousehold()
    }

    // MARK: Order

    func arrange(_ section: Catalogue, groups ids: [String]) {
        let original = (categoryCache[section] ?? []).filter { !library.isHidden(section, group: $0.id) }.map(\.id)
        change { $0.arrange(section, groups: ids, original: original) }
        hidingChanged = true
    }

    func arrange(channels ids: [String], in group: String) {
        if group == Self.favoritesGroup.id {
            change { $0.arrange(favouriteChannels: ids) }
        } else {
            let hidden = Set(library.hiddenChannels.map(\.id))
            let original = (channelCache[group] ?? []).map(\.id).filter { !hidden.contains($0) }
            change { $0.arrange(channels: ids, in: group, original: original) }
        }
        hidingChanged = true
    }

    // MARK: Hiding

    func setHidden(_ hidden: Bool, _ section: Catalogue, groups: [String]) {
        change { $0.setHidden(hidden, section, groups: groups) }
        if let open = category[section], library.isHidden(section, group: open) { category[section] = nil }
        hidingChanged = true
    }

    func setHidden(_ hidden: Bool, channel: Playable) {
        change { $0.setHidden(hidden, channel: channel) }
        finder = nil
        hidingChanged = true
    }

    /// Called when the panel closes, so pages reload once rather than after every switch.
    func applyHiding() {
        guard hidingChanged else { return }
        hidingChanged = false
        finder = nil
        generation += 1
    }

    // MARK: Sports

    /// The user's channels that carry a game, best first.
    func channels(for game: Game) async -> [ChannelMatch] {
        let version = "\(generation)|\(guideVersion)"
        if finder?.version != version {
            let task: Task<GameFinder?, Never>
            if let running = finderTask, running.version == version { task = running.task } else {
                let all = (try? await channels(nil)) ?? []
                let guide = guideFile
                task = Task.detached(priority: .utility) { all.isEmpty ? nil : GameFinder(channels: all, guide: guide) }
                finderTask = (version, task)
            }
            guard let built = await task.value else { return [] }
            finder = (version, built)
            matchCache = [:]
        }
        if let hit = matchCache[game.id] { return hit }
        guard let search = finder?.finder else { return [] }
        let liked = Set(library.favourites.map(\.id))
        let found = await Task.detached(priority: .utility) { search.channels(for: game, favourites: liked) }.value
        matchCache[game.id] = found
        return found
    }

    /// Plays one of a game's channels, with the others standing by.
    func watch(_ matches: [ChannelMatch], from match: ChannelMatch) {
        // Start with the chosen one, then the rest in order.
        let queue = [match.channel] + matches.filter { $0.id != match.id }.map(\.channel)
        playing = PlayRequest(queue: queue, index: 0, backups: true)
    }

    // MARK: Reminders

    func toggle(_ reminder: Reminder) { change { $0.toggle(reminder) } }

    /// Asked every few seconds. Anything that came due while nobody could see it waits here until it is over.
    func checkReminders() {
        let now = Date()
        if reminding { if now.timeIntervalSince(remindedAt) > 60 { reminding = false }; return }
        guard account != nil, !choosingProfile, pinAsk == nil, !addingPlaylist, !settingUp, !dozing, !library.reminders.isEmpty else { return }
        var next: Reminder?
        change { next = $0.takeDue(at: now, early: preferences.remindEarly) }
        guard let next else { return }
        // Already watching it.
        if let playing, !playing.multi, let channel = next.channel, library.recentChannels.first?.id == channel.id { return }
        due = next
        remindedAt = now
        reminding = true
    }

    /// Once per start: goes straight to the last channel, if that is switched on.
    func openLastChannel() {
        guard !started, account != nil, !choosingProfile else { return }
        started = true
        guard preferences.openLast, !Demo.isOn, link == nil, playing == nil, let last = library.recentChannels.first,
              !library.isHidden(channel: last), !library.hidesGroups || !library.isHidden(.live, group: last.group) else { return }
        Trail.risk(.lastChannel, for: 25)
        play(last)
    }

    // MARK: Backup

    func backup() -> Backup {
        var all = Backup(household: household, preferences: preferences)
        for profile in household.profiles {
            for account in accounts {
                let own: Library? = account.id == self.account?.id && profile.id == household.activeID ? library : Self.stored(Self.libraryKey(account, profile.id))
                if let own { all.shelves.append(Backup.shelf(account, profile.id, own)) }
            }
            all.sports[profile.id] = Self.stored(SportsModel.key(profile.id))
            all.moving[profile.id] = ProfilePhoto.strip(of: profile)
        }
        return all
    }

    /// Puts a backup in place of what is here. Returns what happened, in words.
    func restore(_ backup: Backup) -> String {
        let old = household, home = Household(restoring: backup.household, over: old)
        let kept = Set(home.profiles.map(\.id))
        let owned = backup.shelves.filter { kept.contains($0.profile) }.map { (shelf: $0, account: Backup.owner(of: $0, among: accounts)) }
        let found = Set(owned.compactMap { $0.account?.id })
        for account in accounts {
            for id in kept.union(old.profiles.map(\.id)) where found.contains(account.id) || !kept.contains(id) {
                UserDefaults.standard.removeObject(forKey: Self.libraryKey(account, id))
            }
        }
        for (shelf, account) in owned { if let account { Self.store(shelf.library, Self.libraryKey(account, shelf.profile)) } }
        for profile in old.profiles {
            UserDefaults.standard.removeObject(forKey: SportsModel.key(profile.id))
            ProfilePhoto.keep(nil, for: profile, replacing: profile)
        }
        for profile in home.profiles {
            if let choices = backup.sports[profile.id] { Self.store(choices, SportsModel.key(profile.id)) }
            if profile.step != nil, let strip = backup.moving[profile.id] { ProfilePhoto.keep(strip, for: profile, replacing: profile) }
        }
        household = home
        saveHousehold()
        let link = preferences.extraGuide
        setPreferences {
            $0 = backup.preferences
            if $0.extraGuide.isEmpty { $0.extraGuide = link }
        }
        library = Self.stored(Self.libraryKey(account, home.activeID)) ?? Library()
        fence()
        clearCaches()
        startOver()
        restores += 1
        let people = home.profiles.count == 1 ? "1 profile" : "\(home.profiles.count) profiles"
        let lost = owned.contains { $0.account == nil }
        return "Restored \(people)." + (lost ? " Favorites for a TV login that isn't on this Apple TV were left out." : "")
    }

    // MARK: Guide

    /// Channels by name, and what's on now or later by title.
    func searchGuide(_ query: String) async -> GuideSearch.Result {
        let version = "\(generation)|\(guideVersion)"
        if search?.version != version {
            let task: Task<GuideSearch, Never>
            if let running = searchTask, running.version == version { task = running.task } else {
                let all = (try? await channels(nil)) ?? []
                let guides = [guideFile, extraFile].compactMap { $0 }
                task = Task.detached(priority: .userInitiated) { GuideSearch(channels: all, guides: guides) }
                searchTask = (version, task)
            }
            let index = await task.value
            // A failed channel list leaves nothing to search: try again next time.
            if index.isEmpty { searchTask = nil } else { search = (version, index) }
        }
        guard let index = search?.index else { return GuideSearch.Result() }
        let liked = Set(library.favourites.map(\.id)), shift = preferences.guideShift
        return await Task.detached(priority: .userInitiated) { index.find(query, shift: shift, favourites: liked) }.value
    }

    /// Opens the guide at a channel, and at a time if one is given.
    func showInGuide(_ channel: Playable, at start: Date? = nil) {
        guideTarget = GuideTarget(channel: channel, start: start)
        page = .live
    }

    /// The provider's guide file first, then the channel's own listing, then the extra guide link.
    func guide(_ channel: Playable) async -> [Programme] {
        let now = Date(), shift = preferences.guideShift
        func usable(_ list: [Programme]?) -> [Programme]? {
            guard let list, list.contains(where: { $0.end > now }) else { return nil }
            return shift == 0 ? list : list.map { $0.shifted(hours: shift) }
        }
        if let hit = usable(guideFile?.programmes(id: channel.guideID, name: channel.title)) { return hit }
        var listing = guideCache[channel.streamID].flatMap { now.timeIntervalSince($0.fetched) < 900 ? $0.programmes : nil }
        if listing == nil {
            listing = try? await client.guide(channel: channel.streamID, limit: 40)
            // Remember empty answers too, so a channel without a guide is asked once, not on every pass.
            if let listing { guideCache[channel.streamID] = (now, listing) }
        }
        return usable(listing) ?? usable(extraFile?.programmes(id: channel.guideID, name: channel.title)) ?? []
    }

    func loadGuide(force: Bool = false) async {
        guard let account else { return }
        guard !Demo.isOn else { guideStatus = "Updated just now"; return }
        guideStatus = "Updating…"
        let result = await GuideLoader.load(makeClient(account), extra: preferences.extraGuide, force: force)
        guard self.account?.id == account.id else { return }
        guideFile = result.provider
        extraFile = result.extra
        guideCache = [:]
        guideVersion += 1
        let count = (result.provider?.channels.count ?? 0) + (result.extra?.channels.count ?? 0)
        guideStatus = count > 0
            ? "Updated \(Date().formatted(date: .omitted, time: .shortened)) · \(count) channels"
            : "No guide file from your provider. Asking channel by channel."
    }

    func streamURL(_ item: Playable, attempt: Int) -> URL? {
        try? client.streamURL(item, attempt: attempt, format: preferences.format)
    }

    // MARK: Playing

    func play(_ queue: [Playable], at index: Int, fromStart: Bool = false) {
        guard queue.indices.contains(index) else { return }
        playing = PlayRequest(queue: queue, index: index,
                              startAt: fromStart ? nil : library.resumeSeconds(queue[index]))
    }

    func play(_ item: Playable, fromStart: Bool = false) { play([item], at: 0, fromStart: fromStart) }

    func multiview(_ queue: [Playable], at index: Int) {
        guard queue.indices.contains(index) else { return }
        Trail.mark(.multiview)
        playing = PlayRequest(queue: queue, index: index, multi: true)
    }

    /// Closes the player. Live TV goes back to the guide, at the channel that was on.
    func leave(_ item: Playable?) {
        playing = nil
        if let item, item.isLive, !dozing { showInGuide(item) }
    }

    func setPlayer(_ edit: (inout PlayerSettings) -> Void) { setPreferences { edit(&$0.player) } }

    // MARK: Library

    func toggleFavourite(_ item: Playable) { change { $0.toggleFavourite(item) } }
    func watched(_ channel: Playable) { change { $0.watched(channel: channel) } }
    func forget(_ item: Playable) { change { $0.forget(item) } }
    func progress(_ item: Playable, seconds: Int, duration: Int) {
        change { $0.progress(item, seconds: seconds, duration: duration) }
    }

    private func change(_ edit: (inout Library) -> Void) {
        var next = library
        edit(&next)
        guard next != library else { return }
        library = next
        Self.store(next, Self.libraryKey(account, household.activeID))
    }
}

/// Logins live in the keychain. Some sideloading certificates come without keychain access;
/// there the app's own private preferences hold them, so nobody has to sign in at every start.
enum Keychain {
    private static let query: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "OdinTV", // The app's first name. Changing it would sign everyone out.
        kSecAttrAccount as String: "xtream",
    ]

    private static let standby = "logins"

    static func load() -> [Account] {
        var q = query
        q[kSecReturnData as String] = true
        var out: CFTypeRef?
        let found = SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess ? out as? Data : nil
        guard let data = found ?? UserDefaults.standard.data(forKey: standby) else { return [] }
        return (try? JSONDecoder().decode([Account].self, from: data)) ?? []
    }

    static func save(_ accounts: [Account]) {
        SecItemDelete(query as CFDictionary)
        UserDefaults.standard.removeObject(forKey: standby)
        guard !accounts.isEmpty, !Demo.isOn, let data = try? JSONEncoder().encode(accounts) else { return }
        var q = query
        q[kSecValueData as String] = data
        q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        if SecItemAdd(q as CFDictionary, nil) != errSecSuccess { UserDefaults.standard.set(data, forKey: standby) }
    }
}
