import Foundation

enum StreamFormat: String, Codable, CaseIterable {
    case automatic, ts, hls
    var name: String {
        switch self {
        case .automatic: return "Automatic"
        case .ts: return "MPEG-TS"
        case .hls: return "HLS"
        }
    }
}

enum Buffer: String, Codable, CaseIterable {
    case short, normal, long
    var name: String {
        switch self {
        case .short: return "Short"
        case .normal: return "Normal"
        case .long: return "Long"
        }
    }
    var note: String {
        switch self {
        case .short: return "Fastest channel changes"
        case .normal: return "Good for most connections"
        case .long: return "Steadier on slow connections"
        }
    }
    var milliseconds: Int {
        switch self {
        case .short: return 600
        case .normal: return 1500
        case .long: return 5000
        }
    }
}

/// What plays the live channels, and what plays movies and episodes. All of them play inside Thor.
enum PlayEngine: String, Codable, CaseIterable {
    case aether, vlc
    var name: String {
        switch self {
        case .aether: return "AetherEngine"
        case .vlc: return "VLC"
        }
    }
    var note: String {
        switch self {
        case .aether: return "HDR, Dolby Atmos and smoother 1080i. VLC steps in if needed"
        case .vlc: return "Has picture looks and volume boost"
        }
    }
    /// The same for movies and episodes.
    var titleNote: String {
        switch self {
        case .aether: return "Surround, Dolby TrueHD and HDR. VLC steps in if needed"
        case .vlc: return "Stereo, with picture looks and volume boost"
        }
    }
    var usesAether: Bool { self == .aether }
}

/// The page Thor opens with.
enum StartPage: String, Codable, CaseIterable {
    case home, live, sports, favorites
    var name: String {
        switch self {
        case .home: return "Home"
        case .live: return "Live TV"
        case .sports: return "Sports"
        case .favorites: return "Favorites"
        }
    }
}

/// What Search looks through.
enum SearchScope: String, Codable, CaseIterable {
    case all, live, titles
    var name: String {
        switch self {
        case .all: return "Everything"
        case .live: return "Live TV only"
        case .titles: return "Movies and TV shows only"
        }
    }
}

/// The kinds of results in Search, in the order the viewer likes.
enum SearchPart: String, Codable, CaseIterable {
    case live, movies, series
    var name: String {
        switch self {
        case .live: return "Live TV"
        case .movies: return "Movies"
        case .series: return "TV shows"
        }
    }

    /// Every part once, whatever was saved: one that is missing goes to the end.
    static func whole(_ saved: [SearchPart]) -> [SearchPart] {
        var seen = Set<SearchPart>()
        return (saved + allCases).filter { seen.insert($0).inserted }
    }

    /// Puts one part in a place, and what was there where the part came from.
    static func moved(_ part: SearchPart, to place: Int, in order: [SearchPart]) -> [SearchPart] {
        var out = whole(order)
        guard out.indices.contains(place), let from = out.firstIndex(of: part) else { return out }
        out.swapAt(from, place)
        return out
    }
}

/// The rows on Home, in the order the viewer likes.
enum HomePart: String, Codable, CaseIterable {
    case resume, favorites, recent, recordings, live, games, saved, lists, titles
    var name: String {
        switch self {
        case .resume: return "Continue watching"
        case .favorites: return "Favorite channels"
        case .recent: return "Recent channels"
        case .recordings: return "Recordings"
        case .live: return "Live TV"
        case .games: return "Games"
        case .saved: return "Saved to watch"
        case .lists: return "Lists"
        case .titles: return "Movies and TV shows"
        }
    }

    /// Every row once, whatever was saved: one that is missing goes to the end.
    static func whole(_ saved: [HomePart]) -> [HomePart] {
        var seen = Set<HomePart>()
        return (saved + allCases).filter { seen.insert($0).inserted }
    }

    /// Takes one row out and puts it in a place. The others keep their order.
    static func moved(_ part: HomePart, to place: Int, in order: [HomePart]) -> [HomePart] {
        var out = whole(order).filter { $0 != part }
        out.insert(part, at: max(0, min(place, out.count)))
        return out
    }
}

/// The pages in the left menu, in the order the viewer likes. Update, Settings and the profile stay below them.
/// The same words as `Page` in the app.
enum MenuPart: String, Codable, CaseIterable {
    case search, home, live, sports, favorites, recordings, discover, movies
    var name: String {
        switch self {
        case .search: return "Search"
        case .home: return "Home"
        case .live: return "Live TV"
        case .sports: return "Sports"
        case .favorites: return "Favorites"
        case .recordings: return "Recordings"
        case .discover: return "Discover"
        case .movies: return "Movies & TV"
        }
    }

    /// Every page once, whatever was saved: one that is missing goes to the end.
    static func whole(_ saved: [MenuPart]) -> [MenuPart] {
        var seen = Set<MenuPart>()
        return (saved + allCases).filter { seen.insert($0).inserted }
    }

    /// Puts one page in a place among those that are shown. The hidden ones stay where they were.
    static func moved(_ part: MenuPart, to place: Int, among shown: [MenuPart], in order: [MenuPart]) -> [MenuPart] {
        let all = whole(order)
        var seen = all.filter { shown.contains($0) && $0 != part }
        guard shown.contains(part) else { return all }
        seen.insert(part, at: max(0, min(place, seen.count)))
        var next = seen.makeIterator()
        return all.map { shown.contains($0) ? next.next() ?? $0 : $0 }
    }
}

/// How Sports > Leagues looks.
enum LeagueLook: String, Codable, CaseIterable {
    case columns, tiles
    var name: String { self == .columns ? "Two columns" : "Sport tiles" }
}

enum CalendarLook: String, Codable, CaseIterable {
    case week, days
    var name: String { self == .week ? "Week" : "Day rows" }
}

enum PlayerMenuStyle: String, Codable, CaseIterable {
    case buttons, side
    var name: String { self == .buttons ? "Buttons" : "Side panel" }
}

/// How the left menu comes and goes. All but the strip leave nothing behind when it closes.
enum MenuStyle: String, Codable, CaseIterable {
    case drop, slide, pill, step, plain, strip
    var name: String {
        switch self {
        case .drop: return "Liquid drop"
        case .slide: return "Slide away"
        case .pill: return "Page name"
        case .step: return "Slide"
        case .plain: return "No panel"
        case .strip: return "Icon strip"
        }
    }
    var note: String {
        switch self {
        case .drop: return "A drop of glass that stretches out of the edge"
        case .slide: return "Leaves past the edge of the TV"
        case .pill: return "Shrinks to the page's name, which then fades"
        case .step: return "The whole page slides over beside the menu"
        case .plain: return "Rows over the darkened page, without a box"
        case .strip: return "The icons always stay on screen"
        }
    }
    var hides: Bool { self != .strip }
}

/// Thor's name at the top of the left menu. Fill colours the letters. With the other two they stay white and get a line around them.
enum NameLook: String, Codable, CaseIterable {
    case white, fill, outline, rainbow
    var name: String {
        switch self {
        case .white: return "White"
        case .fill: return "Fill"
        case .outline: return "Outline"
        case .rainbow: return "Rainbow"
        }
    }
    /// What the search in Settings knows it by: other things there are called Fill and Outline too.
    var row: String { "\(name) name" }
}

/// How Thor opens. Both have the shield and Thor's name in them.
enum LaunchLook: String, Codable, CaseIterable {
    case behind, letter
    var name: String { self == .behind ? "Shield behind the name" : "Shield as the O" }
}

/// The shield from Thor's icon beside its name in the left menu. There is only ever half of it.
enum ShieldLook: String, Codable, CaseIterable {
    case behind, edge, front, none
    var name: String {
        switch self {
        case .behind: return "Behind the name"
        case .edge: return "From the edge"
        case .front: return "In front of the name"
        case .none: return "No shield"
        }
    }
}

struct Preferences: Codable, Equatable {
    /// Copies of a channel as one entry.
    var fold = true
    var startPage = StartPage.home
    /// Leaving a channel opens the guide there. Otherwise it goes back to the page it was started from.
    var toGuide = true
    /// Seconds the player's controls stay up.
    var controlsTime = 5
    /// Switch subtitles on by themselves when a stream has them.
    var captions = false
    /// Stop after this many hours without a press on the remote. 0 never does.
    var idleHours = 0
    /// Leaving a paused channel asks first.
    var askPause = false
    /// Before Back closes a movie or an episode.
    var askExit = true
    /// Seconds without a picture before a channel is opened again. 0 leaves it to Thor.
    var patience = 0
    /// What providers are told Thor is. Empty is the usual.
    var agent = ""
    /// Tenths of a second the highlight rests on a channel in the guide before it plays. 0 leaves it to Thor.
    var previewWait = 0
    /// Pages left out of the menu.
    var menuOff: [String] = []
    var menuOrder: [MenuPart] = MenuPart.allCases
    var menuStyle = MenuStyle.drop
    var homeGames = true
    var homeFavorites = true
    var homeRecent = true
    var homeOrder: [HomePart] = HomePart.allCases
    /// Games in the big picture on Home, before the titles.
    var heroGames = false
    /// Seconds until the big picture on Home and Discover goes on by itself. 0 is never.
    var heroSeconds = 9
    /// The artwork stays behind the rows, on Home and Discover dimmed, on Movies and TV that of the highlighted title.
    var rowArt = false
    /// Lower rows in the guide, so more channels fit.
    var compactGuide = false
    /// How the guide's list of sections opens.
    var guideSections = SectionStyle.unfold
    /// How Movies & TV is laid out.
    var titleLook = TitleLook.shelves
    /// Lists that aren't shown on Home and Discover, by their keys.
    var listsOff: [String] = []
    var searchScope = SearchScope.all
    var searchOrder: [SearchPart] = SearchPart.allCases
    /// Times as 19:30. Off, they are written as the Apple TV writes them.
    var fullClock = false
    var animations = true
    var pageMotion = PageMotion.follow
    var highlightMotion = HighlightMotion.lift
    var iconMotion = IconMotion.quiet
    /// A thin rainbow line around the highlight.
    var rainbow = false
    /// The name of the accent colour.
    var accent = "White"
    /// The accent as a thin line around the highlight, instead of filling it.
    var accentOutline = false
    var nameLook = NameLook.white
    var shieldLook = ShieldLook.edge
    /// The launch animation, at every start.
    var intro = true
    /// The sound that goes with it.
    var introSound = true
    var launchLook = LaunchLook.behind
    var format = StreamFormat.automatic
    var buffer = Buffer.normal
    var autoplayNext = true
    var skipIntros = SkipIntros.button
    /// Shows what a Jellyfin server made of catalogs found before it plays.
    var pickSource = true
    /// Plays the source of the last time, without the list.
    var previousSource = false
    /// Which sharpness Play takes where there are several sources: "4K", "1080p", "720p", or empty for the server's order.
    var firstSharpness = ""
    /// For providers whose guide runs early or late.
    var guideShift = 0
    /// When the guide and the playlists are fetched again by themselves.
    var guideRefresh = Refresh.halfDay
    var listRefresh = Refresh.opening
    /// Hours of the guide to go back, and to look ahead.
    var guidePast = 0
    var guideAhead = 36
    /// Play the highlighted channel in the guide's corner.
    var preview = true
    /// Every channel in that corner is heard. Otherwise only the one that was just watched is.
    var previewAllSound = false
    /// An extra XMLTV guide, used for channels the provider has no guide for.
    var extraGuide = ""
    /// Live TV and sports are the app. Films and series stay out of sight until switched on in Settings.
    var movies = false
    var series = false
    var scores = ScoresBar.controls
    var player = PlayerSettings()
    /// Channels and games above the apps on the Apple TV's home screen.
    var homeRow = true
    /// Switch the TV to the stream's own frame rate while it plays. Off until it has proven itself on a real Apple TV.
    var matchRate = false
    /// Keep what is being watched, so that live channels can be paused and gone back in.
    var rewind = true
    /// Mark scores on the timeline of a game.
    var bigPlays = true
    /// Real HDR for live channels that have it. Off until it has proven itself on a real Apple TV.
    var hdr = false
    var engine = PlayEngine.aether
    /// For movies and episodes.
    var filmEngine = PlayEngine.aether
    /// With several playlists: use them as one.
    var together = true
    /// The playlist that comes first, by its mark. Empty for the main one.
    var defaultPlaylist = ""
    /// What the viewer calls each playlist, by its mark.
    var playlistNames: [String: String] = [:]
    /// Start with the channel watched last.
    var openLast = false
    /// Every time Thor is opened, start at the profiles. Otherwise only a fresh start with several of them does.
    var askProfile = false
    var leagueLook = LeagueLook.columns
    /// How the menu of a movie or an episode looks.
    var playerMenu = PlayerMenuStyle.buttons
    /// The shows that keep their own sound and subtitles, picked in the player.
    var showTracks: [String: TrackMemory] = [:]
    var calendarLook = CalendarLook.week
    /// How many minutes before the start a reminder comes.
    var remindEarly = 0
    /// A reminder goes to its channel instead of asking.
    var remindSwitch = false
    /// Past shows, where the provider keeps them.
    var catchUp = true
    /// Hours, for providers whose archive runs early or late.
    var archiveShift = 0
    /// Minutes that recordings start before a show and end after it.
    var recordEarly = 1
    var recordLate = 2
    /// Days until a recording is deleted. 0 keeps it.
    var recordKeep = 0
    var homeRecordings = true

    init() {}

    var guideSpan: GuideSpan { GuideSpan(past: guidePast, ahead: guideAhead) }
    /// Changing the channel before the show has started would be too soon.
    var remindLead: Int { remindSwitch ? 0 : remindEarly }

    /// Whether the launch animation plays. It has a switch of its own: Animations is only about moving around inside the app.
    /// `still` is the Apple TV's Reduce Motion.
    func introduces(still: Bool) -> Bool { intro && !still }

    /// What moves, and how. `still` is the Apple TV's Reduce Motion.
    func motion(still: Bool) -> Motion {
        animations && !still ? Motion(page: pageMotion, highlight: highlightMotion, icons: iconMotion) : .none
    }

    init(from decoder: Decoder) throws {
        // Settings saved by an older version simply lack the newer ones.
        let c = try decoder.container(keyedBy: CodingKeys.self)
        catchUp = (try? c.decode(Bool.self, forKey: .catchUp)) ?? true
        archiveShift = min(12, max(-12, (try? c.decode(Int.self, forKey: .archiveShift)) ?? 0))
        recordEarly = min(60, max(0, (try? c.decode(Int.self, forKey: .recordEarly)) ?? 1))
        recordLate = min(120, max(0, (try? c.decode(Int.self, forKey: .recordLate)) ?? 2))
        recordKeep = max(0, (try? c.decode(Int.self, forKey: .recordKeep)) ?? 0)
        homeRecordings = (try? c.decode(Bool.self, forKey: .homeRecordings)) ?? true
        fold = (try? c.decode(Bool.self, forKey: .fold)) ?? true
        startPage = (try? c.decode(StartPage.self, forKey: .startPage)) ?? .home
        toGuide = (try? c.decode(Bool.self, forKey: .toGuide)) ?? true
        controlsTime = min(30, max(2, (try? c.decode(Int.self, forKey: .controlsTime)) ?? 5))
        captions = (try? c.decode(Bool.self, forKey: .captions)) ?? false
        idleHours = max(0, (try? c.decode(Int.self, forKey: .idleHours)) ?? 0)
        askExit = (try? c.decode(Bool.self, forKey: .askExit)) ?? true
        askPause = (try? c.decode(Bool.self, forKey: .askPause)) ?? false
        patience = min(60, max(0, (try? c.decode(Int.self, forKey: .patience)) ?? 0))
        agent = Agent.clean((try? c.decode(String.self, forKey: .agent)) ?? "")
        previewWait = min(100, max(0, (try? c.decode(Int.self, forKey: .previewWait)) ?? 0))
        menuOrder = MenuPart.whole((try? c.decode([MenuPart].self, forKey: .menuOrder)) ?? [])
        menuOff = (try? c.decode([String].self, forKey: .menuOff)) ?? []
        menuStyle = (try? c.decode(MenuStyle.self, forKey: .menuStyle)) ?? .drop
        homeGames = (try? c.decode(Bool.self, forKey: .homeGames)) ?? true
        homeFavorites = (try? c.decode(Bool.self, forKey: .homeFavorites)) ?? true
        homeRecent = (try? c.decode(Bool.self, forKey: .homeRecent)) ?? true
        homeOrder = HomePart.whole((try? c.decode([HomePart].self, forKey: .homeOrder)) ?? [])
        heroGames = (try? c.decode(Bool.self, forKey: .heroGames)) ?? false
        heroSeconds = max(0, (try? c.decode(Int.self, forKey: .heroSeconds)) ?? 9)
        rowArt = (try? c.decode(Bool.self, forKey: .rowArt)) ?? false
        compactGuide = (try? c.decode(Bool.self, forKey: .compactGuide)) ?? false
        titleLook = (try? c.decode(TitleLook.self, forKey: .titleLook)) ?? .shelves
        listsOff = (try? c.decode([String].self, forKey: .listsOff)) ?? []
        searchScope = (try? c.decode(SearchScope.self, forKey: .searchScope)) ?? .all
        searchOrder = SearchPart.whole((try? c.decode([SearchPart].self, forKey: .searchOrder)) ?? [])
        guideSections = (try? c.decode(SectionStyle.self, forKey: .guideSections)) ?? .unfold
        fullClock = (try? c.decode(Bool.self, forKey: .fullClock)) ?? false
        animations = (try? c.decode(Bool.self, forKey: .animations)) ?? true
        pageMotion = (try? c.decode(PageMotion.self, forKey: .pageMotion)) ?? .follow
        highlightMotion = (try? c.decode(HighlightMotion.self, forKey: .highlightMotion)) ?? .lift
        iconMotion = (try? c.decode(IconMotion.self, forKey: .iconMotion)) ?? .quiet
        rainbow = (try? c.decode(Bool.self, forKey: .rainbow)) ?? false
        accent = (try? c.decode(String.self, forKey: .accent)) ?? "White"
        accentOutline = (try? c.decode(Bool.self, forKey: .accentOutline)) ?? false
        nameLook = (try? c.decode(NameLook.self, forKey: .nameLook)) ?? .white
        shieldLook = (try? c.decode(ShieldLook.self, forKey: .shieldLook)) ?? .edge
        intro = (try? c.decode(Bool.self, forKey: .intro)) ?? true
        introSound = (try? c.decode(Bool.self, forKey: .introSound)) ?? true
        launchLook = (try? c.decode(LaunchLook.self, forKey: .launchLook)) ?? .behind
        format = (try? c.decode(StreamFormat.self, forKey: .format)) ?? .automatic
        buffer = (try? c.decode(Buffer.self, forKey: .buffer)) ?? .normal
        autoplayNext = (try? c.decode(Bool.self, forKey: .autoplayNext)) ?? true
        skipIntros = (try? c.decode(SkipIntros.self, forKey: .skipIntros)) ?? .button
        pickSource = (try? c.decode(Bool.self, forKey: .pickSource)) ?? true
        previousSource = (try? c.decode(Bool.self, forKey: .previousSource)) ?? false
        firstSharpness = (try? c.decode(String.self, forKey: .firstSharpness)) ?? ""
        guideShift = (try? c.decode(Int.self, forKey: .guideShift)) ?? 0
        guideRefresh = (try? c.decode(Refresh.self, forKey: .guideRefresh)) ?? .halfDay
        listRefresh = (try? c.decode(Refresh.self, forKey: .listRefresh)) ?? .opening
        guidePast = min(48, max(0, (try? c.decode(Int.self, forKey: .guidePast)) ?? 0))
        guideAhead = min(72, max(12, (try? c.decode(Int.self, forKey: .guideAhead)) ?? 36))
        preview = (try? c.decode(Bool.self, forKey: .preview)) ?? true
        previewAllSound = (try? c.decode(Bool.self, forKey: .previewAllSound)) ?? false
        extraGuide = (try? c.decode(String.self, forKey: .extraGuide)) ?? ""
        movies = (try? c.decode(Bool.self, forKey: .movies)) ?? false
        series = (try? c.decode(Bool.self, forKey: .series)) ?? false
        scores = (try? c.decode(ScoresBar.self, forKey: .scores)) ?? .controls
        homeRow = (try? c.decode(Bool.self, forKey: .homeRow)) ?? true
        matchRate = (try? c.decode(Bool.self, forKey: .matchRate)) ?? false
        rewind = (try? c.decode(Bool.self, forKey: .rewind)) ?? true
        bigPlays = (try? c.decode(Bool.self, forKey: .bigPlays)) ?? true
        hdr = (try? c.decode(Bool.self, forKey: .hdr)) ?? false
        // Up to 4.0.110 there was "automatic" too, which was VLC.
        engine = (try? c.decode(PlayEngine.self, forKey: .engine)) ?? .aether
        // In 4.0.144 this was "titleEngine" and began as VLC, which was saved for everyone. Under a new name it starts over once.
        filmEngine = (try? c.decode(PlayEngine.self, forKey: .filmEngine)) ?? .aether
        together = (try? c.decode(Bool.self, forKey: .together)) ?? true
        defaultPlaylist = (try? c.decode(String.self, forKey: .defaultPlaylist)) ?? ""
        playlistNames = (try? c.decode([String: String].self, forKey: .playlistNames)) ?? [:]
        openLast = (try? c.decode(Bool.self, forKey: .openLast)) ?? false
        askProfile = (try? c.decode(Bool.self, forKey: .askProfile)) ?? false
        leagueLook = (try? c.decode(LeagueLook.self, forKey: .leagueLook)) ?? .columns
        playerMenu = (try? c.decode(PlayerMenuStyle.self, forKey: .playerMenu)) ?? .buttons
        showTracks = (try? c.decode([String: TrackMemory].self, forKey: .showTracks)) ?? [:]
        calendarLook = (try? c.decode(CalendarLook.self, forKey: .calendarLook)) ?? .week
        remindEarly = (try? c.decode(Int.self, forKey: .remindEarly)) ?? 0
        remindSwitch = (try? c.decode(Bool.self, forKey: .remindSwitch)) ?? false
        player = (try? c.decode(PlayerSettings.self, forKey: .player)) ?? PlayerSettings()
#if os(tvOS) || os(iOS)
        oneLook()
#endif
    }

    /// Thor no longer asks about these, so what an older version saved gives way to Thor's own.
    mutating func oneLook() {
        pageMotion = .follow
        highlightMotion = .lift
        iconMotion = .quiet
        shieldLook = .edge
        nameLook = .white
        titleLook = .shelves
        guideSections = .unfold
        playerMenu = .buttons
        calendarLook = .week
        leagueLook = .columns
        launchLook = .behind
        if menuStyle != .strip { menuStyle = .drop }
    }
}

/// The picture quality a provider writes into a channel's name.
enum Quality {
    static func of(_ name: String) -> String? {
        let words = Set(GuideFile.plain(name).uppercased().split { !$0.isLetter && !$0.isNumber }.map(String.init))
        if !words.isDisjoint(with: ["4K", "UHD"]) { return "4K" }
        if !words.isDisjoint(with: ["FHD", "1080P"]) { return "FHD" }
        if !words.isDisjoint(with: ["HD"]) { return "HD" }
        // 720p is not HD by Kaden's rule (1080p and up), so it gets its own label.
        if words.contains("720P") { return "720p" }
        return nil
    }
}

/// Picks a card colour that a channel logo stays readable on.
enum LogoTone {
    /// `pixels` is a small square image in premultiplied RGBA.
    static func pick(_ pixels: [UInt8]) -> (red: Double, green: Double, blue: Double) {
        let count = pixels.count / 4
        let side = Int(Double(count).squareRoot())
        guard side > 1 else { return (0.16, 0.16, 0.16) }
        func at(_ i: Int) -> (r: Double, g: Double, b: Double, a: Double) {
            (Double(pixels[i * 4]) / 255, Double(pixels[i * 4 + 1]) / 255, Double(pixels[i * 4 + 2]) / 255, Double(pixels[i * 4 + 3]) / 255)
        }
        // A solid tile: carry its own corner colour across the card.
        let corners = [0, side - 1, count - side, count - 1].map(at)
        if corners.allSatisfy({ $0.a > 0.95 }) {
            return (corners.map(\.r).reduce(0, +) / 4, corners.map(\.g).reduce(0, +) / 4, corners.map(\.b).reduce(0, +) / 4)
        }
        var red = 0.0, green = 0.0, blue = 0.0, colour = 0.0, light = 0.0, cover = 0.0
        for i in 0..<count {
            let p = at(i)
            guard p.a > 0.05 else { continue }
            let spread = max(p.r, p.g, p.b) - min(p.r, p.g, p.b)
            red += p.r * spread; green += p.g * spread; blue += p.b * spread
            colour += spread
            light += 0.3 * p.r + 0.59 * p.g + 0.11 * p.b
            cover += p.a
        }
        guard cover > 0 else { return (0.16, 0.16, 0.16) }
        if colour / cover < 0.12 {
            // Black logos need a light card; white and grey ones a dark card.
            return light / cover < 0.25 ? (0.86, 0.86, 0.85) : (0.16, 0.16, 0.16)
        }
        // A coloured logo: a deep shade of the same colour.
        let peak = max(red, green, blue)
        return (0.06 + 0.20 * red / peak, 0.06 + 0.20 * green / peak, 0.06 + 0.20 * blue / peak)
    }
}

/// Colours to light a page with, taken from a poster or backdrop.
enum ArtGlow {
    /// One colour for the left half and one for the right, or nil where the picture is grey.
    /// `pixels` is a small square image in premultiplied RGBA.
    static func pick(_ pixels: [UInt8]) -> [(red: Double, green: Double, blue: Double)?] {
        let side = Int(Double(pixels.count / 4).squareRoot())
        return [0, 1].map { half in
            var red = 0.0, green = 0.0, blue = 0.0, colour = 0.0, seen = 0.0
            for y in 0..<side {
                for x in (half * side / 2)..<((half + 1) * side / 2) {
                    let i = (y * side + x) * 4
                    let r = Double(pixels[i]) / 255, g = Double(pixels[i + 1]) / 255, b = Double(pixels[i + 2]) / 255
                    // Vivid pixels count most, so white titles and black borders leave no trace.
                    let vivid = max(r, g, b) - min(r, g, b)
                    red += r * vivid; green += g * vivid; blue += b * vivid
                    colour += vivid
                    seen += 1
                }
            }
            guard seen > 0, colour / seen > 0.05 else { return nil }
            // Take out most of the grey, then bring every hue to a similar, page-friendly brightness.
            let grey = 0.6 * min(red, green, blue)
            red -= grey; green -= grey; blue -= grey
            let light = 0.3 * red + 0.59 * green + 0.11 * blue
            let k = min(0.55 / max(red, green, blue), 0.28 / light)
            return (red * k, green * k, blue * k)
        }
    }
}
