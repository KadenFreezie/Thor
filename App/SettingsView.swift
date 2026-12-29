import SwiftUI
import ThorEngine

/// Settings as a screen of its own: tiles first, then for each a large mark on the left and what can be changed on the right.
struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(SportsModel.self) private var sports
    @State private var testing = false
    @Environment(\.menuOpen) private var menuOpen
    @Environment(\.pageInset) private var inset
    @Environment(\.moves) private var moves
    @Environment(\.accessibilityReduceMotion) private var still
    private let held = "Held back by Reduce Motion in the Apple TV's own settings"
    @State private var section = Demo.showsAbout ? Section.about : nil
    @State private var removing = false
    /// Which playlist the question is about. Nil for the only one.
    @State private var removed: Account?
    @State private var link = ""
    @State private var agent = ""
    /// The failovers were just cleared.
    @State private var cleared = false
    @State private var query = ""
    /// What was opened from the search.
    @State private var found: SettingsIndex.Entry?
    /// The kind of motion on show beside the choices.
    @State private var shownMotion: MotionChoice?
    @FocusState private var focus: Section?

    enum Section: String, Hashable {
        case playback, player, scores, guide, reminders
        case start, look, accent, launch, menu, motion, homePage
        case picture, sound, subtitles, connection
        case guideUpdates, listUpdates, guideTime, guidePast, guideAhead
        case order, groups, titles, movies, series, tracking
        case home, playlist, storage, news, log, about, licenses, privacy
        case channels, people, community

        /// The first page, row by row.
        static let tiles: [Section] = [.playback, .player, .guide, .scores, .reminders, .channels, .titles, .homePage,
                                       .look, .start, .people, .playlist, .storage, .community, .log, .about]

        var name: String {
            switch self {
            case .playback: return "Playback"
            case .player: return "Player"
            case .picture: return "Picture"
            case .sound: return "Sound"
            case .subtitles: return "Subtitles"
            case .connection: return "Connection"
            case .start: return "Starting Up"
            case .look: return "Look and Feel"
            case .accent: return "Colors"
            case .launch: return "Launch"
            case .menu: return "Left Menu"
            case .motion: return "Animations"
            case .homePage: return "Home Page"
            case .scores: return "Live Scores"
            case .guide: return "TV Guide"
            case .guideUpdates: return "Guide Updates"
            case .listUpdates: return "Playlist Updates"
            case .guideTime: return "Time Offset"
            case .guidePast: return "Past Shows"
            case .guideAhead: return "Upcoming Shows"
            case .reminders: return "Reminders"
            case .order: return "Order of the Groups"
            case .groups: return "Groups and Channels"
            case .titles: return "Movies and Series"
            case .movies: return "Movie Categories"
            case .series: return "Series Categories"
            case .tracking: return "Trakt and Simkl"
            case .home: return "Apple TV Home Screen"
            case .playlist: return "Playlist"
            case .storage: return "Storage"
            case .news: return "What's New"
            case .log: return "Help"
            case .channels: return "Channels"
            case .people: return "Profiles and Phone"
            case .community: return "Community"
            case .about: return "About"
            case .licenses: return "Licenses"
            case .privacy: return "Privacy"
            }
        }

        var icon: String {
            switch self {
            case .playback: return "play.fill"
            case .player: return "slider.horizontal.3"
            case .picture: return "photo.fill"
            case .sound: return "speaker.wave.3.fill"
            case .subtitles: return "captions.bubble.fill"
            case .connection: return "wifi"
            case .start: return "power"
            case .look: return "paintbrush.fill"
            case .accent: return "paintpalette.fill"
            case .launch: return "sparkles"
            case .menu: return "sidebar.left"
            case .motion: return "wand.and.rays"
            case .homePage: return "house.fill"
            case .scores: return "trophy.fill"
            case .guide: return "tv"
            case .guideUpdates, .listUpdates: return "arrow.clockwise"
            case .guideTime: return "clock.fill"
            case .guidePast: return "backward.fill"
            case .guideAhead: return "forward.fill"
            case .reminders: return "bell.fill"
            case .order: return "arrow.up.arrow.down"
            case .groups: return "eye"
            case .titles, .movies, .series: return "film"
            case .tracking: return "checkmark"
            case .home: return "square.grid.2x2.fill"
            case .playlist: return "list.bullet"
            case .storage: return "internaldrive"
            case .news: return "gift.fill"
            case .log: return "questionmark"
            case .channels: return "list.star"
            case .people: return "iphone"
            case .community: return "ellipsis.bubble"
            case .about: return "info"
            case .licenses: return "doc.text"
            case .privacy: return "hand.raised.fill"
            }
        }

        /// Where Back leads.
        var parent: Section? {
            switch self {
            case .movies, .series, .tracking: return .titles
            case .accent, .launch, .menu, .motion: return .look
            case .order, .groups: return .channels
            case .guideUpdates, .listUpdates, .guideTime, .guidePast, .guideAhead: return .guide
            case .picture, .sound, .subtitles, .connection: return .playback
            case .home: return .homePage
            case .licenses, .news, .privacy: return .about
            default: return nil
            }
        }
    }

    var body: some View {
        ZStack {
            Theme.canvas.ignoresSafeArea()
            if section == nil || section == .community {
                SettingsTiles(focus: $focus, query: $query, open: { found = nil; enter($0) }, find: find)
                    .environment(\.sought, found?.title)
                    .padding(.top, 52)
                    .padding(.leading, inset)
                    .padding(.trailing, Theme.edge)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .ignoresSafeArea()
                    .besideMenu()
                    .disabled(section == .community)
                    .opacity(section == .community ? 0.28 : 1)
                    .onChange(of: model.entries) { _, _ in if section == nil, query.isEmpty { focus = .playback } }
            } else {
                HStack(spacing: 0) {
                    emblem
                        .frame(maxWidth: .infinity)
                        .opacity(menuOpen ? 0 : 1)
                    list
                        .environment(\.rowRadius, 42)
                        .environment(\.sought, found?.target)
                        .frame(width: 900)
                        .padding(.trailing, 70)
                }
                .padding(.leading, inset)
                .ignoresSafeArea()
            }
            if section == .community { CommunityCard(close: back).transition(.scale(scale: 0.94).combined(with: .opacity)) }
        }
        .animation(.easeInOut(duration: 0.25), value: section)
        .animation(Theme.menu, value: menuOpen)
        .onChange(of: section != nil || !query.isEmpty, initial: true) { _, inside in if inside { model.stepPage = .settings } else if model.stepPage == .settings { model.stepPage = nil } }
        // What was found takes the highlight only right after it was opened or left.
        .onChange(of: query) { _, _ in found = nil }
        .onChange(of: model.steps) { _, _ in if section != nil { back() } else if !query.isEmpty { clear() } }
        .onAppear {
            link = model.preferences.extraGuide
            if !Agent.known.contains(where: { $0.value == model.preferences.agent }) { agent = model.preferences.agent }
        }
        .onDisappear {
            if model.stepPage == .settings { model.stepPage = nil }
            apply()
        }
        .alert("Remove this playlist?", isPresented: $removing) {
            Button("Remove", role: .destructive) { if let gone = removed ?? model.account { model.removePlaylist(gone) } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Its login, favorites and resume points are removed from this Apple TV.")
        }
    }

    private func enter(_ next: Section) { if next == .people { model.settingUp = true } else { open(next) } }

    private func find(_ entry: SettingsIndex.Entry) {
        guard let next = Section(rawValue: entry.section) else { return }
        found = entry
        enter(next)
    }

    /// Back from the results to the tiles.
    private func clear() {
        model.rearrange()
        query = ""
        Task {
            try? await Task.sleep(for: .milliseconds(60))
            focus = .playback
        }
    }

    private func open(_ next: Section) {
        model.rearrange()
        section = next
    }

    private func back() {
        let from = section
        model.rearrange()
        section = section?.parent
        apply()
        // The results highlight what was opened from them by themselves.
        if section == nil, !query.isEmpty { return }
        Task {
            // The list has to be back on screen before a row in it can be highlighted.
            for wait in [30, 150] {
                try? await Task.sleep(for: .milliseconds(wait))
                focus = from
            }
        }
    }

    /// Lists elsewhere reload once, after a panel that rearranges them has saved.
    private func apply() {
        Task {
            try? await Task.sleep(for: .milliseconds(60))
            model.applyHiding()
        }
    }

    // MARK: Left

    @ViewBuilder private var emblem: some View {
        VStack(spacing: 34) {
            if section == .about {
                MakerFace(size: 230)
            } else if section == .motion {
                MotionStage(shown: shownMotion ?? .page(model.preferences.pageMotion))
            } else {
                ZStack {
                    LinearGradient(colors: [Color(white: 0.34), Color(white: 0.17)], startPoint: .topLeading, endPoint: .bottomTrailing)
                    if let section { Image(systemName: section.icon).font(.system(size: 150, weight: .semibold)) }
                }
                .frame(width: 440, height: 440)
                .clipShape(RoundedRectangle(cornerRadius: 104, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 104, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 2))
            }
            Text(section == .about ? "Kaden Ward" : section?.name ?? "")
                .font(.system(size: 42, weight: .bold))
                .multilineTextAlignment(.center)
                .lineLimit(2)
            if section == .about {
                Text("Made Thor, for live TV and sports on Apple TV").font(.system(size: 26)).foregroundStyle(Theme.secondary)
            }
        }
        .id(section)
        .transition(moves ? .opacity.combined(with: .scale(scale: 0.93)) : .opacity)
    }

    // MARK: Right

    @ViewBuilder private var list: some View {
        switch section {
        // These bring their own scrolling.
        case .order: ArrangePanel(section: .live, group: nil)
        case .groups: ManagePanel(section: .live)
        case .movies: ManagePanel(section: .movies)
        case .series: ManagePanel(section: .series)
        default:
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 12) {
                    switch section {
                    case .playback: playback
                    case .player: playerRows
                    case .picture: picture
                    case .sound: sound
                    case .subtitles: subtitles
                    case .connection: connection
                    case .start: start
                    case .look: look
                    case .launch: launch
                    case .accent: AccentGrid()
                    case .menu: menuRows
                    case .motion: MotionRows(shown: $shownMotion, still: still)
                    case .homePage: homePage
                    case .scores: scores
                    case .guide: guide
                    case .guideUpdates: guideUpdates
                    case .listUpdates: listUpdates
                    case .guideTime: guideTime
                    case .guidePast: guidePast
                    case .guideAhead: guideAhead
                    case .reminders: reminders
                    case .titles: titles
                    case .tracking: TrackingRows()
                    case .home: home
                    case .playlist: playlist
                    case .storage: storage
                    case .news: NewVersionRows()
                    case .log: TestLogRows()
                    case .about: about
                    case .licenses: LicenseRows()
                    case .privacy: PrivacyRows()
                    case .channels: channels
                    default: EmptyView()
                    }
                }
                .padding(.horizontal, 30)
                .padding(.vertical, 56)
            }
            .id(section)
            .focusSection()
        }
    }

    private func link(_ target: Section) -> some View {
        PanelRow(title: target.name, icon: "chevron.right") { open(target) }.focused($focus, equals: target)
    }

    private func toggle(_ title: String, note: String? = nil, _ path: WritableKeyPath<Preferences, Bool>) -> some View {
        PanelRow(title: title, note: note, value: model.preferences[keyPath: path] ? "On" : "Off") {
            model.setPreferences { $0[keyPath: path].toggle() }
        }
    }

    @ViewBuilder private var channels: some View {
        PanelHeading(text: "Live TV")
        link(.order)
        link(.groups)
    }

    private func pick<T: Equatable>(_ choices: [(name: String, value: T)], _ path: WritableKeyPath<Preferences, T>) -> some View {
        ForEach(choices.indices, id: \.self) { i in
            PanelRow(title: choices[i].name, icon: radio(model.preferences[keyPath: path] == choices[i].value)) {
                model.setPreferences { $0[keyPath: path] = choices[i].value }
            }
        }
    }

    @ViewBuilder private var playerRows: some View {
        PanelHeading(text: "Controls stay up for")
        pick([("3 seconds", 3), ("5 seconds", 5), ("10 seconds", 10)], \.controlsTime)
        PanelHeading(text: "Leaving a channel goes to")
        pick([("The guide, at that channel", true), ("The page you came from", false)], \.toGuide)
        Text("Games you open from Sports always go back to Sports.").font(.system(size: 24)).foregroundStyle(Theme.faint).padding(.horizontal, 22)
        PanelHeading(text: "Stop when nobody presses anything for")
        pick([("Never stop", 0), ("2 hours", 2), ("4 hours", 4), ("6 hours", 6)], \.idleHours)
    }

    @ViewBuilder private var start: some View {
        PanelHeading(text: "Every time Thor opens")
        toggle("Always ask who's watching", note: "Goes to the profiles after the launch animation, even with only one", \.askProfile)
        toggle("Open on the last channel", note: "Thor starts with what you watched last", \.openLast)
        PanelHeading(text: "Start with")
        pick(StartPage.allCases.map { ($0.name, $0) }, \.startPage)
    }

    /// Everything about how Thor looks and moves starts here.
    @ViewBuilder private var look: some View {
        let preferences = model.preferences
        PanelHeading(text: "Style")
        PanelRow(title: "Colors", note: "The accent color, and what is selected", value: Accent.named(preferences.accent).name, icon: "chevron.right") { open(.accent) }
            .focused($focus, equals: .accent)
        PanelRow(title: "Launch", note: "The animation and its sound", value: preferences.intro ? preferences.launchLook.name : "Off", icon: "chevron.right") { open(.launch) }
            .focused($focus, equals: .launch)
        PanelRow(title: "Left menu", note: "Shield, Thor's name, opening and pages", value: preferences.menuStyle.name, icon: "chevron.right") { open(.menu) }
            .focused($focus, equals: .menu)
        PanelRow(title: "Animations", note: "Pages, the highlight and icons", value: preferences.animations && !still ? "On" : "Off", icon: "chevron.right") { open(.motion) }
            .focused($focus, equals: .motion)
        PanelHeading(text: "Guide")
        toggle("Compact guide", note: "Lower rows, so more channels fit", \.compactGuide)
        PanelHeading(text: "Leagues in Sports")
        pick(LeagueLook.allCases.map { ($0.name, $0) }, \.leagueLook)
    }

    @ViewBuilder private var launch: some View {
        PanelHeading(text: "When Thor opens")
        toggle("Launch animation", note: still ? held : "Thor's name and the shield, every time you open Thor", \.intro)
        if model.preferences.intro {
            toggle("Launch sound", note: "In 5.1, with the animation", \.introSound)
            // Also says how the last one went, for finding out why nothing is heard.
            PanelRow(title: "Play it now", note: model.preferences.introSound ? "Last sound: \(model.opening ? "…" : LaunchSound.report)" : nil, icon: "play.fill") { model.introShows += 1 }
            PanelHeading(text: "Animation")
            pick(LaunchLook.allCases.map { ($0.name, $0) }, \.launchLook)
        }
    }

    @ViewBuilder private var menuRows: some View {
        PanelHeading(text: "Shield by Thor's name")
        ShieldPicker()
        PanelHeading(text: "Thor's name")
        ThorNamePicker()
        PanelHeading(text: "Opening and closing")
        ForEach(MenuStyle.allCases, id: \.self) { style in
            PanelRow(title: style.name, note: style.note, icon: radio(model.preferences.menuStyle == style)) {
                model.setPreferences { $0.menuStyle = style }
            }
        }
        PanelHeading(text: "Show in the menu")
        ForEach([(Page.search, "Search"), (.sports, "Sports"), (.favorites, "Favorites")], id: \.0) { page, name in
            let off = model.preferences.menuOff.contains(page.rawValue)
            PanelRow(title: name, value: off ? "Off" : "On") {
                model.setPreferences { if off { $0.menuOff.removeAll { $0 == page.rawValue } } else { $0.menuOff.append(page.rawValue) } }
            }
        }
        toggle("Movies", \.movies)
        toggle("Series", \.series)
        Text("Home, Live TV and Settings always stay.").font(.system(size: 22)).foregroundStyle(Theme.faint).padding(.horizontal, 34).padding(.top, 10)
    }

    @ViewBuilder private var homePage: some View {
        PanelHeading(text: "Show on Home")
        toggle("Games", \.homeGames)
        toggle("Favorite channels", \.homeFavorites)
        toggle("Recent channels", \.homeRecent)
        PanelHeading(text: "Outside Thor")
        link(.home)
    }

    @ViewBuilder private var playback: some View {
        let preferences = model.preferences, player = preferences.player
        PanelHeading(text: "Picture and sound")
        choice("Picture", note: "Shape, colors, upscaling and motion", player.shape.name, .picture)
        choice("Sound", note: "Surround, voices, leveling and delay", player.language.name, .sound)
        choice("Subtitles", note: "Language, size and style", preferences.captions ? "On" : "Off", .subtitles)
        choice("Connection", note: "Buffer, reconnecting, format and User-Agent", preferences.buffer.name, .connection)
        PanelHeading(text: "Live TV")
        toggle("Pause and rewind live TV", note: "Keeps what you're watching until you change the channel", \.rewind)
        if preferences.rewind {
            toggle("Big plays on the timeline", note: "Marks each score in a game once you've seen it. Swipe near one to go back to it", \.bigPlays)
            toggle("Ask before leaving a pause", note: "So that Back doesn't lose your place", \.askPause)
        }
        PanelHeading(text: "Engine for live channels")
        ForEach(PlayEngine.allCases, id: \.self) { choice in
            PanelRow(title: choice.name, note: choice.note, icon: radio(choice == preferences.engine)) {
                EngineMemory.forget()
                model.setPreferences { $0.engine = choice }
            }
        }
    }

    /// Goes to the next choice with every click.
    private func cycle(_ title: String, note: String? = nil, _ value: String, _ change: @escaping (inout PlayerSettings) -> Void) -> some View {
        PanelRow(title: title, note: note, value: value) { model.setPlayer(change) }
    }

    @ViewBuilder private var picture: some View {
        let player = model.preferences.player
        PanelHeading(text: "Picture")
        cycle("Aspect ratio", player.shape.name) { $0.shape = $0.shape.next }
        cycle("Smooth motion", note: "Deinterlacing, for channels sent in 1080i", player.smoothing.name) { $0.smoothing = $0.smoothing.next }
        cycle("Upscaling", note: "Sharper SD and 720p channels, with AetherEngine", player.upscale ? "On" : "Off") { $0.upscale.toggle() }
        toggle("Match the frame rate", note: "Needs Match Content > Match Frame Rate in the Apple TV's settings", \.matchRate)
        toggle("True HDR and Dolby Vision", note: "For live channels on VLC. Needs Match Content > Match Dynamic Range", \.hdr)
        PanelHeading(text: "Colors, with VLC")
        cycle("Look", player.look.name) { $0.look = $0.look.next }
        cycle("Brightness", PlayerSettings.step(player.brightness)) { $0.brightness = PlayerSettings.after($0.brightness) }
        cycle("Contrast", PlayerSettings.step(player.contrast)) { $0.contrast = PlayerSettings.after($0.contrast) }
        cycle("Color", PlayerSettings.step(player.color)) { $0.color = PlayerSettings.after($0.color) }
        PanelRow(title: "Reset picture", icon: "arrow.counterclockwise") { model.setPlayer { $0.resetPicture() } }
        hint("Movies and series always play with VLC. AetherEngine shows live channels in their own colors.")
    }

    @ViewBuilder private var sound: some View {
        let player = model.preferences.player
        PanelHeading(text: "Sound")
        cycle("Audio language", note: "When a channel has several", player.language.name) { $0.language = $0.language.next }
        cycle("Surround by default", note: "Starts with 5.1 when a channel has stereo too", player.surround ? "On" : "Off") { $0.surround.toggle() }
        cycle("Clearer voices", player.voices.name) { $0.voices = $0.voices.next }
        cycle("Tone", note: "With VLC", player.tone.name) { $0.tone = $0.tone.next }
        cycle("Volume boost", note: "With VLC", player.loudness.name) { $0.loudness = $0.loudness.next }
        PanelHeading(text: "Volume leveling, with AetherEngine")
        ForEach(PlayerSettings.Leveling.allCases, id: \.self) { one in
            PanelRow(title: one.name, note: one.note, icon: radio(one == player.leveling)) { model.setPlayer { $0.leveling = one } }
        }
        PanelHeading(text: "Audio delay, for lip sync")
        HStack(spacing: 10) {
            PanelRow(title: "Sound earlier", icon: "minus") { model.setPlayer { $0.soundDelay = PlayerSettings.delay(before: $0.soundDelay) } }
            PanelRow(title: "Sound later", icon: "plus") { model.setPlayer { $0.soundDelay = PlayerSettings.delay(after: $0.soundDelay) } }
        }
        hint(player.soundDelay == 0 ? "Off. Every channel starts with what you set here." : "\(PlayerSettings.delay(player.soundDelay)), on every channel.")
        if player.voices != .off || player.leveling != .off { hint("With AetherEngine, clearer voices and leveling turn Dolby Atmos into ordinary surround.") }
    }

    @ViewBuilder private var subtitles: some View {
        let player = model.preferences.player
        PanelHeading(text: "Subtitles")
        toggle("Switch on by themselves", note: "When a stream has them", \.captions)
        cycle("Subtitle language", player.textLanguage == .automatic ? "Same as the sound" : player.textLanguage.name) { $0.textLanguage = $0.textLanguage.next }
        cycle("Subtitle size", player.textSize.name) { $0.textSize = $0.textSize.next }
        cycle("Subtitle style", player.textStyle.name) { $0.textStyle = $0.textStyle.next }
        hint("Only VLC shows subtitles. For subtitles on live channels, pick VLC in Settings > Playback.")
    }

    @ViewBuilder private var connection: some View {
        let preferences = model.preferences
        PanelHeading(text: "Buffer")
        ForEach(Buffer.allCases, id: \.self) { choice in
            PanelRow(title: choice.name, note: choice.note, icon: radio(choice == preferences.buffer)) { model.setPreferences { $0.buffer = choice } }
        }
        PanelHeading(text: "When a stream fails")
        PanelRow(title: "Reconnect", note: "How long the picture may stand still first", value: preferences.patience == 0 ? "Automatic" : "After \(preferences.patience) s") {
            let all = [0, 5, 10, 20, 30]
            model.setPreferences { $0.patience = all[((all.firstIndex(of: $0.patience) ?? 0) + 1) % all.count] }
        }
        PanelRow(title: "Clear failovers", note: "Channels that went over to VLC try AetherEngine again", value: cleared ? "Cleared" : "\(EngineMemory.count)", icon: "arrow.counterclockwise") {
            EngineMemory.forget()
            cleared = true
        }
        PanelHeading(text: "Live stream format")
        ForEach(StreamFormat.allCases, id: \.self) { choice in
            PanelRow(title: choice.name, icon: radio(choice == preferences.format)) { model.setPreferences { $0.format = choice } }
        }
        cycle("HLS quality", note: "For HLS channels that come in several sizes", preferences.player.pieces.name) { $0.pieces = $0.pieces.next }
        PanelHeading(text: "User-Agent")
        ForEach(Agent.known, id: \.name) { one in
            PanelRow(title: one.value.isEmpty ? "Default" : one.name, icon: radio(preferences.agent == one.value)) {
                agent = ""
                model.setPreferences { $0.agent = one.value }
            }
        }
        TextField("Your own, optional", text: $agent)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .fieldBase()
            .onSubmit { model.setPreferences { $0.agent = Agent.clean(agent) } }
        hint("What your provider is told Thor is. Leave it on Default unless your provider only lets certain apps in.")
    }

    @ViewBuilder private var scores: some View {
        PanelHeading(text: "Scores")
        PanelRow(title: "Hide all scores", note: "Games and channels stay. Thor stops checking for live scores.", value: sports.hidesScores ? "On" : "Off") {
            sports.edit { $0.hideScores.toggle() }
        }
        if !sports.hidesScores {
            PanelHeading(text: "Show over the picture")
            ForEach(ScoresBar.allCases, id: \.self) { choice in
                PanelRow(title: choice.title, icon: radio(choice == model.preferences.scores)) { model.setPreferences { $0.scores = choice } }
            }
        } else {
            Text("Scores over the picture and big plays on the timeline are off too.").font(.system(size: 24)).foregroundStyle(Theme.faint).padding(22)
        }
        if let news = sports.news {
            Text(news).font(.system(size: 24)).foregroundStyle(Theme.faint).padding(22)
        }
    }

    /// A row that leads to its choices, and says which one is picked.
    private func choice(_ title: String, note: String? = nil, _ value: String, _ target: Section) -> some View {
        PanelRow(title: title, note: note, value: value, icon: "chevron.right") { open(target) }.focused($focus, equals: target)
    }

    private func hint(_ words: String) -> some View {
        Text(words).font(.system(size: 24)).foregroundStyle(Theme.faint).padding(.horizontal, 34).padding(.top, 10)
    }

    static func offset(_ hours: Int) -> String { hours == 0 ? "On time" : String(format: "%+d h", hours) }

    @ViewBuilder private var guide: some View {
        let preferences = model.preferences
        PanelHeading(text: "Updates")
        choice("Update TV guide", preferences.guideRefresh.name, .guideUpdates)
        choice("Update playlists", note: model.listsUpdated.map { "Updated \(AppModel.moment($0))" }, preferences.listRefresh.name, .listUpdates)
        PanelRow(title: "Update TV guide now", note: model.guideStatus, icon: "arrow.clockwise") { Task { await model.loadGuide(force: true) } }
        TextField("Extra guide link (XMLTV), optional", text: $link)
            .keyboardType(.URL)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .fieldBase()
            .onSubmit {
                model.setPreferences { $0.extraGuide = link.trimmingCharacters(in: .whitespaces) }
                Task { await model.loadGuide(force: true) }
            }
        PanelHeading(text: "Time")
        choice("Time offset", note: "For shows listed too early or too late", Self.offset(preferences.guideShift), .guideTime)
        choice("Past shows", GuideSpan.name(preferences.guidePast), .guidePast)
        choice("Upcoming shows", GuideSpan.name(preferences.guideAhead), .guideAhead)
        PanelHeading(text: "Reminders")
        toggle("Reminders change the channel", note: "By themselves, when the show or game starts", \.remindSwitch)
        PanelHeading(text: "Moving through the guide")
        toggle("Play channels as you highlight them", note: "When off, nothing plays until you click a channel", \.preview)
        if preferences.preview {
            PanelRow(title: "Wait before a channel plays", note: "How long the highlight has to rest on it", value: preferences.previewWait == 0 ? "Automatic" : String(format: "%g s", Double(preferences.previewWait) / 10)) {
                let all = [0, 5, 10, 20, 30]
                model.setPreferences { $0.previewWait = all[((all.firstIndex(of: $0.previewWait) ?? 0) + 1) % all.count] }
            }
            toggle("Sound for every channel", note: "When off, you only hear the channel you just watched", \.previewAllSound)
        }
    }

    @ViewBuilder private var guideUpdates: some View {
        PanelHeading(text: "Update the TV guide")
        pick(Refresh.allCases.map { ($0.name, $0) }, \.guideRefresh)
        hint("This happens while Thor is open. An update that was missed is made up for when you open it.")
    }

    @ViewBuilder private var listUpdates: some View {
        PanelHeading(text: "Update the playlists")
        pick(Refresh.allCases.map { ($0.name, $0) }, \.listRefresh)
        hint("New channels show up in the guide by themselves. Favorites, order and hidden channels stay as they are.")
    }

    @ViewBuilder private var guideTime: some View {
        let shift = model.preferences.guideShift
        let eight = Calendar.current.date(bySettingHour: 20, minute: 0, second: 0, of: Date()) ?? Date()
        let moved = eight.addingTimeInterval(Double(shift) * 3600)
        PanelHeading(text: "Move every show")
        HStack(spacing: 10) {
            PanelRow(title: "Earlier", icon: "minus") { model.setPreferences { $0.guideShift = max(-12, $0.guideShift - 1) } }
            Text(Self.offset(shift)).font(.system(size: 26, weight: .semibold)).frame(width: 150)
            PanelRow(title: "Later", icon: "plus") { model.setPreferences { $0.guideShift = min(12, $0.guideShift + 1) } }
        }
        hint(shift == 0 ? "Shows are at the times your provider gives."
                        : "What your provider lists at \(eight.formatted(date: .omitted, time: .shortened)) is shown at \(moved.formatted(date: .omitted, time: .shortened)).")
    }

    @ViewBuilder private var guidePast: some View {
        PanelHeading(text: "Go back in the guide")
        pick(GuideSpan.pasts.map { (GuideSpan.name($0), $0) }, \.guidePast)
        hint("When this is on, left in the guide goes back in time first. Back still opens the menu. Some providers don't list past shows.")
    }

    @ViewBuilder private var guideAhead: some View {
        PanelHeading(text: "Look ahead in the guide")
        pick(GuideSpan.aheads.map { (GuideSpan.name($0), $0) }, \.guideAhead)
        hint("As far as your provider's guide goes. More days take longer to load.")
    }

    @ViewBuilder private var reminders: some View {
        PanelHeading(text: "Remind me")
        ForEach([0, 5, 15], id: \.self) { minutes in
            PanelRow(title: minutes == 0 ? "When it starts" : "\(minutes) minutes before", icon: radio(minutes == model.preferences.remindEarly)) {
                model.setPreferences { $0.remindEarly = minutes }
            }
        }
        if model.preferences.remindSwitch { hint("Reminders wait for the start, because they change the channel. That switch is in Settings > TV Guide.") }
        PanelHeading(text: "Try it").task { await sports.loadAhead() }
        PanelRow(title: "Test a game reminder", note: testing ? "On its way. Go to any screen, or start a channel" : "Comes up in about 10 seconds, on whatever screen you're on",
                 value: testing ? "Sent" : nil, icon: "bell.badge") {
            // One that is on right now, if there is one, so that Watch can be tried as well.
            model.testReminder(sports.ahead.first)
            testing = true
            Task {
                try? await Task.sleep(for: .seconds(15))
                testing = false
            }
        }
        PanelHeading(text: "Coming up")
        ForEach(model.library.reminders) { reminder in
            PanelRow(title: reminder.title, note: reminder.start.formatted(.dateTime.weekday(.abbreviated)) + " " + reminder.start.formatted(date: .omitted, time: .shortened)
                        + (reminder.channel.map { " · \($0.title)" } ?? ""), icon: "trash") { model.toggle(reminder) }
        }
        if model.library.reminders.isEmpty {
            Text("Click a later show in the guide, or open an upcoming game in Sports.")
                .font(.system(size: 24)).foregroundStyle(Theme.faint).padding(.horizontal, 34)
        }
    }

    @ViewBuilder private var titles: some View {
        PanelHeading(text: "Movies")
        toggle("Show movies", \.movies)
        if model.preferences.movies { link(.movies) }
        PanelHeading(text: "Series")
        toggle("Show series", \.series)
        if model.preferences.series {
            link(.series)
            toggle("Play the next episode automatically", \.autoplayNext)
        }
        if !TrackService.offered.isEmpty {
            PanelHeading(text: "What you've watched")
            PanelRow(title: Section.tracking.name, note: "Add what you watch to your profile there", value: model.tracker.summary(model.profile.id), icon: "chevron.right") { open(.tracking) }
                .focused($focus, equals: .tracking)
        }
    }

    @ViewBuilder private var home: some View {
        toggle("Channels and games above your apps", note: "Shown while Thor is highlighted in the top row", \.homeRow)
        if model.preferences.homeRow, AppModel.isFromApple {
            Text("Keep Thor in the top row of the home screen and highlight it to see your favorite channels and games.")
                .font(.system(size: 22)).foregroundStyle(Theme.faint).padding(.horizontal, 34).padding(.top, 10)
        } else if model.preferences.homeRow {
            // What can go wrong when Thor is sideloaded.
            let seen = HomeRowStore.lastReport()
            PanelHeading(text: "How it's going")
            PanelRow(title: "Ready to show", note: model.homeRowWay == "" ? "This certificate lets Thor share nothing with the home screen" : model.homeRowWay.map { "Shared by \($0)" } ?? "Being prepared",
                     value: "\(model.homeRowCount)") {}
            PanelRow(title: "Last asked for", note: seen.map { "The home screen \($0.text)" } ?? "The home screen hasn't started Thor's extension yet",
                     value: seen.map { $0.at.formatted(date: .omitted, time: .shortened) } ?? "Never") {}
            Text(HomeRowStore.obstacle() ?? "The extension is installed and signed. Keep Thor in the top row of the home screen, highlight it and wait a few seconds. If it stays \"Never\", restart the Apple TV once.")
                .font(.system(size: 22)).foregroundStyle(Theme.faint).padding(.horizontal, 34).padding(.top, 10)
        }
    }

    @ViewBuilder private var playlist: some View {
        VStack(spacing: 14) {
            line("Provider", model.account?.name ?? "–")
            line(model.account?.isList == true ? "Kind" : "Username", model.account?.isList == true ? "M3U list" : model.account?.username ?? "–")
            line("Status", model.info?.status ?? "–")
            line("Expires", model.info?.expires.map { $0.formatted(date: .long, time: .omitted) } ?? "No end date")
            line("Streams at once", model.info?.maxConnections.map(String.init) ?? "–")
        }
        .padding(30)
        if model.accounts.count > 1 {
            PanelRow(title: "Use all playlists as one", note: "One guide, one search and one set of favorites", value: model.preferences.together ? "On" : "Off") {
                model.setTogether(!model.preferences.together)
            }
        }
        PanelRow(title: "Reload channels and titles", icon: "arrow.clockwise") { Task { await model.reload() } }
        PanelRow(title: "Add another playlist", icon: "plus") { model.addingPlaylist = true }
        if model.accounts.count > 1 {
            PanelHeading(text: "Remove a playlist")
            ForEach(model.accounts) { account in
                PanelRow(title: account.name, note: account.isList ? "M3U list" : account.username, value: account.id == model.account?.id ? "Main" : nil, icon: "trash") {
                    removed = account
                    removing = true
                }
            }
        } else {
            PanelRow(title: "Remove this playlist", icon: "trash") { removed = nil; removing = true }
        }
    }

    private var storage: some View { StorageRows() }

    @ViewBuilder private var about: some View {
        PanelHeading(text: "Thor")
        PanelRow(title: "What's New", value: model.newVersion.map { "\($0.name) is out" }, icon: "chevron.right") { open(.news) }.focused($focus, equals: .news)
        PanelRow(title: "Version", value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "–") {}
        PanelRow(title: "Built by", value: "Kaden Ward") {}
        PanelRow(title: "Playback", note: "© VideoLAN, LGPL 2.1", value: "VLCKit") {}
        PanelRow(title: "Playback", note: "© Vincent Herbst, LGPL 3. Uses FFmpeg", value: "AetherEngine \(EnginePlayer.version)") {}
        PanelRow(title: "Scores and schedules", value: "TheSportsDB") {}
        link(.privacy)
        link(.licenses)
        if let crash = Trail.report {
            PanelHeading(text: "Closed by itself")
            PanelRow(title: crash.step, note: crash.off.map { "Switched off: \($0.name)" },
                     value: crash.at.formatted(date: .abbreviated, time: .shortened)) {}
            if let error = crash.error {
                Text(error).font(.system(size: 22)).foregroundStyle(Theme.faint).padding(.horizontal, 34)
            }
        }
    }

    private func line(_ name: String, _ value: String) -> some View {
        HStack {
            Text(name).foregroundStyle(Theme.secondary)
            Spacer()
            Text(value).fontWeight(.semibold).lineLimit(1)
        }
        .font(.system(size: 26))
    }
}
