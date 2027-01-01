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
    /// First the list of sources that a Jellyfin server found. The player follows in its place.
    var choosing = false
    /// The source was just picked from that list by hand, so Thor doesn't leave it for being slow.
    var picked = false
}

/// A place in the guide to go to.
struct GuideTarget: Equatable {
    let channel: Playable
    /// Nil for what's on now.
    var start: Date?
}

enum Page: String, CaseIterable {
    /// Movies and shows share a page.
    case search, home, live, sports, favorites, recordings, discover, movies, settings
}

/// A title's or a game's page, asked for by a button that can't be a link because what it is about changes.
enum Going: Equatable { case title(Title), game(Game) }

/// The glass panel that slides over the right-hand side.
enum Drawer: Equatable {
    case categories(Catalogue)
    /// Choosing which categories, and which channels, are shown at all.
    case manage(Catalogue)
    /// Putting categories in order or, with a category, its channels. `at` is picked up right away.
    case arrange(Catalogue, Category?, at: String? = nil)
    /// Teams and leagues to follow; with a league path, that league's teams.
    case follow(String?)
    /// The leagues of a sport, to switch on and off.
    case leagues(String)
    /// Choosing the right guide for a channel by hand.
    case guide(Playable)
    /// The copies of a channel that were folded into one.
    case versions(Playable)
    /// What was on a channel, for playing it.
    case past(Playable)
}

@MainActor @Observable
final class AppModel {
    private(set) var accounts: [Account]
    private(set) var account: Account?
    /// What each provider says about its account, by account ID.
    private(set) var infos: [String: AccountInfo] = [:]
    private(set) var library: Library
    private(set) var preferences: Preferences { didSet { TimeOfDay.full = preferences.fullClock } }
    /// Trakt and Simkl.
    let tracker = Tracker()
    let recordings = Recordings()
    let sync = Sync()
    let titleStore = TitleStore()
    /// Rows for Home and Discover that others keep up to date.
    let lists = ListStore()
    /// The viewer's own Jellyfin server.
    let jelly = JellyfinHome()
    /// The one on screen, and the small picture in the guide. A recording may need the stream they use.
    @ObservationIgnored weak var player: PlayerModel?
    @ObservationIgnored weak var preview: GuidePreview?
    var playing: PlayRequest? { didSet { if playing != nil { dozing = false } } }
    var page: Page = Demo.page ?? .home { didSet { if page != oldValue { downwards = place(inMenu: page) > place(inMenu: oldValue); PageClock.changed = Date() } } }
    /// Whether the last change of page went down the menu, which is where the new one then comes from.
    @ObservationIgnored private(set) var downwards = true
    var drawer: Drawer?
    var going: Going?
    var addingPlaylist = false
    /// Counts the moves from the sidebar into the page.
    var entries = 0
    var guideTarget: GuideTarget?
    /// The sleep timer ended playback, so the guide's preview and reminders stay off until someone picks up the remote.
    private(set) var dozing = false
    @ObservationIgnored private var dozedAt = Date.distantPast
    private(set) var household: Household
    /// The "Who's watching?" screen is up.
    var choosingProfile = false
    /// That screen came up by itself, at the start.
    private(set) var launching = false
    /// The short launch animation is playing, over the way into the app.
    var entering = false
    /// It starts from the shield that setting up leaves in the middle of the screen, without Thor's name.
    private(set) var enteringBare = false
    /// The first setup is on screen. It stays until it is finished, whatever has been added by then.
    var welcoming = false
    /// The screen with the code for the phone.
    var settingUp = false
    /// The channel check is open.
    var checking4K = false
    /// A game's channels or one picked from the list, to be checked again. Nil for the check in Settings.
    var checkingThese: [Playable]?
    /// The list of what was checked is up.
    var checkedList = false
    /// The guided tour of what nobody would guess is on.
    var tutorial = false
    var pinAsk: PinAsk?
    /// The PIN was given, so going between the grown-ups' profiles doesn't ask again.
    @ObservationIgnored private var unlocked = false
    /// The page that has a step of its own to go back to before the sidebar, and a count of such steps.
    var stepPage: Page?
    /// The left menu has the highlight. A page that finishes loading meanwhile leaves it there.
    var menuOpen = false
    /// A page is putting other things on screen, and the highlight has to stay out of the left menu meanwhile.
    private(set) var rearranging = false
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
    /// The launch animation is still to come or playing.
    var opening = !Demo.isOn
    /// Counts the times Settings asked to see it.
    var introShows = 0
    /// Something picked on the home screen, waiting for the app to be ready for it.
    var link: URL?
    /// How the home screen row reaches its extension: nil until tried, empty when the certificate allows no way.
    var homeRowWay: String?
    var homeRowCount = 0

    struct PinAsk { let then: () -> Void }
    var profile: Profile { household.active }
    /// The category last opened on each page.
    var category: [Catalogue: String] = [:]

    /// A newer Thor than this one, and what changed in this one.
    var newVersion: NewVersion?
    /// The menu has just closed to a pill with the page's name.
    var named = false
    var versionNotes: [String] = []
    /// A live channel between two screens.
    @ObservationIgnored var carried: Carried?
    /// The live channel that was just watched, which the guide goes on playing with its sound.
    @ObservationIgnored var heard: Playable?
    /// The top of the guide as it was left.
    @ObservationIgnored var guideMemory: GuideMemory?
    /// Channels that come in parts, which can't be kept.
    @ObservationIgnored var unkept: Set<String> = []
    @ObservationIgnored private var categoryCache: [Catalogue: [Category]] = [:]
    @ObservationIgnored private var channelCache: [String: [Playable]] = [:]
    /// How many channels each group shows, and what that was counted from.
    @ObservationIgnored private var countCache: GroupCounts?
    @ObservationIgnored private var titleCache: [String: [Title]] = [:]
    @ObservationIgnored private var detailCache: [String: TitleDetail] = [:]
    /// What The Movie Database had to say.
    @ObservationIgnored private var extraCache: [String: TitleExtra] = [:]
    @ObservationIgnored private var hidingChanged = false
    /// The full channel list on its way. Home, Sports, search and the guide all want it right after a start.
    @ObservationIgnored private var allChannels: (round: Int, task: Task<[Playable], Error>)?
    /// The full lists of movies and of shows on their way.
    @ObservationIgnored private var allTitles: [String: (round: Int, task: Task<[Title], Error>)] = [:]
    @ObservationIgnored private var finder: (version: String, finder: GameFinder)?
    @ObservationIgnored private var finderTask: (version: String, task: Task<GameFinder?, Never>)?
    @ObservationIgnored private var matchCache: [String: [ChannelMatch]] = [:]
    /// Copies of each channel by its ID: from the lists that were opened, then from every channel there is.
    @ObservationIgnored private var copies: [String: [Playable]] = [:]
    @ObservationIgnored private var allCopies: (version: String, byID: [String: [Playable]])?
    @ObservationIgnored private var copyTask: (version: String, task: Task<[String: [Playable]]?, Never>)?
    /// Channels whose own listing could not be fetched, and when.
    @ObservationIgnored private var guideMissed: [String: Date] = [:]
    private(set) var copyRound = 0
    @ObservationIgnored private var search: (version: String, index: GuideSearch)?
    @ObservationIgnored private var searchTask: (version: String, task: Task<GuideSearch, Never>)?
    /// The guides of the playlists in use, the main one's first.
    @ObservationIgnored private var guideFiles: [(mark: String?, file: GuideFile)] = []
    @ObservationIgnored private var extraFile: GuideFile?
    @ObservationIgnored private var guideCache: [String: (fetched: Date, programmes: [Programme])] = [:]
    /// Changes whenever cached lists are thrown away, so visible pages reload.
    private(set) var generation = 0
    /// Changes whenever fresh guide data arrives.
    private(set) var guideVersion = 0
    private(set) var guideStatus = "Not loaded yet"
    /// Counts the times fetching the lists again behind the scenes brought something new. Pages take it over in place.
    private(set) var listRound = 0
    /// When the channels on screen were fetched.
    private(set) var listsUpdated: Date?
    /// By list: when it was fetched, and when it was last asked for again.
    @ObservationIgnored private var listDates: [String: Date] = [:]
    @ObservationIgnored private var listTries: [String: Date] = [:]
    /// Counts the times Thor came back on screen, and when that was.
    private(set) var visits = 0
    @ObservationIgnored private var openedAt = Date()
    @ObservationIgnored private var away = false

    enum Update { case idle, working, done, failed }
    /// Who didn't answer the last "Update".
    private(set) var updateTrouble: String?
    @ObservationIgnored private var silent: Set<String> = []
    @ObservationIgnored private var guideFailed = false
    /// How the menu's Update button is getting on.
    private(set) var update = Update.idle

    init() {
        let saved = Demo.isOn ? [Demo.account] : Keychain.load()
        let settings = Demo.isOn ? Demo.preferences : Self.stored("preferences") ?? Preferences()
        // Used one at a time, Thor starts with the default. Used as one, the main one stays: what is saved is kept with it.
        let chosen = settings.together ? nil : saved.first { Playlist.mark($0) == settings.defaultPlaylist }
        let active = chosen ?? saved.first { $0.id == UserDefaults.standard.string(forKey: "activePlaylist") } ?? saved.first
        var home = Demo.isOn ? Demo.household : Self.stored("household") ?? Household()
        if !Demo.isOn, home.dropUnusedMain(blank: { saved.allSatisfy { (Self.stored(Self.libraryKey($0, Household.first)) ?? Library()).isBlank } }) {
            Self.store(home, "household")
        }
        accounts = saved
        account = active
        household = home
        library = Demo.isOn ? Demo.library : Self.stored(Self.libraryKey(active, home.activeID)) ?? Library()
        preferences = settings
        TimeOfDay.full = settings.fullClock
        Agent.use(preferences.agent)
        choosingProfile = Demo.isOn ? Demo.showsProfiles : home.profiles.count > 1 || preferences.askProfile
        launching = choosingProfile
        if !Demo.isOn { page = startPage }
        settingUp = Demo.showsPhone
        guard !Demo.isOn else { return }
        attachJellyfin()
        fence()
        LiveRecorder.tidy()
        if !UserDefaults.standard.bool(forKey: "artMoved") {
            // Pictures were kept somewhere else before 3.3.31.
            UserDefaults.standard.set(true, forKey: "artMoved")
            URLCache.shared.removeAllCachedResponses()
        }
        // Installing a new version could pass for a crash and leave VLC on for good. AetherEngine is the default again, once.
        // A crash that Trail finds at this start still turns it off below.
        if !UserDefaults.standard.bool(forKey: "aetherDefault2") {
            UserDefaults.standard.set(true, forKey: "aetherDefault2")
            preferences.engine = .aether
            preferences.filmEngine = .aether
        }
        switch Trail.begin() {
        case .lastChannel?: preferences.openLast = false
        case .frameRate?: preferences.matchRate = false
        case .hdr?: preferences.hdr = false
        case .aether?: preferences.engine = .vlc
        case .aetherTitles?: preferences.filmEngine = .vlc
        // Only Multiview goes back to VLC, until the next version or until an engine is picked in Settings.
        case .aetherMultiview?: EngineMemory.failed("multiview"); EngineMemory.failed("multiview")
        case .fullLayer?: preferences.player.fullLayer = false
        case .speakers?: preferences.player.speakers = .off
        case .passthrough?: preferences.player.passthrough = false
        case .readAloud?: preferences.player.readAloud = false
        case .detail?: preferences.checks4K = false
        case .upscale?: preferences.player.upscale = .off
        case .rewind?: preferences.rewind = false
        case nil: break
        }
        // Matching the frame rate crashed every version up to 3.3.10, so it is switched off once. Switched on again, it stays on.
        if !UserDefaults.standard.bool(forKey: "rateReset") {
            UserDefaults.standard.set(true, forKey: "rateReset")
            preferences.matchRate = false
        }
        Self.store(preferences, "preferences")
    }

    private static func stored<T: Decodable>(_ key: String) -> T? {
        UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode(T.self, from: opened($0)) }
    }

    private static func store<T: Encodable>(_ value: T, _ key: String) {
        guard !Demo.isOn, let data = try? JSONEncoder().encode(value) else { return }
        UserDefaults.standard.set(packed(data), forKey: key)
    }

    /// An Apple TV closes any app whose settings add up to more than a megabyte. Long lists of favorites and channel orders,
    /// for each profile and each playlist, could get there, so large ones are kept compressed. JSON never starts like this.
    private static let packedMark = Data("THOR1".utf8)

    private static func packed(_ data: Data) -> Data {
        guard data.count > 65_536, let small = try? (data as NSData).compressed(using: .lzfse) else { return data }
        return packedMark + (small as Data)
    }

    private static func opened(_ data: Data) -> Data {
        guard data.starts(with: packedMark), let whole = try? (Data(data.dropFirst(packedMark.count)) as NSData).decompressed(using: .lzfse) else { return data }
        return whole as Data
    }

    /// Each playlist keeps its own favourites, because channel numbers mean nothing to another provider, and so does each profile.
    private static func libraryKey(_ account: Account?, _ profile: String) -> String {
        "library|\(account?.id ?? "")" + (profile == Household.first ? "" : "|\(profile)")
    }

    // MARK: Playlists

    var info: AccountInfo? { account.flatMap { infos[$0.id] } }
    /// The playlists used along with the main one.
    var others: [Account] { preferences.together && account != nil ? accounts.filter { $0.id != account?.id } : [] }
    /// Only the demo playlist is in use.
    /// There is something to watch: a TV provider, or a Jellyfin server alone.
    var ready: Bool { account != nil || !jelly.links.isEmpty }
    var needsSetup: Bool { welcoming || !ready }
    var isDemo: Bool { account?.server == Account.demo && others.isEmpty }
    /// Changes with the playlists in use.
    var lineup: String { ([account].compactMap { $0 } + others).map(\.id).joined(separator: "|") }

    /// What a playlist is called on screen. Never its address.
    func title(of account: Account) -> String {
        if let own = preferences.playlistNames[Playlist.mark(account)] { return own }
        if account.server == Account.demo { return "Demo" }
        return "Playlist \((accounts.firstIndex { $0.id == account.id } ?? 0) + 1)"
    }

    var defaultAccount: Account? { accounts.first { Playlist.mark($0) == preferences.defaultPlaylist } ?? account }

    func setDefault(_ one: Account) {
        setPreferences { $0.defaultPlaylist = Playlist.mark(one) }
        // The guide reads its groups again, in the new order.
        guideMemory = nil
        listRound += 1
    }

    func rename(_ one: Account, to name: String) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        setPreferences { $0.playlistNames[Playlist.mark(one)] = name.isEmpty ? nil : name }
        categoryCache = [:]
        guideMemory = nil
        listRound += 1
    }

    /// The guide's list of groups, one side for each playlist when they are used as one.
    func sides(_ groups: [Category]) -> [PlaylistSide] {
        guard !others.isEmpty, let account else { return [PlaylistSide(mark: nil, name: "", number: 1, runs: SectionRun.of(groups))] }
        return accounts.enumerated().map { i, one in
            let mark = one.id == account.id ? nil : Playlist.mark(one)
            let name = title(of: one), tail = " · \(name)"
            // Under its own playlist a group needn't say whose it is.
            let own = groups.filter { $0.id == Self.favoritesGroup.id || Playlist.split($0.id).mark == mark }
                .map { $0.name.hasSuffix(tail) ? Category(id: $0.id, name: String($0.name.dropLast(tail.count))) : $0 }
            return PlaylistSide(mark: mark, name: name, number: i + 1, runs: SectionRun.of(own))
        }
    }

    /// The guide's sides, with All in front of them when there is more than one playlist.
    func guideSides(_ groups: [Category]) -> [PlaylistSide] {
        let each = sides(groups)
        return each.count > 1 ? [PlaylistSide(all: each, favorites: Self.favoritesGroup.id)] + each : each
    }

    /// What was last picked in the guide's playlist menu. Not kept for the next start.
    @ObservationIgnored var sectionSide: String?

    /// The side that a group is on.
    func side(of group: String?) -> String {
        if let group, group != Self.favoritesGroup.id { return PlaylistSide.id(Playlist.split(group).mark) }
        return PlaylistSide.id(defaultAccount.flatMap { $0.id == account?.id ? nil : Playlist.mark($0) })
    }

    private func provider(_ account: Account, patience: TimeInterval = 45) -> any TVProvider {
        let session: URLSession = Demo.isOn ? Demo.session : .shared
        return account.isList ? M3UProvider(account: account, session: session) : XtreamClient(account: account, session: session, patience: patience)
    }

    /// The playlist something comes from. Things saved from another one keep working while it isn't in use.
    private func owner(_ mark: String?) -> Account? { mark == nil ? account : accounts.first { Playlist.mark($0) == mark } }

    private func client(_ mark: String? = nil) throws -> any TVProvider {
        guard let account = owner(mark) else { throw accounts.isEmpty ? XtreamError.noProvider : .badLogin }
        return provider(account)
    }

    /// Asks every playlist in use at the same time. One that fails is left out, unless they all do.
    private func ask<T>(_ question: @escaping (any TVProvider) async throws -> [T]) async throws -> [(mark: String?, name: String, list: [T])] {
        let main = try client()
        guard let account, !others.isEmpty else { return [(nil, "", try await question(main))] }
        var asked: [(mark: String?, name: String, provider: any TVProvider)] = [(nil, title(of: account), main)]
        // One that is down shouldn't keep the rest waiting for long.
        for other in others { asked.append((Playlist.mark(other), title(of: other), provider(other, patience: 15))) }
        var answers: [Int: Result<[T], Error>] = [:]
        await withTaskGroup(of: (Int, Result<[T], Error>).self) { group in
            for (i, one) in asked.enumerated() {
                group.addTask {
                    do { return (i, .success(try await question(one.provider))) } catch { return (i, .failure(error)) }
                }
            }
            for await (i, answer) in group { answers[i] = answer }
        }
        try Task.checkCancellation()
        let good = asked.enumerated().compactMap { i, one in (try? answers[i]?.get()).map { (mark: one.mark, name: one.name, list: $0) } }
        if good.isEmpty { _ = try answers[0]?.get() }
        return good
    }

    /// How many streams at once the playlist of a channel allows.
    func streamLimit(_ item: Playable) -> Int? { owner(item.source).flatMap { infos[$0.id]?.maxConnections } }

    /// A provider's movies and shows are switched on where it has some.
    private func showProvidersTitles() async {
        let movies = (try? await categories(.movies)) ?? [], series = (try? await categories(.series)) ?? []
        guard jellyfin == nil, !movies.isEmpty || !series.isEmpty else { return }
        setPreferences { $0.movies = $0.movies || !movies.isEmpty; $0.series = $0.series || !series.isEmpty }
    }

    func setTogether(_ on: Bool) {
        setPreferences { $0.together = on }
        fence()
        category = [:]
        clearCaches()
    }

    func signIn(_ candidate: Account, fromPhone: Bool = false) async throws {
        let fresh = try await provider(candidate).login()
        let first = account == nil && !welcoming
        if first, !fromPhone { comeIn() }
        accounts = accounts.filter { $0.id != candidate.id } + [candidate]
        Keychain.save(accounts)
        Sync.removed.remove(Backup.fingerprint(candidate.id))
        Sync.touched = Date()
        infos[candidate.id] = fresh
        if preferences.together, let account, account.id != candidate.id {
            // It joins the ones already there.
            fence()
            clearCaches()
        } else { use(candidate) }
        addingPlaylist = false
        // The first start does this for itself.
        if first { Task { await showProvidersTitles() } }
        guard fromPhone, !settingUp, !welcoming else { return }
        // On to the profiles, once the login screen has gone.
        try? await Task.sleep(for: .seconds(0.8))
        settingUp = true
    }

    /// The first setup is over.
    func finishSetup(still: Bool) {
        guard ready else { return }
        page = startPage
        choosingProfile = false
        enteringBare = true
        entering = preferences.animations && !still
        welcoming = false
        tutorial = !Demo.isOn
        testLog("Set up with \(account == nil ? "Jellyfin alone" : jellyfin == nil ? "a TV provider alone" : "a TV provider and Jellyfin")")
    }

    /// `stay` keeps the page on screen, for a change made in Settings.
    func use(_ next: Account?, stay: Bool = false) {
        account = next
        library = Self.stored(Self.libraryKey(next, household.activeID)) ?? Library()
        fence()
        category = [:]
        guideFiles = []
        extraFile = nil
        if !stay { page = startPage }
        UserDefaults.standard.set(next?.id, forKey: "activePlaylist")
        clearCaches()
    }

    /// The default, and straight away the one in use when they are used one at a time.
    func makePrimary(_ one: Account) {
        setDefault(one)
        if !preferences.together, one.id != account?.id { use(one, stay: true) }
    }

    /// One place up or down, in the menu, the guide and Settings.
    func move(_ one: Account, by step: Int) {
        guard let at = accounts.firstIndex(where: { $0.id == one.id }), accounts.indices.contains(at + step) else { return }
        accounts.swapAt(at, at + step)
        Keychain.save(accounts)
        // Playlists without a name of their own are numbered by their place.
        categoryCache = [:]
        guideMemory = nil
        listRound += 1
    }

    /// Signs a playlist in again with a changed login. What was saved with it stays with it.
    func replace(_ old: Account, with new: Account) async throws {
        let fresh = try await provider(new).login()
        // Already there as another playlist: that one is left as it is.
        guard new.id == old.id || !accounts.contains(where: { $0.id == new.id }) else { throw PlaylistThere() }
        guard let at = accounts.firstIndex(where: { $0.id == old.id }) else { return }
        let changed = accounts[at] != new, from = Playlist.mark(old), to = Playlist.mark(new)
        if new.id != old.id {
            for profile in household.profiles {
                if let shelf: Library = Self.stored(Self.libraryKey(old, profile.id)) {
                    Self.store(shelf, Self.libraryKey(new, profile.id))
                    UserDefaults.standard.removeObject(forKey: Self.libraryKey(old, profile.id))
                }
                for one in accounts {
                    let key = Self.libraryKey(one.id == old.id ? new : one, profile.id)
                    guard var saved: Library = Self.stored(key), saved.joined.contains(from) else { continue }
                    saved.remark(from, to: to)
                    Self.store(saved, key)
                }
            }
            setPreferences {
                if $0.defaultPlaylist == from { $0.defaultPlaylist = to }
                if let name = $0.playlistNames.removeValue(forKey: from) { $0.playlistNames[to] = name }
            }
        }
        accounts[at] = new
        Keychain.save(accounts)
        if new.id != old.id {
            Sync.removed.insert(Backup.fingerprint(old.id))
            Sync.removed.remove(Backup.fingerprint(new.id))
            Sync.touched = Date()
        }
        infos[old.id] = nil
        infos[new.id] = fresh
        guard changed else { return }
        // What was kept came from the login as it was.
        Kept.lists.delete()
        Kept.guide.delete()
        if account?.id == old.id { use(new, stay: true); return }
        library = Self.stored(Self.libraryKey(account, household.activeID)) ?? Library()
        guideFiles.removeAll { $0.mark == from }
        fence()
        category = [:]
        clearCaches()
    }

    /// Forgets a playlist, with its favourites. When it was the main one, another takes over if there is one.
    func removePlaylist(_ gone: Account) {
        let mark = Playlist.mark(gone), rest = accounts.filter { $0.id != gone.id }, wasMain = gone.id == account?.id
        for profile in household.profiles {
            if wasMain, let next = rest.first, var shared: Library = Self.stored(Self.libraryKey(gone, profile.id)),
               shared.joined.contains(Playlist.mark(next)) {
                // Everything saved while they were used as one is in the library of the main one.
                shared.promote(Playlist.mark(next))
                Self.store(shared, Self.libraryKey(next, profile.id))
            }
            UserDefaults.standard.removeObject(forKey: Self.libraryKey(gone, profile.id))
            for other in rest {
                guard var saved: Library = Self.stored(Self.libraryKey(other, profile.id)), saved.joined.contains(mark) else { continue }
                saved.drop(mark)
                Self.store(saved, Self.libraryKey(other, profile.id))
            }
        }
        accounts = rest
        testLog("Playlist removed, \(rest.count) left")
        infos[gone.id] = nil
        Keychain.save(accounts)
        Sync.removed.insert(Backup.fingerprint(gone.id))
        Sync.touched = Date()
        drawer = nil
        // Its guide can be a hundred megabytes. Another playlist's comes back by itself.
        Kept.lists.delete()
        Kept.guide.delete()
        if wasMain { use(rest.first); return }
        library = Self.stored(Self.libraryKey(account, household.activeID)) ?? Library()
        guideFiles.removeAll { $0.mark == mark }
        category = [:]
        clearCaches()
    }

    func refreshInfo() async {
        for one in [account].compactMap({ $0 }) + others {
            if let fresh = try? await provider(one).login() { infos[one.id] = fresh }
        }
    }

    /// Fetches everything again. An M3U list is read once and then kept, so that has to go too.
    func reload() async {
        await M3UShelf.shared.forget()
        // Lists saved before now only count when the provider can't be reached.
        UserDefaults.standard.set(Date(), forKey: Self.listsKey)
        clearCaches()
    }

    /// Deletes what is kept to load faster. The pages that are open fetch it again.
    func delete(_ what: [Kept]) async {
        await Task.detached { what.forEach { $0.delete() } }.value
        if what.contains(.lists) { await reload() }
    }

    // MARK: Automatic updates

    func wentAway() { away = true }

    /// When Thor was left for a trailer at YouTube.
    var trailerAt: Date?
    /// Coming back from one finds the title as it was left: no intro, and nobody is asked who's watching. Not for ever, though.
    var atTrailer: Bool { trailerAt.map { Date().timeIntervalSince($0) < 20 * 60 } == true }

    func cameBack() {
        guard away else { return }
        away = false
        trailerAt = nil
        openedAt = Date()
        visits += 1
        sync.wake()
        jelly.wake()
    }

    /// Fetches the guide and the lists again if they are older than Settings allows. Asked at every opening, and every few minutes after that.
    func keepUpToDate() async {
        guard account != nil else { return }
        // On its own, so that a page change or leaving Thor for a moment doesn't end it halfway.
        let lists = Task { await self.renewLists() }
        let now = Date()
        // What is in memory only reaches so far ahead, so it is read from disk again every few hours, whatever is set.
        let read = guideRead.map { now.timeIntervalSince($0) > 4 * 3600 } ?? true
        let due = preferences.guideRefresh.isDue(guideDate, opened: openedAt, now: now) && !Refresh.isResting(guideRead, opened: openedAt, now: now)
        if shownGuide != guideKey || read || due { await loadGuide() }
        await lists.value
    }

    private func isListDue(_ key: String) -> Bool {
        preferences.listRefresh.isDue(listDates[key], opened: openedAt) && !Refresh.isResting(listTries[key], opened: openedAt)
    }

    private func dated(_ key: String, _ date: Date) {
        listDates[key] = date
        if key == "channels|all" || listsUpdated == nil { listsUpdated = date }
    }

    /// The lists that are in memory, fetched again without anything on screen going away.
    private func renewLists() async {
        // With the full list there, the groups come out of it and needn't be fetched one by one.
        if channelCache["all"] != nil {
            for key in Array(listDates.keys) where key.hasPrefix("channels|") && key != "channels|all" {
                listDates[key] = nil
                channelCache[String(key.dropFirst(9))] = nil
            }
        }
        let due = listDates.keys.filter { isListDue($0) }.sorted()
        guard !due.isEmpty, account != nil, !Demo.isOn else { return }
        let round = generation, line = lineup, keeps = keepsLists
        // The addresses in an M3U list can change, and something that is playing may still need the old ones.
        guard keeps || playing == nil else { return }
        // A full list of movies or shows is fetched again when it is next asked for, which this mustn't count as having tried.
        for key in due where !key.hasPrefix("titles|") { listTries[key] = Date() }
        if !keeps { await M3UShelf.shared.forget() }
        var changed = false
        for key in due {
            // With several playlists their names are in it too.
            if let section = Catalogue.allCases.first(where: { key == groupsKey($0) }) {
                guard let new = try? await askGroups(section), new.whole, !new.list.isEmpty, round == generation else { continue }
                save(new.list, "\(line)|\(key)")
                dated(key, Date())
                let fresh = new.list.map { Category(id: $0[0], name: $0[1]) }
                if categoryCache[section] != fresh { categoryCache[section] = fresh; changed = true }
            } else if key.hasPrefix("channels|") {
                let id = String(key.dropFirst(9))
                guard let new = try? await askChannels(id == "all" ? nil : id), new.whole, !new.list.isEmpty, round == generation else { continue }
                let now = Date()
                if keeps { save(new.list, "\(line)|\(key)", at: now) }
                dated(key, now)
                if await take(new.list, key), round == generation { changed = true }
            }
        }
        guard round == generation else { return }
        // Films and series are asked for again when their page is next opened.
        titleCache = [:]
        detailCache = [:]
        extraCache = [:]
        if changed { listRound += 1 }
    }

    /// Puts a fresh list in place of the one in memory. Says whether it is any different.
    private func take(_ list: [Playable], _ key: String) async -> Bool {
        let round = generation, id = String(key.dropFirst(9)), old = channelCache[id]
        // Tens of thousands of channels are too many to compare on the main thread.
        let differs = await Task.detached(priority: .utility) { list != old }.value
        guard differs, round == generation else { return false }
        letGo(old)
        channelCache[id] = list
        await relink(from: list, round: round)
        return true
    }

    /// Going through tens of thousands of channels for the saved ones is done away from the main thread.
    private func relink(from list: [Playable], round: Int) async {
        let wanted = library.savedIDs
        guard !wanted.isEmpty else { return }
        let found = await Task.detached(priority: .userInitiated) {
            list.contains(where: { $0.link != nil || $0.archive != nil }) ? list.filter { wanted.contains($0.id) } : []
        }.value
        guard round == generation, !found.isEmpty else { return }
        change { $0.relink(from: found) }
    }

    /// Freeing a big guide or list takes long enough to be seen, so the last to hold it is not the main thread.
    private func letGo<T: Sendable>(_ old: T) {
        Task.detached(priority: .utility) {
            try? await Task.sleep(for: .seconds(2))
            withExtendedLifetime(old) {}
        }
    }

    private func save<T: Codable & Sendable>(_ list: T, _ name: String, at date: Date = Date()) { Task.detached(priority: .utility) { Kept.shelf.write(list, name, at: date) } }

    // MARK: Lists on disk

    private static let listsKey = "listsFrom"

    /// M3U lists hold addresses that change, so those are always fetched. The names of their groups are kept all the same.
    private var keepsLists: Bool { !Demo.isOn && !([account].compactMap { $0 } + others).contains(where: \.isList) }

    /// A list from disk at once, with a fresh one fetched behind the scenes when it is due.
    /// Only without one on disk is there waiting for the provider.
    private func kept<T: Codable & Sendable & Equatable>(_ key: String, isEmpty: @escaping (T) -> Bool, fetch: @escaping () async throws -> (list: T, whole: Bool),
                                             remember: @escaping (T) -> Void) async throws -> T {
        let round = generation, name = "\(lineup)|\(key)", fixed = keepsLists, keeps = fixed || key.hasPrefix("groups|") && !Demo.isOn
        func ask() async throws -> T {
            let (list, whole) = try await fetch()
            if whole, round == generation, !isEmpty(list) {
                remember(list)
                let now = Date()
                dated(key, now)
                if keeps { save(list, name, at: now) }
            }
            return list
        }
        guard keeps else { return try await ask() }
        let old = await Task.detached(priority: .userInitiated) { Kept.shelf.read(name, as: T.self) }.value
        try Task.checkCancellation()
        if let old, old.saved > UserDefaults.standard.object(forKey: Self.listsKey) as? Date ?? .distantPast {
            guard round == generation else { return old.list }
            remember(old.list)
            dated(key, old.saved)
            // An M3U list is read anew at every start anyway, and its groups with it.
            if isListDue(key) || !fixed {
                listTries[key] = Date()
                Task {
                    guard let new = try? await ask() else { return }
                    let differs = await Task.detached(priority: .utility) { new != old.list }.value
                    if differs, round == generation { listRound += 1 }
                }
            }
            return old.list
        }
        do { return try await ask() } catch {
            // The provider is down. What it had last time is better than an empty page.
            guard !(error is CancellationError), (error as? URLError)?.code != .cancelled, let old else { throw error }
            if let account { silent.insert(title(of: account)) }
            return old.list
        }
    }

    /// Channels, titles and the guide, all fresh from the provider.
    func updateAll() async {
        guard update != .working, ready else { return }
        update = .working
        updateTrouble = nil
        silent = []
        guideFailed = false
        await reload()
        let list = account == nil ? nil : try? await channels(nil)
        let worked: Bool
        if account == nil { worked = (try? await jelly.lists()) != nil } else { worked = Demo.isOn || list != nil }
        if worked, account != nil {
            await loadGuide(force: true)
            if guideFailed { silent.insert("the TV guide") }
            await refreshInfo()
        }
        if !silent.isEmpty { updateTrouble = "No answer from \(silent.sorted().joined(separator: " and ")). What was there before is still there." }
        update = worked && silent.isEmpty ? .done : .failed
        try? await Task.sleep(for: .seconds(5))
        if update != .working { update = .idle }
    }

    /// M3U addresses can change from day to day: gives everything the current ones.
    func refreshLinks() async {
        guard ([account].compactMap { $0 } + others).contains(where: \.isList) else { return }
        _ = try? await channels(nil)
    }

    func setPreferences(_ edit: (inout Preferences) -> Void) {
        let old = preferences
        edit(&preferences)
        Sync.touched = Date()
        if preferences.guideShift != old.guideShift { guideVersion += 1 }
        if preferences.agent != old.agent { Agent.use(preferences.agent) }
        if preferences.guideSpan != old.guideSpan || preferences.guideRefresh != old.guideRefresh || preferences.listRefresh != old.listRefresh {
            let read = preferences.guideSpan != old.guideSpan || rereads
            rereads = read
            retiming?.cancel()
            // Reading a large guide takes a moment, so not for every choice on the way to the right one.
            retiming = Task {
                try? await Task.sleep(for: .seconds(1.5))
                guard !Task.isCancelled else { return }
                rereads = false
                if read { await loadGuide() }
                await keepUpToDate()
            }
        }
        if page == .movies || page == .discover, !showsTitles { page = .home }
        Self.store(preferences, "preferences")
    }

    private var startPage: Page { Page(rawValue: preferences.startPage.rawValue).flatMap { preferences.menuOff.contains($0.rawValue) || needsChannels($0) ? nil : $0 } ?? .home }

    /// With a Jellyfin server alone there is nothing on these.
    private func needsChannels(_ page: Page) -> Bool { account == nil && (page == .live || page == .recordings) }

    /// Whether a page is in the menu. The one that is open always is, or there would be no way back to it.
    /// Discover is part of Movies & TV now, and recordings are on Home and in Settings.
    func inMenu(_ page: Page) -> Bool { page == self.page || page != .discover && page != .recordings && !preferences.menuOff.contains(page.rawValue) && !needsChannels(page) }

    /// The pages in the menu above Settings, in the viewer's order.
    var menuParts: [MenuPart] {
        MenuPart.whole(preferences.menuOrder).filter { part in
            switch part {
            case .home: return true
            case .movies: return showsTitles
            case .discover: return showsTitles && inMenu(.discover)
            default: return Page(rawValue: part.rawValue).map { inMenu($0) } ?? false
            }
        }
    }

    /// Settings comes after all the others.
    private func place(inMenu page: Page) -> Int {
        MenuPart.whole(preferences.menuOrder).firstIndex { $0.rawValue == page.rawValue } ?? MenuPart.allCases.count
    }

    /// Whether this kind of thing is part of the app at all right now.
    func shows(_ kind: Playable.Kind) -> Bool {
        switch kind {
        case .live: return true
        case .movie: return preferences.movies && !profile.kids
        case .series, .episode: return preferences.series && !profile.kids
        }
    }

    /// Whether there is a page for movies and shows.
    var showsTitles: Bool { shows(.movie) || shows(.series) }

    func clearCaches() {
        copies = [:]; allCopies = nil; countCache = nil
        categoryCache = [:]; channelCache = [:]; titleCache = [:]; detailCache = [:]; extraCache = [:]; guideCache = [:]; guideMissed = [:]
        listDates = [:]; listTries = [:]; listsUpdated = nil
        jelly.forgetLists()
        generation += 1
    }

    /// Movies and shows come from somewhere else now, or there are others. Channels stay as they are.
    func titlesMoved() {
        detailCache = [:]
        extraCache = [:]
        listRound += 1
    }

    // MARK: Catalogue

    /// The guide group made of the user's own favorite channels.
    static let favoritesGroup = Category(id: "favorites", name: "Favorites")

    /// What the category lists offer: the visible ones, with favorite channels first for live TV.
    func groups(_ section: Catalogue) async throws -> [Category] {
        var visible = library.arranged(section, try await categories(section).filter { !library.isHidden(section, group: $0.id) })
        if section == .live, !others.isEmpty, let first = defaultAccount, first.id != account?.id {
            let mark = Playlist.mark(first)
            visible = visible.filter { Playlist.split($0.id).mark == mark } + visible.filter { Playlist.split($0.id).mark != mark }
        }
        let starred = section == .live && library.favourites.contains(where: \.isLive)
        return starred ? [Self.favoritesGroup] + visible : visible
    }

    /// Every category, hidden ones included.
    func categories(_ section: Catalogue) async throws -> [Category] {
        if section != .live, jellyfin != nil { return try await jelly.lists().groups[section] ?? [] }
        func named(_ list: [Category]) -> [Category] { list.map { library.name(section, $0) } }
        if let hit = categoryCache[section] { return named(hit) }
        let names: [[String]] = try await kept(groupsKey(section), isEmpty: \.isEmpty) {
            try await self.askGroups(section)
        } remember: { self.categoryCache[section] = $0.map { Category(id: $0[0], name: $0[1]) } }
        return named(names.map { Category(id: $0[0], name: $0[1]) })
    }

    private func groupsKey(_ section: Catalogue) -> String {
        "groups|\(section)" + (others.isEmpty ? "" : "|" + ([account].compactMap { $0 } + others).map { title(of: $0) }.joined(separator: "|"))
    }

    private func askGroups(_ section: Catalogue) async throws -> (list: [[String]], whole: Bool) {
        let parts = try await ask { try await $0.categories(section) }
        var list = Playlist.merge(parts).map { [$0.id, $0.name] }
        let lost = unanswered(parts.map(\.mark))
        if !lost.isEmpty {
            // What a playlist that didn't answer had before stays, and isn't saved over with nothing.
            let old = Kept.shelf.read("\(lineup)|\(groupsKey(section))", as: [[String]].self)?.list ?? []
            list += old.filter { Playlist.split($0[0]).mark.map(lost.contains) ?? false }
        }
        // Without the main one it isn't worth remembering.
        return (list, parts.contains { $0.mark == nil })
    }

    private func askChannels(_ category: String?) async throws -> (list: [Playable], whole: Bool) {
        if let category {
            let (mark, id) = Playlist.split(category)
            let list = try await client(mark).channels(category: id)
            return (mark == nil ? list : list.map { $0.from(mark) }, true)
        }
        let parts = try await ask { try await $0.channels(category: nil) }
        // Every channel of a second playlist gets its mark: tens of thousands of them are too many for the main thread.
        var list = await Task.detached(priority: .userInitiated) { parts.flatMap { part in part.mark == nil ? part.list : part.list.map { $0.from(part.mark) } } }.value
        let lost = unanswered(parts.map(\.mark))
        if !lost.isEmpty {
            var old = channelCache["all"]
            if old == nil {
                let name = "\(lineup)|channels|all"
                old = await Task.detached(priority: .userInitiated) { Kept.shelf.read(name, as: [Playable].self)?.list }.value
            }
            list += (old ?? []).filter { $0.source.map(lost.contains) ?? false }
        }
        return (list, parts.contains { $0.mark == nil })
    }

    /// The marks of the playlists that gave no answer. Their names are noted, for "Update" to tell.
    private func unanswered(_ answered: [String?]) -> Set<String> {
        if !answered.contains(nil), let account { silent.insert(title(of: account)) }
        let gone = others.filter { !answered.contains(Playlist.mark($0)) }
        silent.formUnion(gone.map { title(of: $0) })
        return Set(gone.map(Playlist.mark))
    }

    /// Visible channels of one group, or of all visible groups.
    func channels(_ category: String?) async throws -> [Playable] {
        if category == Self.favoritesGroup.id { return favouriteChannels }
        var whole: [Playable] = []
        // A group is picked out of the full list once that is there, so going through them asks nobody.
        if let category, let all = channelCache["all"] {
            whole = await Task.detached(priority: .userInitiated) { all.filter { $0.group == category || $0.also?.contains(category) == true } }.value
        }
        if whole.isEmpty {
            if let hit = channelCache[category ?? "all"] { whole = hit } else if category == nil { whole = try await everyChannel() } else { whole = try await fetchChannels(category) }
        }
        // A full list can be tens of thousands long, so going through it is kept off the main thread.
        let own = library
        let list = await Task.detached(priority: .userInitiated) { Self.visible(whole, in: category, own) }.value
        // The full list is for searching in, where every copy counts.
        guard category != nil else { return list }
        guard preferences.fold else { return own.renamed(list) }
        let picks = visiblePicks, splits = library.splits, all = list, measured = Sharpness.measured
        let entries = await Task.detached(priority: .userInitiated) { ChannelFold.fold(all, picks: picks, splits: splits, measured: measured) }.value
        for entry in entries where entry.versions.count > 1 { for one in entry.versions { copies[one.id] = entry.versions } }
        return own.renamed(entries.map(\.shown))
    }

    /// How many categories and channels a playlist in use has, for its card in Settings. Nil for one that isn't in use, or while there is no list.
    func size(of one: Account) async -> (groups: Int, channels: Int)? {
        let mark = one.id == account?.id ? nil : Playlist.mark(one)
        guard one.id == account?.id || others.contains(where: { $0.id == one.id }) else { return nil }
        guard let groups = try? await categories(.live) else { return nil }
        var all = channelCache["all"]
        if all == nil { all = try? await everyChannel() }
        guard let all else { return nil }
        let channels = await Task.detached(priority: .userInitiated) { all.reduce(0) { $0 + ($1.source == mark ? 1 : 0) } }.value
        return (groups.filter { Playlist.split($0.id).mark == mark }.count, channels)
    }

    private struct GroupCounts: Codable, Sendable {
        /// What the viewer hides, picks and folds, and when the channels were fetched.
        let choices: String, list: Int
        let counts: [String: Int]
    }

    /// How many channels each group shows. Kept on the Apple TV, and counted again only when the lists were refreshed or something was hidden or picked.
    /// The full list isn't fetched for it: until that is there, the numbers from last time stand.
    func channelCounts() async -> [String: Int] {
        let own = library, folds = preferences.fold, picks = visiblePicks, splits = library.splits, round = generation, name = "\(lineup)|counts"
        var parts: [String] = ["\(folds)"]
        parts.append(own.hiddenChannels.map(\.id).sorted().joined(separator: ","))
        parts.append(own.hiddenGroups.sorted().joined(separator: ","))
        parts.append(own.allowedGroups?.sorted().joined(separator: ",") ?? "all")
        parts.append(own.guides.map { "\($0.key)=\($0.value)" }.sorted().joined(separator: ","))
        parts.append(picks.map(\.id).joined(separator: ","))
        parts.append(splits.sorted().joined(separator: ","))
        let choices = parts.joined(separator: "|")
        if countCache == nil, !Demo.isOn {
            let old = await Task.detached(priority: .userInitiated) { Kept.shelf.read(name, as: GroupCounts.self)?.list }.value
            guard round == generation else { return [:] }
            if countCache == nil { countCache = old }
        }
        func shown(_ one: GroupCounts?) -> [String: Int] {
            guard var counts = one?.counts else { return [:] }
            counts[Self.favoritesGroup.id] = favouriteChannels.count
            return counts
        }
        let known = countCache.flatMap { $0.choices == choices ? $0 : nil }
        guard channelCache["all"] != nil, let list = listDates["channels|all"].map({ Int($0.timeIntervalSince1970) }) else { return shown(known) }
        if let known, known.list == list { return shown(known) }
        guard let all = try? await channels(nil) else { return shown(known) }
        let counts = await Task.detached(priority: .utility) {
            Dictionary(grouping: all.filter { $0.group != nil }) { $0.group ?? "" }
                .mapValues { folds ? ChannelFold.fold($0, picks: picks, splits: splits).count : $0.count }
        }.value
        let new = GroupCounts(choices: choices, list: list, counts: counts)
        guard round == generation else { return shown(new) }
        countCache = new
        if !Demo.isOn { save(new, name) }
        return shown(new)
    }

    /// The full list, fetched once however many ask for it at the same time.
    private func everyChannel() async throws -> [Playable] {
        if let running = allChannels, running.round == generation { return try await running.task.value }
        let round = generation, task = Task { try await self.fetchChannels(nil) }
        allChannels = (round, task)
        defer { if allChannels?.round == round { allChannels = nil } }
        return try await task.value
    }

    private func fetchChannels(_ category: String?) async throws -> [Playable] {
        let key = category ?? "all", round = generation
        let list: [Playable] = try await kept("channels|\(key)", isEmpty: \.isEmpty) {
            try await self.askChannels(category)
        } remember: { self.channelCache[key] = $0 }
        await relink(from: list, round: round)
        return list
    }

    /// In the viewer's order, with the guides chosen by hand, and without what is hidden.
    private nonisolated static func visible(_ all: [Playable], in category: String?, _ library: Library) -> [Playable] {
        var list = all
        if !library.guides.isEmpty {
            // A guide chosen by hand counts everywhere the guide is used, search and sports included.
            let chosen = library.guides
            list = list.map { item in
                guard let id = chosen[item.id] else { return item }
                var copy = item
                copy.guideID = id
                return copy
            }
        }
        if let category { list = library.arranged(channels: list, in: category) }
        let hidden = Set(library.hiddenChannels.map(\.id))
        guard !hidden.isEmpty || category == nil && library.hidesGroups else { return list }
        return list.filter { !hidden.contains($0.id) && (category != nil || !library.isHidden(.live, group: $0.group)) }
    }

    // MARK: Copies of a channel

    /// Pages reload when the panel closes, as with hiding.
    func toggleFold() {
        setPreferences { $0.fold.toggle() }
        hidingChanged = true
    }

    /// A pick never brings back something hidden, or something a kids profile doesn't see.
    private var visiblePicks: [Playable] { library.picks.filter { !library.isHidden(channel: $0) && (!library.hidesGroups || !library.isHidden(.live, group: $0.group)) } }

    /// All copies of a channel, sharpest first. Just the channel itself when there are none, or when folding is off.
    func versions(of channel: Playable) -> [Playable] {
        _ = copyRound
        guard preferences.fold, channel.isLive, !library.splits.contains(channel.id) else { return [channel] }
        return library.renamed(allCopies?.byID[channel.id] ?? copies[channel.id] ?? [channel])
    }

    /// Looks through every channel, other groups and playlists included.
    func findCopies() async {
        guard preferences.fold else {
            // The full list is still wanted, for the groups to come out of.
            if channelCache["all"] == nil { _ = try? await everyChannel() }
            return
        }
        let version = "\(generation)|\(listRound)|\(library.splits.hashValue)|\(library.hiddenChannels.count)|\(library.hiddenGroups.count)|\(Sharpness.turn)"
        guard allCopies?.version != version else { return }
        let task: Task<[String: [Playable]]?, Never>
        if let running = copyTask, running.version == version { task = running.task } else {
            // Noted before the list is there, so that whoever asks meanwhile waits for this one.
            task = Task {
                let all = (try? await self.channels(nil)) ?? [], splits = self.library.splits, measured = Sharpness.measured
                guard !all.isEmpty else { return nil }
                return await Task.detached(priority: .utility) {
                    var byID: [String: [Playable]] = [:]
                    for entry in ChannelFold.fold(all, splits: splits, measured: measured) where entry.versions.count > 1 { for one in entry.versions { byID[one.id] = entry.versions } }
                    return byID
                }.value
            }
            copyTask = (version, task)
        }
        let answer = await task.value
        if copyTask?.version == version { copyTask = nil }
        // A playlist without any copies is an answer too, and needn't be gone through again. Only no channels at all is none.
        guard let found = answer, allCopies?.version != version else { return }
        allCopies = (version, found)
        copyRound += 1
    }

    private func folded(_ list: [Playable]) -> [Playable] {
        guard preferences.fold, list.count > 1 || !library.picks.isEmpty else { return list }
        return ChannelFold.fold(list, picks: visiblePicks, splits: library.splits, sharpest: false, measured: Sharpness.measured).map(\.shown)
    }

    var favouriteChannels: [Playable] { folded(library.favourites.filter(\.isLive)) }
    var recentChannels: [Playable] { folded(library.recentChannels) }
    func isFavourite(_ item: Playable) -> Bool { item.remote != nil ? jelly.own.isFavourite(item) : versions(of: item).contains(where: library.isFavourite) }

    /// Plays this version from now on. Nil goes back to the sharpest.
    func pick(_ version: Playable?, of channel: Playable) { change { $0.pick(version, among: versions(of: channel) + [channel]) } }

    func split(_ channel: Playable) {
        let all = versions(of: channel)
        change { $0.split(all) }
        forgetCopies()
    }

    func unsplit(_ channel: Playable) async {
        let all = (try? await channels(nil)) ?? []
        let entry = await Task.detached { ChannelFold.fold(all).first { $0.versions.contains { $0.id == channel.id } } }.value
        change { $0.unsplit(entry?.versions ?? [channel]) }
        forgetCopies()
    }

    private func forgetCopies() {
        copies = [:]
        allCopies = nil
        Task { await findCopies() }
    }

    /// Where a version is from: its group, and its playlist when there are several.
    func place(of channel: Playable) -> String {
        let group = categoryCache[.live]?.first { $0.id == channel.group }?.name
        let playlist = others.isEmpty ? nil : owner(channel.source).map { title(of: $0) }
        return [group, playlist].compactMap { $0 }.joined(separator: " · ")
    }

    /// The titles of a Jellyfin server. One can be in several of its groups, and stays as long as one of them is shown.
    private func ownTitles(_ section: Catalogue, _ category: String?) async throws -> [Title] {
        let lists = try await jelly.lists(), all = lists.titles[section] ?? []
        if let category {
            let byID = lists.byID[section] ?? [:]
            return (lists.members[category] ?? []).compactMap { byID[$0] }
        }
        guard library.hidesGroups else { return all }
        let shown = Set((lists.groups[section] ?? []).filter { !library.isHidden(section, group: $0.id) }.flatMap { lists.members[$0.id] ?? [] })
        return all.filter { shown.contains($0.id) }
    }

    func titles(_ section: Catalogue, _ category: String?) async throws -> [Title] {
        if section != .live, jellyfin != nil { return try await ownTitles(section, category) }
        let key = "\(section.rawValue)|\(category ?? "all")"
        func visible(_ list: [Title]) -> [Title] {
            category != nil || !library.hidesGroups ? list : list.filter { !library.isHidden(section, group: $0.group) }
        }
        if let hit = titleCache[key] { return visible(hit) }
        let round = generation
        func some(_ provider: any TVProvider, _ id: String?) async throws -> [Title] {
            section == .series ? try await provider.series(category: id).map(Title.series) : try await provider.movies(category: id).map(Title.movie)
        }
        func marked(_ list: [Title], _ mark: String?) -> [Title] {
            guard let mark else { return list }
            return list.map {
                switch $0 {
                case .movie(let m): return .movie(m.from(mark))
                case .series(let s): return .series(s.from(mark))
                }
            }
        }
        let list: [Title]
        @Sendable func keeping(_ title: Title) -> KeptTitle {
            switch title {
            case .movie(let m): return KeptTitle(m)
            case .series(let s): return KeptTitle(s)
            }
        }
        @Sendable func restored(_ one: KeptTitle) -> Title? { one.movie.map(Title.movie) ?? one.series.map(Title.series) }
        if let category {
            let (mark, id) = Playlist.split(category)
            list = marked(try await some(try client(mark), id), mark)
        } else if let running = allTitles[key], running.round == generation {
            list = try await running.task.value
        } else {
            // The page and its rows ask at the same moment, and a full list is tens of megabytes: it is fetched once for all of them.
            // Kept on disk like the channels, so it is there at once the next time.
            let task = Task<[Title], Error> {
                let saved: [KeptTitle] = try await self.kept("titles|\(key)", isEmpty: \.isEmpty) {
                    let parts = try await self.ask { try await some($0, nil) }
                    var list = parts.flatMap { marked($0.list, $0.mark) }.map(keeping)
                    let lost = self.unanswered(parts.map(\.mark))
                    if !lost.isEmpty {
                        // What a playlist that didn't answer had before stays.
                        let name = "\(self.lineup)|titles|\(key)"
                        let old = await Task.detached(priority: .userInitiated) { Kept.shelf.read(name, as: [KeptTitle].self)?.list }.value ?? []
                        list += old.filter { ($0.movie?.source ?? $0.source).map(lost.contains) ?? false }
                    }
                    return (list, parts.contains { $0.mark == nil })
                } remember: { self.titleCache[key] = $0.compactMap(restored) }
                return saved.compactMap(restored)
            }
            allTitles[key] = (round, task)
            defer { if allTitles[key]?.round == round { allTitles[key] = nil } }
            list = try await task.value
        }
        if round == generation { titleCache[key] = list }
        return visible(list)
    }

    /// The year at the start of "2010-07-16".
    private static func year(_ date: String?) -> String? { date.map { String($0.prefix(4)) }.flatMap { Int($0) == nil ? nil : $0 } }

    func detail(_ title: Title) async throws -> TitleDetail {
        if let hit = detailCache[title.id] { return hit }
        let round = generation
        if title.remote != nil {
            let found = try await jelly.detail(title)
            if round == generation { detailCache[title.id] = found.detail; extraCache[title.id] = found.extra }
            return found.detail
        }
        let result: TitleDetail
        switch title {
        case .movie(let movie):
            let d = try await client(movie.source).movieDetail(movie.streamID)
            result = TitleDetail(plot: d.plot, genre: d.genre, cast: d.cast, duration: d.duration,
                                 year: Self.year(d.released), backdrop: d.backdrop, tmdb: d.tmdb,
                                 director: d.director, country: d.country, age: d.age, badges: d.badges, trailer: d.trailer)
        case .series(let series):
            let d = try await client(series.source).seriesDetail(series.id)
            result = TitleDetail(plot: d.plot ?? series.plot, genre: d.genre, cast: d.cast, duration: d.minutes.map { "\($0) min" }, year: Self.year(d.released),
                                 backdrop: d.backdrop, tmdb: d.tmdb, seasons: d.seasons, director: d.director, trailer: d.trailer)
        }
        if round == generation { detailCache[title.id] = result }
        return result
    }

    /// More about a title, where this version of Thor has a key for The Movie Database. By the number the provider sends, or else by its name.
    func extra(_ title: Title, _ detail: TitleDetail?) async -> TitleExtra? {
        if let hit = extraCache[title.id] { return hit }
        guard title.remote == nil, let key = MovieDatabase.key, !isDemo else { return nil }
        let round = generation
        func ask(_ url: URL?) async -> Data? {
            guard let url, let answer = try? await URLSession.shared.data(for: URLRequest(url: url, timeoutInterval: 10)),
                  (answer.1 as? HTTPURLResponse)?.statusCode == 200 else { return nil }
            return answer.0
        }
        let series: Bool
        if case .series = title { series = true } else { series = false }
        var number = detail?.tmdb
        if number == nil {
            let name = Watched.name(title.name), year = name.year ?? detail?.year.flatMap { Int($0) }
            number = await ask(MovieDatabase.search(name.title, year: year, series: series, key: key)).flatMap { MovieDatabase.pick($0, title: name.title, year: year) }
        }
        guard let number, let data = await ask(MovieDatabase.about(number, series: series, key: key)), let found = MovieDatabase.read(data) else { return nil }
        if round == generation { extraCache[title.id] = found }
        return found
    }

    /// What to call something at Trakt and Simkl. Nil for live TV.
    func watched(as item: Playable) async -> Watched? {
        // Episodes bring everything along. For a film the provider is asked, unless its page was just open.
        guard item.kind == .movie, item.tmdb == nil else { return Watched(item) }
        let more = try? await detail(.movie(item))
        return Watched(item, tmdb: more?.tmdb, year: more?.year.flatMap { Int($0) }.flatMap { $0 > 1870 ? $0 : nil })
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

    /// Thor is being left. If it always asks who's watching, the profiles are up already when it comes back.
    func askAgain() {
        guard preferences.askProfile, ready, !welcoming, !Demo.isOn, !addingPlaylist, !settingUp else { return }
        // At once: a player still sliding away would be the first thing on screen next time.
        var quick = Transaction()
        quick.disablesAnimations = true
        withTransaction(quick) {
            playing = nil
            drawer = nil
            pinAsk = nil
            reminding = false
            entering = false
            choosingProfile = true
        }
        // As after a fresh start: Back leaves Thor, the PIN is needed again, and the last channel may open again.
        launching = true
        unlocked = false
        started = false
    }

    private func enter(_ next: Profile) {
        if next.kids { unlocked = false }
        if next.id != household.activeID {
            // Right after a start the long one has just played.
            if !launching { comeIn() }
            household.activate(next.id)
            saveHousehold()
            library = Self.stored(Self.libraryKey(account, next.id)) ?? Library()
            fence()
            attachJellyfin()
            startOver()
        }
        choosingProfile = false
        launching = false
    }

    private func comeIn() {
        enteringBare = false
        entering = preferences.intro && preferences.animations && !UIAccessibility.isReduceMotionEnabled
    }

    private func startOver() {
        category = [:]
        drawer = nil
        guideTarget = nil
        page = startPage
        finder = nil
        generation += 1
    }

    private func saveHousehold() { Self.store(household, "household"); Sync.touched = Date() }

    /// A kids profile never opens without its limits, even with a playlist it hasn't seen before.
    /// The first time playlists are used together, what was saved for each comes along.
    private func fence() {
        if profile.kids, library.allowedGroups == nil { library.allowOnly(live: []) }
        for other in others where !library.joined.contains(Playlist.mark(other)) {
            let saved: Library = Self.stored(Self.libraryKey(other, household.activeID)) ?? Library()
            change { $0.absorb(saved, from: Playlist.mark(other)) }
        }
    }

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
        home.dropUnusedMain(blank: { accounts.allSatisfy { (Self.stored(Self.libraryKey($0, Household.first)) ?? Library()).isBlank } })
        household = home
        saveHousehold()
        let limited = home.profiles.first { $0.id == saved }?.kids == true
        edit(library: saved) { $0.allowOnly(live: limited ? groups ?? [] : nil) }
        if saved == home.activeID { attachJellyfin(); startOver() }
        return saved
    }

    /// Called right before a page swaps what holds the highlight. The menu's edge could catch it otherwise, and open the menu.
    func rearrange() {
        guard !rearranging else { return }
        rearranging = true
        Task {
            try? await Task.sleep(for: .milliseconds(400))
            rearranging = false
        }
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
        tracker.forget(profile: id)
        jelly.keep(nil, for: id)
        lists.forget(id)
        ProfilePhoto.keep(nil, for: old, replacing: old)
        saveHousehold()
        if wasActive {
            library = Self.stored(Self.libraryKey(account, household.activeID)) ?? Library()
            fence()
            attachJellyfin()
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
        // The list shows one copy of each channel. The order is kept for the copy that belongs to the group.
        let members = Set((group == Self.favoritesGroup.id ? library.favourites : channelCache[group] ?? []).map(\.id))
        let ids = ids.map { id in members.contains(id) ? id : (copies[id] ?? allCopies?.byID[id])?.first { members.contains($0.id) }?.id ?? id }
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

    /// Renames a group, or goes back to the provider's name with an empty one.
    func rename(group: Category, to name: String) {
        change { $0.rename(.live, group: group.id, was: group.name, to: name) }
        hidingChanged = true
    }

    /// The same for a channel and all its copies. Returns what it is called now.
    func rename(channel: Playable, to name: String) -> String {
        let was = library.channelNames[channel.id]?.was ?? channel.title
        for one in versions(of: channel) {
            var own = one
            own.title = library.channelNames[one.id]?.was ?? one.title
            change { $0.rename(channel: own, to: name) }
        }
        // Search and Sports read the names again.
        finder = nil
        search = nil
        hidingChanged = true
        return library.channelNames[channel.id]?.name ?? was
    }

    /// Called when the panel closes, so pages reload once rather than after every switch.
    func applyHiding() {
        guard hidingChanged else { return }
        hidingChanged = false
        finder = nil
        generation += 1
    }

    // MARK: Sports

    /// Whether there are channels to look through. Without, finding nothing means nothing.
    var knowsChannels: Bool { finder != nil }
    /// See GameFinder. For after `channels(for:)`.
    func feed(for game: Game) -> String? { finder?.finder.feed(for: game) }

    /// The user's channels that carry a game, best first.
    func channels(for game: Game) async -> [ChannelMatch] {
        let version = "\(generation)|\(listRound)|\(guideVersion)"
        if finder?.version != version {
            let task: Task<GameFinder?, Never>
            if let running = finderTask, running.version == version { task = running.task } else {
                // Noted before the channels are there: every game on Home asks at the same moment.
                task = Task {
                    let all = (try? await self.channels(nil)) ?? [], guides = self.guideFiles.map(\.file)
                    return await Task.detached(priority: .utility) { () -> GameFinder? in all.isEmpty ? nil : GameFinder(channels: all, guide: GuideFile.joined(guides)) }.value
                }
                finderTask = (version, task)
            }
            let built = await task.value
            // Without channels there is nothing to keep, and the next one to ask tries again.
            if finderTask?.version == version { finderTask = nil }
            guard let built else { return [] }
            if finder?.version != version {
                letGo(finder?.finder)
                finder = (version, built)
                matchCache = [:]
            }
        }
        // Its networks are often announced later.
        let key = "\(game.id)|\(game.networks)", from = finder?.version
        if let hit = matchCache[key] { return hit }
        guard let search = finder?.finder else { return [] }
        let liked = Set(library.favourites.map(\.id)), measured = Sharpness.measured
        var found = await Task.detached(priority: .utility) { search.channels(for: game, favourites: liked, measured: measured) }.value
        if Sharpness.adopt(found.map(\.channel)) {
            let moved = Sharpness.measured
            found = await Task.detached(priority: .utility) { search.channels(for: game, favourites: liked, measured: moved) }.value
        }
        // Found by the provider's names, which say more, and shown under the viewer's.
        found = found.map { ChannelMatch(channel: library.renamed([$0.channel])[0], certainty: $0.certainty, network: $0.network) }
        if finder?.version == from { matchCache[key] = found }
        return found
    }

    /// Remembers how sharp a channel's picture is, for choosing between channels with the same game.
    /// Counts the marks, so that what shows a channel's sharpness is drawn again.
    private(set) var sharpMarks = 0
    /// Changes when a game may have a better channel. Held still while a check runs through them one by one.
    var pickRound: Int { checking4K ? -1 : sharpMarks }

    func toggleStretched(_ item: Playable) {
        Sharpness.toggleStretched(item)
        matchCache = [:]
        sharpMarks += 1
        // The copies come in a new order, which the player's Version list and its fallback go by.
        Task { await findCopies() }
    }

    /// What a look into the picture of a channel showed.
    /// Returns whether the channel now counts as something else.
    @discardableResult
    func saw(_ item: Playable, _ look: FineDetail.Look) -> Bool {
        guard Sharpness.note(item, look) else { return false }
        testLog("Picture: \(item.title) is \(Sharpness.label(item) ?? "unknown")")
        matchCache = [:]
        sharpMarks += 1
        Task { await findCopies() }
        return true
    }

    func saw(_ item: Playable, lines: Int) {
        guard Sharpness.note(item, lines: lines) else { return }
        matchCache = [:]
        // Names and markers are drawn again.
        sharpMarks += 1
    }

    /// Frames and data a second, for choosing between channels with the same game.
    func saw(_ item: Playable, flow: Flow) {
        guard Sharpness.note(item, flow: flow) else { return }
        matchCache = [:]
        sharpMarks += 1
    }

    /// A check the viewer asked for takes the place of what was on record.
    func settle(_ item: Playable, lines: Int, holds: Int) {
        Sharpness.settle(item, lines: lines, holds: holds)
        testLog("Picture: \(item.title) is \(Sharpness.label(item) ?? "unknown"), asked")
        matchCache = [:]
        sharpMarks += 1
        Task { await findCopies() }
    }

    /// Plays one of a game's channels, with the others standing by.
    func watch(_ matches: [ChannelMatch], from match: ChannelMatch) {
        // Start with the chosen one, then the rest in order.
        let queue = [match.channel] + matches.filter { $0.id != match.id }.map(\.channel)
        playing = PlayRequest(queue: queue, index: 0, backups: true)
    }

    // MARK: Reminders

    func toggle(_ reminder: Reminder) { change { $0.toggle(reminder) } }

    /// Goes the same way as a real one, a few seconds from now.
    func testReminder(_ game: Game?) {
        let trial = Reminder(testing: game, at: Date(), early: preferences.remindLead)
        change {
            $0.dropReminder(trial.id)
            $0.toggle(trial)
        }
    }

    /// Asked every few seconds. Anything that came due while nobody could see it waits here until it is over.
    /// Returns one that goes to its channel by itself.
    func checkReminders() -> Reminder? {
        let now = Date()
        if reminding { if now.timeIntervalSince(remindedAt) > 60 { reminding = false }; return nil }
        guard account != nil, !welcoming, !choosingProfile, pinAsk == nil, !addingPlaylist, !settingUp, !dozing, !library.reminders.isEmpty else { return nil }
        // The launch animation is seen to its end first.
        guard !preferences.remindSwitch || awake && !opening else { return nil }
        var next: Reminder?
        change { next = $0.takeDue(at: now, early: preferences.remindLead) }
        guard let next else { return nil }
        // Already watching it.
        if let playing, !playing.multi, let channel = next.channel, library.recentChannels.first?.id == channel.id { return nil }
        // Something that has been on for a while, because Thor was closed, is only offered.
        if preferences.remindSwitch, now.timeIntervalSince(next.start) < 300 { return next }
        show(next)
        return nil
    }

    func show(_ reminder: Reminder) {
        due = reminder
        remindedAt = Date()
        reminding = true
    }

    /// Once per start: goes straight to the last channel, if that is switched on.
    func openLastChannel() {
        guard !started, account != nil, !welcoming, !choosingProfile else { return }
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
        for gone in old.profiles where !kept.contains(gone.id) { tracker.forget(profile: gone.id); jelly.keep(nil, for: gone.id); lists.forget(gone.id) }
        attachJellyfin()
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

    // MARK: Sync

    /// Where a playlist's favorites are in the box. The same login has the same place on every device, also after its address has changed.
    private func shelfKeys(_ state: Json?, _ profile: String) -> [(key: String, account: Account)] {
        let shelves = state?["shelves"]
        return accounts.filter { $0.server != Account.demo }.map { one in
            let usual = SyncState.key(Backup.fingerprint(one.id), profile)
            guard shelves?[usual] == nil, !one.isList else { return (usual, one) }
            let user = Json.text(Backup.fingerprint(one.username))
            return (shelves?.keys.first { $0.hasSuffix("|" + profile) && shelves?[$0]?["user"] == user } ?? usual, one)
        }
    }

    private func saved(_ account: Account, _ profile: String) -> Library? {
        account.id == self.account?.id && profile == household.activeID ? library : Self.stored(Self.libraryKey(account, profile))
    }

    /// Everything that is synced, as it is on this device. What it knows nothing about, such as the favorites of a playlist that is only on
    /// another one, stays as it was in `old`. Also says which favorites are this device's own.
    func syncState(over old: Json?, logins: Bool) -> (state: Json, own: Set<String>) {
        var state = old ?? .object([:]), own = Set<String>()
        state["people"] = SyncState.people(household)
        state["faces"] = SyncState.faces(old?["faces"], household) { ProfilePhoto.small(of: $0) }
        state["style"] = SyncState.style(preferences)
        var sports = Json.object([:]), shelves = Json.object([:])
        let profiles = household.profiles.map(\.id)
        for key in old?["shelves"]?.keys ?? [] where profiles.contains(where: { key.hasSuffix("|" + $0) }) { shelves[key] = old?["shelves"]?[key] }
        for id in profiles {
            let choices: SportsChoices? = Self.stored(SportsModel.key(id))
            sports[id] = choices.flatMap(SyncState.sports) ?? old?["sports"]?[id]
            for (key, account) in shelfKeys(old, id) {
                guard let library = saved(account, id), var shelf = SyncState.shelf(library) else { continue }
                shelf["user"] = .text(Backup.fingerprint(account.isList ? account.id : account.username))
                shelves[key] = shelf
                own.insert(key)
            }
        }
        state["sports"] = sports
        state["shelves"] = shelves
        let mine = accounts.filter { $0.server != Account.demo }.compactMap { Json($0) }, others = (old?["logins"]?.items ?? []).filter { !mine.contains($0) && !($0.read(Account.self).map { Sync.wasRemoved($0) } ?? false) }
        state["logins"] = others.isEmpty && !logins ? nil : Json.list(others + (logins ? mine : []))
        return (state, own)
    }

    /// Takes over what the other devices have, in place. Nobody notices more than that something is new.
    func take(_ state: Json, logins: Bool) {
        let old = household
        if let people: [Profile] = state["people"]?.read() {
            var home = household
            home.take(people)
            if home != household {
                household = home
                saveHousehold()
                for gone in old.profiles where !home.profiles.contains(where: { $0.id == gone.id }) {
                    for account in accounts { UserDefaults.standard.removeObject(forKey: Self.libraryKey(account, gone.id)) }
                    UserDefaults.standard.removeObject(forKey: SportsModel.key(gone.id))
                    tracker.forget(profile: gone.id)
                    jelly.keep(nil, for: gone.id)
                    lists.forget(gone.id)
                    ProfilePhoto.keep(nil, for: gone, replacing: gone)
                }
                // Someone can have become a kid.
                attachJellyfin()
            }
        }
        let switched = household.activeID != old.activeID
        if switched { library = Self.stored(Self.libraryKey(account, household.activeID)) ?? Library() }
        if let style = state["style"] {
            let next = SyncState.apply(style, to: preferences)
            if next != preferences { setPreferences { $0 = next } }
        }
        if logins, let sent: [Account] = state["logins"]?.read() {
            let new = sent.filter { one in !Sync.wasRemoved(one) && !accounts.contains { $0.id == one.id } }
            if !new.isEmpty {
                accounts += new
                Keychain.save(accounts)
                if account == nil { use(new[0]); addingPlaylist = false } else if preferences.together { fence(); clearCaches() }
            }
        }
        var moved = false, games = false
        for profile in household.profiles {
            for (key, account) in shelfKeys(state, profile.id) {
                guard var next: Library = state["shelves"]?[key]?.read() else { continue }
                let was = saved(account, profile.id) ?? Library()
                next.keepOwn(from: was)
                guard next != was else { continue }
                Self.store(next, Self.libraryKey(account, profile.id))
                guard account.id == self.account?.id, profile.id == household.activeID else { continue }
                moved = next.hiddenGroups != was.hiddenGroups || next.allowedGroups != was.allowedGroups || next.hiddenChannels != was.hiddenChannels
                    || next.groupNames != was.groupNames || next.channelNames != was.channelNames
                    || next.groupOrder != was.groupOrder || next.channelOrder != was.channelOrder
                library = next
            }
            if let choices: SportsChoices = state["sports"]?[profile.id]?.read(), choices != Self.stored(SportsModel.key(profile.id)) {
                Self.store(choices, SportsModel.key(profile.id))
                games = true
            }
        }
        fence()
        // Sports reads its teams again.
        if games { restores += 1 }
        if switched { startOver() } else if moved { finder = nil; generation += 1 }
    }

    /// Thor is being left. tvOS gives it a few more seconds for this.
    func syncOnLeaving() {
        guard sync.isWaiting else { return }
        var task = UIBackgroundTaskIdentifier.invalid
        func end() {
            guard task != .invalid else { return }
            UIApplication.shared.endBackgroundTask(task)
            task = .invalid
        }
        task = UIApplication.shared.beginBackgroundTask { end() }
        Task {
            await sync.now(self)
            end()
        }
    }

    // MARK: Guide

    /// Channels by name, and what's on now or later by title.
    /// Of every playlist in use, or of one of them.
    func searchGuide(_ query: String, only: Account? = nil) async -> GuideSearch.Result {
        let version = "\(generation)|\(listRound)|\(guideVersion)"
        if search?.version != version {
            let task: Task<GuideSearch, Never>
            if let running = searchTask, running.version == version { task = running.task } else {
                task = Task {
                    let all = (try? await self.channels(nil)) ?? []
                    let guides = self.guideFiles.map(\.file) + [self.extraFile].compactMap { $0 }
                    return await Task.detached(priority: .userInitiated) { GuideSearch(channels: all, guides: guides) }.value
                }
                searchTask = (version, task)
            }
            let index = await task.value
            if searchTask?.version == version { searchTask = nil }
            // A failed channel list leaves nothing to search: try again next time.
            if !index.isEmpty { search = (version, index) }
        }
        guard let index = search?.index else { return GuideSearch.Result() }
        let liked = Set(library.favourites.map(\.id)), shift = preferences.guideShift
        await findCopies()
        let mark = only.flatMap { $0.id == account?.id ? nil : Playlist.mark($0) }
        var keep: (@Sendable (Playable) -> Bool)?
        if only != nil { keep = { $0.source == mark } }
        let wanted = keep
        let measured = Sharpness.measured
        var found = await Task.detached(priority: .userInitiated) { index.find(query, shift: shift, favourites: liked, only: wanted, measured: measured) }.value
        guard preferences.fold else { return found }
        // One line per channel here too. The first one found is the best one.
        var seen = Set<String>()
        func first(_ channel: Playable, _ more: String) -> Bool { seen.insert((versions(of: channel).first?.id ?? channel.id) + more).inserted }
        found.channels = found.channels.filter { first($0, "") }.map { only == nil ? current($0) : $0 }
        found.now = found.now.filter { first($0.channel, "|\($0.programme.start)") }
        found.later = found.later.filter { first($0.channel, "|\($0.programme.start)") }
        func named(_ hit: GuideSearch.Hit) -> GuideSearch.Hit { GuideSearch.Hit(channel: library.renamed([hit.channel])[0], programme: hit.programme) }
        found.channels = library.renamed(found.channels)
        found.now = found.now.map(named)
        found.later = found.later.map(named)
        return found
    }

    /// The version that would play.
    private func current(_ channel: Playable) -> Playable {
        let all = versions(of: channel)
        return visiblePicks.first { pick in all.contains { $0.id == pick.id } } ?? all[0]
    }

    /// Opens the guide at a channel, and at a time if one is given.
    func showInGuide(_ channel: Playable, at start: Date? = nil) {
        guideTarget = GuideTarget(channel: channel, start: start)
        page = .live
    }

    /// One chosen by hand if there is, else the provider's guide file, the channel's own listing, then any other guide.
    func guide(_ channel: Playable) async -> [Programme] {
        let now = Date()
        if let chosen = chosenGuide(channel, now) { return chosen }
        if let hit = ownGuide(channel, now) { return hit }
        var listing = freshListing(channel, now)
        // One that just failed isn't asked again at once: a slow provider would hold up every row that scrolls by.
        if listing == nil, !missed(channel, now) {
            let round = generation
            do {
                listing = try await client(channel.source).guide(channel: channel.streamID, limit: 40)
                if round == generation { guideMissed[channel.id] = nil }
            } catch { if !Task.isCancelled, round == generation { guideMissed[channel.id] = Date() } }
            // Remember empty answers too, so a channel without a guide is asked once, not on every pass.
            if let listing, round == generation { guideCache[channel.id] = (now, listing) }
        }
        return usable(listing, now) ?? elsewhere(channel, now) ?? []
    }

    /// The programmes that are known without asking anyone. Nil while the provider still has to be asked.
    func guideAtHand(_ channel: Playable) -> [Programme]? {
        let now = Date()
        if let chosen = chosenGuide(channel, now) { return chosen }
        if let hit = ownGuide(channel, now) { return hit }
        let listing = freshListing(channel, now)
        if let hit = usable(listing, now) { return hit }
        // The provider's own word comes before another file's, so that a row doesn't change under the viewer's eyes.
        guard listing != nil || missed(channel, now) else { return nil }
        return elsewhere(channel, now) ?? []
    }

    private var allGuideFiles: [GuideFile] { guideFiles.map(\.file) + [extraFile].compactMap { $0 } }

    private func usable(_ list: [Programme]?, _ now: Date) -> [Programme]? {
        guard let list, list.contains(where: { $0.end > now }) else { return nil }
        let shift = preferences.guideShift
        return shift == 0 ? list : list.map { $0.shifted(hours: shift) }
    }

    /// From a guide that was picked by hand. Nil when none was.
    private func chosenGuide(_ channel: Playable, _ now: Date) -> [Programme]? {
        guard let chosen = library.guides[channel.id] else { return nil }
        return usable(allGuideFiles.lazy.compactMap { $0.channels[chosen] }.first, now) ?? []
    }

    /// From the guide file of the channel's own playlist.
    private func ownGuide(_ channel: Playable, _ now: Date) -> [Programme]? {
        usable(guideFiles.first { $0.mark == channel.source }?.file.programmes(id: channel.guideID, name: channel.title), now)
    }

    private func freshListing(_ channel: Playable, _ now: Date) -> [Programme]? {
        guideCache[channel.id].flatMap { now.timeIntervalSince($0.fetched) < 900 ? $0.programmes : nil }
    }

    private func missed(_ channel: Playable, _ now: Date) -> Bool { guideMissed[channel.id].map { now.timeIntervalSince($0) <= 120 } ?? false }

    /// From another guide file, or from what another copy of the channel is known as.
    private func elsewhere(_ channel: Playable, _ now: Date) -> [Programme]? {
        let files = allGuideFiles
        for file in files { if let hit = usable(file.programmes(id: channel.guideID, name: channel.title), now) { return hit } }
        for copy in versions(of: channel) where copy.id != channel.id {
            for file in files { if let hit = usable(copy.guideID.flatMap { file.channels[$0.lowercased()] }, now) { return hit } }
        }
        return nil
    }

    struct GuideOption: Identifiable {
        let choice: GuideFile.Choice
        /// What is on there right now, which is the quickest way to tell whether it is the right one.
        let now: String?
        var id: String { choice.id }
    }

    /// Guides that could belong to a channel, the likeliest first.
    func guideOptions(for channel: Playable, query: String) async -> [GuideOption] {
        let files = guideFiles.map(\.file) + [extraFile].compactMap { $0 }, shift = preferences.guideShift
        return await Task.detached(priority: .userInitiated) {
            guard let all = GuideFile.joined(files) else { return [] }
            let clock = Date().addingTimeInterval(TimeInterval(-shift * 3600))
            return all.choices(like: channel.title, query: query).map { choice in
                GuideOption(choice: choice, now: all.channels[choice.id]?.first { $0.isOn(at: clock) }?.title)
            }
        }.value
    }

    func setGuide(_ id: String?, for channel: Playable) {
        change { $0.setGuide(id, for: channel) }
        guideVersion += 1
    }

    /// The guide on its way: a start, the Update button and Settings can all ask for it at the same moment. It goes on when a page is left.
    @ObservationIgnored private var guideLoad: (key: String, force: Bool, task: Task<Void, Never>)?
    /// When the guide was last read or asked for, and how old it is.
    @ObservationIgnored private var guideRead: Date?
    @ObservationIgnored private var guideDate: Date?
    @ObservationIgnored private var retiming: Task<Void, Never>?
    @ObservationIgnored private var rereads = false
    /// What the guide in memory was loaded for.
    @ObservationIgnored private var shownGuide: String?
    private var guideKey: String { "\(lineup)|\(preferences.extraGuide)" }

    func loadGuide(force: Bool = false) async {
        let key = "\(guideKey)|\(preferences.guidePast)|\(preferences.guideAhead)"
        if let running = guideLoad, running.key == key, running.force || !force { return await running.task.value }
        let task = Task { await self.fetchGuide(force) }
        guideLoad = (key, force, task)
        await task.value
        if guideLoad?.task == task { guideLoad = nil }
    }

    private func fetchGuide(_ force: Bool) async {
        guard let account else { return }
        guard !Demo.isOn else { guideStatus = "Updated just now"; return }
        guideStatus = "Updating…"
        guideRead = Date()
        let now = guideKey, span = preferences.guideSpan
        let terms = GuideLoader.Terms(extra: preferences.extraGuide, span: span, refresh: preferences.guideRefresh, opened: openedAt)
        let sources = [(mark: String?.none, provider: provider(account))] + others.map { (mark: String?.some(Playlist.mark($0)), provider: provider($0)) }
        if !force, guideFiles.isEmpty {
            // Whatever is on disk first, so the guide isn't empty while a new one downloads.
            let early = await GuideLoader.load(sources, terms, .kept)
            guard guideKey == now, preferences.guideSpan == span else { return }
            if !early.stale || !early.providers.isEmpty || early.extra != nil { shownGuide = now; show(early) }
            if !early.stale { return }
            guideStatus = "Updating…"
        }
        let result = await GuideLoader.load(sources, terms, force ? .fresh : .normal)
        guard guideKey == now, preferences.guideSpan == span else { return }
        guideFailed = result.failed
        if result.providers.isEmpty, result.extra == nil, shownGuide == now, !guideFiles.isEmpty || extraFile != nil {
            // The provider is down and nothing is left on disk. What is in memory is still better than nothing.
            guideStatus = "Couldn't update just now. This is the guide from before."
            return
        }
        shownGuide = now
        show(result)
    }

    private func show(_ result: GuideLoader.Result) {
        testLog("Guide: swapped")
        letGo(guideFiles.map(\.file))
        letGo(extraFile)
        guideFiles = result.providers
        extraFile = result.extra
        guideDate = result.date
        guideCache = [:]
        guideVersion += 1
        let count = result.providers.map(\.file.channels.count).reduce(0, +) + (result.extra?.channels.count ?? 0)
        guideStatus = count > 0
            ? "Updated \(Self.moment(result.date ?? Date())) · \(count) channels"
            : "No guide file from your provider. Asking channel by channel."
    }

    /// "7:56 PM", with the day if it wasn't today.
    static func moment(_ date: Date) -> String {
        let time = date.timeOfDay
        return Calendar.current.isDateInToday(date) ? time : date.formatted(.dateTime.weekday(.abbreviated)) + " " + time
    }

    /// `from` is where to start in a past show, in seconds. The provider starts at the minute before it.
    func streamURL(_ item: Playable, attempt: Int, from: Int = 0) -> URL? {
        if item.isRecording { return recordings.file(for: item) }
        // Has to be asked for, see PlayerModel.askServer.
        if item.remote != nil { return nil }
        if let past = item.past { return archiveURL(item, past, from: from, attempt: attempt) }
        return try? client(item.source).streamURL(item, attempt: attempt, format: preferences.format)
    }

    /// Always as one long broadcast, which can simply be written down.
    func recordURL(_ channel: Playable) -> URL? {
        guard let url = try? client(channel.source).streamURL(channel, attempt: 0, format: .ts), !url.isPieces else { return nil }
        return url
    }

    // MARK: Past shows

    private func archiveURL(_ item: Playable, _ past: Past, from: Int, attempt: Int) -> URL? {
        guard let account = owner(item.source) else { return nil }
        let shift = Double(preferences.archiveShift) * 3600
        let start = past.start.addingTimeInterval(shift + Double(from / 60 * 60)), end = past.end.addingTimeInterval(shift)
        if account.isList { return CatchUp.link(item, from: start, until: end) }
        // Most panels send it as one piece, some only as a list of parts.
        let parts = (preferences.format == .hls) != (attempt % 2 == 1)
        return CatchUp.xtream(account, id: item.streamID, from: start, minutes: Int((end.timeIntervalSince(start) / 60).rounded(.up)),
                              zone: infos[account.id]?.zone ?? .current, ending: parts ? "m3u8" : "ts")
    }

    /// The channel, or the copy of it whose past shows can be played. Nil where there is none.
    func archived(_ channel: Playable) -> Playable? {
        guard preferences.catchUp, channel.isLive else { return nil }
        return channel.archive != nil ? channel : versions(of: channel).first { $0.archive != nil }
    }

    /// Plays a show from its beginning. False if the provider doesn't have it.
    @discardableResult
    func startOver(_ show: Programme, on channel: Playable) -> Bool {
        guard let source = archived(channel), CatchUp.reaches(source, show.start) else { return false }
        play([CatchUp.show(show, on: source)], at: 0, fromStart: true)
        return true
    }

    /// What was on a channel, the latest first. Without a guide it is simply hour by hour.
    func pastShows(_ channel: Playable) async -> [Programme] {
        guard let source = archived(channel) else { return [] }
        let now = Date(), shift = preferences.guideShift
        let listed = ((try? await client(source.source).past(source)) ?? []).map { $0.shifted(hours: shift) }
        var known = listed.filter { $0.end <= now && CatchUp.reaches(source, $0.start, now: now) }
        if known.isEmpty {
            let files = guideFiles.filter { $0.mark == source.source }.map(\.file) + [extraFile].compactMap { $0 }
            known = (files.lazy.compactMap { $0.programmes(id: source.guideID, name: source.title) }.first ?? [])
                .map { $0.shifted(hours: shift) }.filter { $0.end <= now && CatchUp.reaches(source, $0.start, now: now) }
        }
        if known.isEmpty {
            let hour = Calendar.current.dateInterval(of: .hour, for: now)?.start ?? now
            known = (1...48).map { back in
                let start = hour.addingTimeInterval(Double(back) * -3600)
                return Programme(title: channel.title, summary: nil, start: start, end: start.addingTimeInterval(3600))
            }.filter { CatchUp.reaches(source, $0.start, now: now) }
        }
        return known.sorted { $0.start > $1.start }
    }

    // MARK: Playing

    func play(_ queue: [Playable], at index: Int, fromStart: Bool = false) {
        guard queue.indices.contains(index) else { return }
        if let recording = recordingInTheWay(of: queue[index]) {
            recordings.blocked = (recording, { [weak self] in self?.play(queue, at: index, fromStart: fromStart) })
            return
        }
        playing = PlayRequest(queue: queue, index: index,
                              startAt: fromStart ? nil : resumeSeconds(queue[index]), choosing: asksSource(queue[index]))
    }

    func play(_ item: Playable, fromStart: Bool = false) { play([item], at: 0, fromStart: fromStart) }

    /// From Continue watching. An episode brings the rest of its show along, so that the next one can follow.
    func carryOn(_ item: Playable, fromStart: Bool = false) {
        guard item.kind == .episode, item.series != nil else { play(item, fromStart: fromStart); return }
        Task {
            // A provider that takes its time doesn't hold up the click.
            let asking = Task { await self.episodes(around: item) }
            let limit = Task {
                try? await Task.sleep(for: .seconds(1.5))
                asking.cancel()
            }
            let queue = await asking.value
            limit.cancel()
            guard playing == nil else { return }
            if let queue, let i = queue.firstIndex(where: { $0.id == item.id }) { play(queue, at: i, fromStart: fromStart) } else { play(item, fromStart: fromStart) }
        }
    }

    /// Every episode of the show that this one belongs to.
    private func episodes(around item: Playable) async -> [Playable]? {
        guard let id = item.series else { return nil }
        var series = Series(id: id, title: item.title, art: item.art, source: item.source)
        series.remote = item.show
        return try? await detail(.series(series)).queue(of: series)
    }

    /// Watched to the end. An episode that was played alone has to look up what comes after it.
    func finish(_ item: Playable, next: Playable?) {
        if item.remote != nil { jelly.finish(item, next: next) } else { change { $0.finish(item, next: next) } }
        guard next == nil, item.kind == .episode, item.series != nil else { return }
        Task {
            guard let queue = await episodes(around: item), let i = queue.firstIndex(where: { $0.id == item.id }), queue.indices.contains(i + 1) else { return }
            if item.remote != nil { jelly.finish(item, next: queue[i + 1]) } else { change { $0.finish(item, next: queue[i + 1]) } }
        }
    }

    func multiview(_ queue: [Playable], at index: Int) {
        dropCarried()
        guard queue.indices.contains(index) else { return }
        Trail.mark(.multiview)
        playing = PlayRequest(queue: queue, index: index, multi: true)
    }

    /// Nobody has pressed anything for a while, or the sleep timer is up.
    func doze() { dozing = true; dozedAt = Date() }

    /// The highlight moved. In the first moments it does that by itself, back to the page behind the player.
    func stir() { if dozing, Date().timeIntervalSince(dozedAt) > 4 { dozing = false } }

    /// Whether closing a channel leads to the guide. One that was opened from Sports always leads back to Sports.
    var leavesToGuide: Bool { preferences.toGuide && page != .sports }

    /// Closes the player. Live TV goes back to the guide, at the channel that was on, unless Settings says otherwise.
    func leave(_ item: Playable?) {
        heard = dozing ? nil : item.flatMap { $0.isLive ? $0 : nil }
        playing = nil
        if let item, item.isLive, !dozing, leavesToGuide { showInGuide(item) }
    }

    func setPlayer(_ edit: (inout PlayerSettings) -> Void) { setPreferences { edit(&$0.player) } }

    // MARK: Library

    func toggleFavourite(_ item: Playable) {
        if item.remote != nil { jelly.toggleFavourite(item); return }
        let saved = versions(of: item).filter(library.isFavourite)
        change { library in
            if saved.isEmpty { library.toggleFavourite(item) } else { saved.forEach { library.toggleFavourite($0) } }
        }
    }
    func watched(_ channel: Playable) { change { $0.watched(channel: channel) } }
    func unwatched(_ channel: Playable) { change { $0.unwatched(channel: channel) } }
    func forget(_ item: Playable) { if item.remote != nil { jelly.forget(item) } else { change { $0.forget(item) } } }
    func progress(_ item: Playable, seconds: Int, duration: Int) {
        if item.remote != nil { jelly.progress(item, seconds: seconds, duration: duration); return }
        // Every few seconds, so it waits for the next time something else is synced.
        change(quietly: true) { $0.progress(item, seconds: seconds, duration: duration) }
    }

    private func change(quietly: Bool = false, _ edit: (inout Library) -> Void) {
        var next = library
        edit(&next)
        guard next != library else { return }
        library = next
        if !quietly { Sync.touched = Date() }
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
        guard let data = UserDefaults.standard.data(forKey: standby) ?? found else { return [] }
        return (try? JSONDecoder().decode([Account].self, from: data)) ?? []
    }

    static func save(_ accounts: [Account]) {
        guard !accounts.isEmpty else {
            let status = SecItemDelete(query as CFDictionary)
            if status == errSecSuccess || status == errSecItemNotFound { UserDefaults.standard.removeObject(forKey: standby) }
            else { UserDefaults.standard.set(Data("[]".utf8), forKey: standby) }
            return
        }
        guard !Demo.isOn, let data = try? JSONEncoder().encode(accounts) else { return }
        // Changed in place: with the old ones deleted first, losing power in between would sign everyone out.
        let new: [String: Any] = [kSecValueData as String: data, kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock]
        var saved = SecItemUpdate(query as CFDictionary, new as CFDictionary) == errSecSuccess
        if !saved {
            SecItemDelete(query as CFDictionary)
            saved = SecItemAdd(query.merging(new) { $1 } as CFDictionary, nil) == errSecSuccess
        }
        if saved { UserDefaults.standard.removeObject(forKey: standby) } else { UserDefaults.standard.set(data, forKey: standby) }
    }
}

struct PlaylistThere: LocalizedError {
    var errorDescription: String? { "That login is already one of your playlists." }
}
