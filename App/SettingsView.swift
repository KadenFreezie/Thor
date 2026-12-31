import SwiftUI
import ThorEngine

/// What the highlighted row does, in one line at the bottom of the page.
@Observable
final class HelpLine { var text = "" }

private struct HelpKey: EnvironmentKey { static let defaultValue: HelpLine? = nil }

extension EnvironmentValues {
    /// Rows on a page with such a line leave their notes to it.
    var helpLine: HelpLine? {
        get { self[HelpKey.self] }
        set { self[HelpKey.self] = newValue }
    }
}

/// Settings as a screen of its own: nine tiles, and one page behind each. Only what needs a picture or a list of its own lies any deeper.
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
    @State private var editing: Account?
    @State private var link = ""
    @State private var agent = ""
    @State private var subtitleKey = ""
    /// The failovers were just cleared.
    @State private var cleared = false
    @State private var clearing = false
    @State private var query = ""
    /// What was opened from the search.
    @State private var found: SettingsIndex.Entry?
    /// The kind of motion on show beside the choices.
    @State private var shownMotion: MotionChoice?
    /// The way to open the guide's sections on show beside the choices.
    @State private var shownSections: SectionStyle?
    /// The same for the layout of Movies & TV.
    @State private var shownLook: TitleLook?
    @State private var help = HelpLine()
    /// The choices of a row, over the page.
    @State private var asking: Asking?
    @FocusState private var focus: Section?
    /// A row on one of the nine pages, by its title.
    @FocusState private var row: String?

    enum Section: String, Hashable {
        case player, media, guide, sports, titles, lists, shown, look, help
        case connection, colors, theater, agent
        case order, groups, reminders, recordings
        case accent, motion, launch, menu, menuMotion, sections, menuOrder, home, homeRows, search
        case playlist, link, storage
        case layout, movieOrder, seriesOrder, movies, series, tracking, jellyfin, rows
        case people, sync, news, log, community, about, privacy, licenses

        /// The first page, row by row.
        static let tiles: [Section] = [.player, .media, .guide, .sports, .titles, .lists, .shown, .look, .help]
        /// One of the nine, rather than something that lies deeper.
        var isPlace: Bool { Self.tiles.contains(self) }

        var name: String {
            switch self {
            case .player: return "Player"
            case .recordings: return "Recordings"
            case .media: return "Picture and Sound"
            case .guide: return "TV Guide"
            case .sports: return "Sports"
            case .look: return "Appearance"
            case .lists: return "Playlists"
            case .titles: return "Movies and TV"
            case .help: return "Profiles and Help"
            case .shown: return "Menus and Home"
            case .connection: return "Connection"
            case .menuMotion: return "Left Menu Opening"
            case .colors: return "Picture Colors"
            case .theater: return "Home Theater"
            case .agent: return "User-Agent"
            case .order: return "Order of the Groups"
            case .groups: return "Groups and Channels"
            case .sections: return "Guide Sections Opening"
            case .reminders: return "Your Reminders"
            case .accent: return "Colors"
            case .motion: return "Animations"
            case .launch: return "Launch"
            case .menu: return "Left Menu"
            case .home: return "Apple TV Home Screen"
            case .homeRows: return "Order of the Rows"
            case .menuOrder: return "Order of the Pages"
            case .search: return "Search"
            case .playlist: return "Playlist Details"
            case .link: return "Extra Guide Link"
            case .storage: return "Storage"
            case .layout: return "Movies & TV Layout"
            case .movieOrder: return "Order of the Movie Categories"
            case .seriesOrder: return "Order of the TV Show Categories"
            case .movies: return "Movie Categories"
            case .series: return "TV Show Categories"
            case .tracking: return "Trakt and Simkl"
            case .jellyfin: return "Jellyfin"
            case .rows: return "Lists on Home and Discover"
            case .people: return "Profiles and Phone Setup"
            case .sync: return "Thor account"
            case .news: return "What's New"
            case .log: return "Report a Problem"
            case .community: return "Community"
            case .about: return "About Thor"
            case .privacy: return "Privacy"
            case .licenses: return "Licenses"
            }
        }

        var icon: String {
            switch self {
            case .player: return "play.fill"
            case .recordings: return "record.circle"
            case .media: return "speaker.wave.2.fill"
            case .guide: return "calendar"
            case .sports: return "trophy.fill"
            case .look: return "paintbrush.fill"
            case .lists: return "list.bullet"
            case .titles, .movies, .series: return "film"
            case .help: return "person.crop.circle"
            case .shown: return "house.fill"
            case .connection: return "antenna.radiowaves.left.and.right"
            case .menuMotion: return "sidebar.left"
            case .colors: return "camera.filters"
            case .theater: return "hifispeaker.2.fill"
            case .agent: return "network"
            case .order, .movieOrder, .seriesOrder: return "arrow.up.arrow.down"
            case .layout: return "rectangle.grid.2x2.fill"
            case .groups: return "eye"
            case .sections: return "list.bullet.indent"
            case .reminders: return "bell.fill"
            case .accent: return "paintpalette.fill"
            case .motion: return "wand.and.rays"
            case .launch: return "sparkles"
            case .menu: return "sidebar.left"
            case .home: return "square.grid.2x2.fill"
            case .homeRows, .menuOrder: return "arrow.up.arrow.down"
            case .search: return "magnifyingglass"
            case .playlist: return "list.bullet"
            case .link: return "link"
            case .storage: return "internaldrive"
            case .tracking: return "checkmark"
            case .jellyfin: return "server.rack"
            case .rows: return "list.star"
            case .people: return "iphone"
            case .sync: return "arrow.triangle.2.circlepath"
            case .news: return "gift.fill"
            case .log: return "questionmark"
            case .community: return "ellipsis.bubble"
            case .about: return "info"
            case .privacy: return "hand.raised.fill"
            case .licenses: return "doc.text"
            }
        }

        /// Where Back leads.
        var parent: Section? {
            switch self {
            case .connection: return .player
            case .agent: return .connection
            case .colors, .theater: return .media
            case .order, .groups, .reminders, .recordings: return .guide
            case .menuOrder, .home, .homeRows, .search: return .shown
            case .accent, .motion, .menu, .layout: return .look
            case .launch, .menuMotion, .sections: return .motion
            case .playlist, .link, .storage: return .lists
            case .movieOrder, .seriesOrder, .movies, .series, .tracking, .jellyfin, .rows: return .titles
            case .people, .sync, .news, .log, .community, .about: return .help
            case .privacy, .licenses: return .about
            default: return nil
            }
        }
    }

    var body: some View {
        screen
        .animation(.easeInOut(duration: 0.25), value: section)
        .animation(Theme.menu, value: menuOpen)
        .animation(Theme.spring, value: asking == nil)
        .onChange(of: section != nil || !query.isEmpty, initial: true) { _, inside in if inside { model.stepPage = .settings } else if model.stepPage == .settings { model.stepPage = nil } }
        // What was found takes the highlight only right after it was opened or left.
        .onChange(of: query) { _, _ in found = nil }
        .onChange(of: model.steps) { _, _ in if asking != nil { answered() } else if section != nil { back() } else if !query.isEmpty { clear() } }
        .onAppear {
            link = model.preferences.extraGuide
            if !Agent.known.contains(where: { $0.value == model.preferences.agent }) { agent = model.preferences.agent }
        }
        .onDisappear {
            if model.stepPage == .settings { model.stepPage = nil }
            apply()
        }
        .fullScreenCover(item: $editing) { LoginView(editing: $0) }
        .alert("Remove this playlist?", isPresented: $removing) {
            Button("Remove", role: .destructive) { if let gone = removed ?? model.account { model.removePlaylist(gone) } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Its login, favorites and resume points are removed from this Apple TV.")
        }
        .onChange(of: Tour.shared.step, initial: true) { _, step in toured(step) }
        .alert("Delete every recording?", isPresented: $clearing) {
            Button("Delete all", role: .destructive) { model.rearrange(); model.recordings.deleteAll() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("What is being recorded or planned stays.")
        }
    }

    /// The guided tour points at rows on this page.
    private func toured(_ step: TourStep?) {
        guard step == .phone || step == .again else { return }
        found = nil
        query = ""
        section = .help
    }

    private var screen: some View {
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
                    .onChange(of: model.entries) { _, _ in if section == nil, query.isEmpty { focus = .player } }
            } else if section?.isPlace == true {
                place
                    .disabled(asking != nil)
                    .opacity(asking == nil ? 1 : 0.35)
            } else {
                HStack(spacing: 0) {
                    emblem
                        .frame(maxWidth: .infinity)
                        .opacity(menuOpen ? 0 : 1)
                    list
                        .tiledRows()
                        .environment(\.sought, found?.target)
                        .disabled(asking != nil)
                        .opacity(asking == nil ? 1 : 0.35)
                        .frame(width: 900)
                        .padding(.trailing, 70)
                }
                .padding(.leading, inset)
                .ignoresSafeArea()
            }
            if section == .community { CommunityCard(close: back).transition(.scale(scale: 0.94).combined(with: .opacity)) }
            if let asking { ChoiceCard(asking: asking, close: answered).transition(.move(edge: .trailing).combined(with: .opacity)) }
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
            focus = .player
        }
    }

    private func open(_ next: Section) {
        model.rearrange()
        help.text = ""
        section = next
    }

    private func back() {
        let from = section
        model.rearrange()
        help.text = ""
        // From the search it goes back to the results, however deep the setting lies.
        if found != nil, !query.isEmpty { section = nil } else { section = section?.parent }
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

    /// Closes the choices and goes back to their row.
    private func answered() {
        guard let title = asking?.title else { return }
        model.rearrange()
        asking = nil
        Task {
            for wait in [40, 150] {
                try? await Task.sleep(for: .milliseconds(wait))
                if asking == nil { row = title }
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

    // MARK: One of the nine

    private var place: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 0) {
                Text(section?.name ?? "")
                    .font(.system(size: 60, weight: .heavy))
                    .lineLimit(3)
                    .padding(.top, 120)
                    .padding(.trailing, 30)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .opacity(menuOpen ? 0 : 1)
                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 10) {
                        switch section {
                        case .player: player
                        case .media: media
                        case .guide: guide
                        case .sports: games
                        case .look: look
                        case .lists: lists
                        case .titles: titles
                        case .help: helping
                        case .shown: shown
                        default: EmptyView()
                        }
                    }
                    .padding(.horizontal, 30)
                    .padding(.top, 40)
                    .padding(.bottom, 60)
                }
                .id(section)
                .tiledRows()
                .environment(\.sought, found?.target)
                .environment(\.helpLine, help)
                .frame(width: 1160)
                .focusSection()
            }
            HelpText(help: help)
        }
        .padding(.leading, inset)
        .padding(.trailing, 70)
        .ignoresSafeArea()
    }

    private func toggle(_ title: String, note: String? = nil, _ path: WritableKeyPath<Preferences, Bool>) -> some View {
        PanelRow(title: title, note: note, value: model.preferences[keyPath: path] ? "On" : "Off") {
            model.setPreferences { $0[keyPath: path].toggle() }
        }
    }

    /// A row that leads to a page of its own, and says what is set there.
    private func link(_ title: String, _ target: Section, note: String? = nil, value: String? = nil) -> some View {
        PanelRow(title: title, note: note, value: value, icon: "chevron.right") { enter(target) }.focused($focus, equals: target)
    }

    /// A row with a few choices, which come up over the page.
    private func pick(_ title: String, note: String? = nil, _ value: String, _ choices: [Asking.Choice]) -> some View {
        PanelRow(title: title, note: note, value: value, icon: "chevron.up.chevron.down") {
            model.rearrange()
            asking = Asking(title: title, choices: choices)
        }
        .focused($row, equals: title)
    }

    private func pick<T: Equatable>(_ title: String, note: String? = nil, _ choices: [(name: String, value: T)], _ path: WritableKeyPath<Preferences, T>, _ words: ((T) -> String?)? = nil) -> some View {
        let now = model.preferences[keyPath: path]
        return pick(title, note: note, choices.first { $0.value == now }?.name ?? "Your own", choices.map { one in
            Asking.Choice(name: one.name, note: words?(one.value), on: one.value == now) { model.setPreferences { $0[keyPath: path] = one.value } }
        })
    }

    private func pick<T: Equatable & CaseIterable>(_ title: String, note: String? = nil, named: (T) -> String, _ path: WritableKeyPath<Preferences, T>, _ words: ((T) -> String?)? = nil) -> some View {
        pick(title, note: note, T.allCases.map { (name: named($0), value: $0) }, path, words)
    }

    private func radios<T: Equatable>(_ choices: [(name: String, value: T)], _ path: WritableKeyPath<Preferences, T>) -> some View {
        ForEach(choices.indices, id: \.self) { i in
            PanelRow(title: choices[i].name, icon: radio(model.preferences[keyPath: path] == choices[i].value)) {
                model.setPreferences { $0[keyPath: path] = choices[i].value }
            }
        }
    }

    // MARK: Player

    @ViewBuilder private var player: some View {
        let preferences = model.preferences
        PanelHeading(text: "Live TV")
        toggle("Pause and rewind live TV", note: "Keeps what you're watching until you change the channel.", \.rewind)
        if preferences.rewind { toggle("Ask before leaving a pause", note: "So that Back doesn't lose your place.", \.askPause) }
        toggle("Start over and past shows", note: "Where your provider keeps them. Hold the click on a channel in the guide.", \.catchUp)
        pick("Controls stay up for", note: "How long the time bar and the buttons stay.", [("3 seconds", 3), ("5 seconds", 5), ("10 seconds", 10)], \.controlsTime)
        pick("Leaving a channel goes to", note: "Games you open from Sports always go back to Sports.", [("The guide", true), ("The page before", false)], \.toGuide)
        pick("Stop when nobody presses anything", note: "Counts from the last press on the remote.", [("Never", 0), ("After 2 hours", 2), ("After 4 hours", 4), ("After 6 hours", 6)], \.idleHours)
        PanelHeading(text: "Movies and episodes")
        toggle("Ask before leaving a movie or show", note: "Your place is saved either way.", \.askExit)
        toggle("Play the next episode", note: "By itself, during the credits where Thor knows when they start. Back keeps them on.", \.autoplayNext)
        toggle("Show what's playing", note: "Resolution, HDR and sound for a few seconds as a movie or episode starts.", \.player.showBadges)
        pick("Skip intros and recaps", note: "Where TheIntroDB or the file says when they are.", named: { $0.name }, \.skipIntros) { $0.note }
        PanelHeading(text: "When something doesn't play")
        link("Connection", .connection, note: "Engines, buffer, reconnecting, stream format and what your provider is told.")
    }

    @ViewBuilder private var connection: some View {
        let preferences = model.preferences
        PanelHeading(text: "Connection")
        pick("Engine for live channels", note: "VLC steps in by itself when a channel needs it.", preferences.engine.name, PlayEngine.allCases.map { one in
            Asking.Choice(name: one.name, note: one.note, on: one == preferences.engine) {
                EngineMemory.forget()
                model.setPreferences { $0.engine = one }
            }
        })
        pick("Engine for movies and episodes", note: "VLC steps in by itself when a title needs it.", preferences.filmEngine.name, PlayEngine.allCases.map { one in
            Asking.Choice(name: one.name, note: one.titleNote, on: one == preferences.filmEngine) {
                EngineMemory.forget()
                model.setPreferences { $0.filmEngine = one }
            }
        })
        pick("Buffer", note: "Longer is steadier. Shorter changes channels faster.", named: { $0.name }, \.buffer) { $0.note }
        pick("Reconnect", note: "How long the picture may stand still before Thor asks for the channel again.",
             [("Automatic", 0), ("After 5 s", 5), ("After 10 s", 10), ("After 20 s", 20), ("After 30 s", 30)], \.patience)
        pick("Live stream format", note: "Only change this if channels don't start.", named: { $0.name }, \.format)
        pick("HLS quality", note: "For HLS channels that come in several sizes.", named: { $0.name }, \.player.pieces)
        link("User-Agent", .agent, note: "What your provider is told Thor is. For providers that only let certain apps in.", value: preferences.agent.isEmpty ? "Default" : Agent.name(preferences.agent))
        PanelRow(title: "Clear failovers", note: "Channels and titles that went over to VLC try AetherEngine again.", value: cleared ? "Cleared" : "\(EngineMemory.count)", icon: "arrow.counterclockwise") {
            EngineMemory.forget()
            cleared = true
        }
    }

    @ViewBuilder private var agents: some View {
        PanelHeading(text: "User-Agent")
        ForEach(Agent.known, id: \.name) { one in
            PanelRow(title: one.value.isEmpty ? "Default" : one.name, icon: radio(model.preferences.agent == one.value)) {
                agent = ""
                model.setPreferences { $0.agent = one.value }
            }
        }
        TextField("Your own, optional", text: $agent)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .fieldBase("Your own, optional", agent)
            .onSubmit { model.setPreferences { $0.agent = Agent.clean(agent) } }
        hint("Leave it on Default unless your provider only lets certain apps in.")
    }

    // MARK: Recordings

    @ViewBuilder private var recordings: some View {
        let all = model.recordings
        if !all.running.isEmpty {
            PanelHeading(text: "Recording now")
            ForEach(all.running) { one in
                PanelRow(title: one.title, note: "\(one.channel.title), until \(AppModel.moment(one.until)). Click to stop. What there is so far is kept.", value: "Stop", icon: "stop.circle.fill") {
                    model.rearrange()
                    all.stop(one.id)
                }
            }
        }
        if !all.planned.isEmpty {
            PanelHeading(text: "Coming up")
            ForEach(all.planned) { one in
                PanelRow(title: one.title, note: "\(one.channel.title). Click to call it off. Thor has to be open at that time.", value: AppModel.moment(one.start), icon: "xmark.circle") {
                    model.rearrange()
                    all.stop(one.id)
                }
            }
        }
        PanelHeading(text: "Your recordings")
        if all.finished.isEmpty {
            hint("Nothing yet. Hold the click on a show in the guide and choose Record, or open Options while you watch.")
        }
        ForEach(all.finished) { one in
            let there = one.state == .done
            PanelRow(title: one.title, note: there ? "\(one.channel.title), \(AppModel.moment(one.start)). Hold the click to delete it.\(one.gaps > 0 ? " It was interrupted." : "")" : "\(one.why ?? "It didn't work"). Click to remove it.",
                     value: there ? Kept.text(Recordings.size(of: one)) : "Failed", icon: there ? "play.fill" : "trash") {
                if there { model.play(one.playable) } else { model.rearrange(); all.delete(one.id) }
            }
            .contextMenu {
                if there { Button("Start from the beginning") { model.play(one.playable, fromStart: true) } }
                Button("Delete", role: .destructive) { model.rearrange(); all.delete(one.id) }
            }
        }
        PanelHeading(text: "How to record")
        pick("Start early", note: "For shows that begin before their time.", [("On time", 0), ("1 minute", 1), ("5 minutes", 5), ("10 minutes", 10)], \.recordEarly)
        pick("End late", note: "For games that run over.", [("On time", 0), ("2 minutes", 2), ("10 minutes", 10), ("30 minutes", 30), ("1 hour", 60)], \.recordLate)
        pick("Delete old recordings", note: "Watched or not.", [("Never", 0), ("After 7 days", 7), ("After 30 days", 30)], \.recordKeep)
        if !all.finished.isEmpty { PanelRow(title: "Delete every recording", icon: "trash") { clearing = true } }
        PanelRow(title: "Space left", note: "The Apple TV may delete recordings by itself when it runs out of space.", value: Kept.text(Recordings.free)) {}
        hint("Thor records only while it's open. Going to the home screen, or switching the TV off together with the Apple TV, interrupts it.")
    }

    // MARK: Picture and sound

    @ViewBuilder private var media: some View {
        PanelHeading(text: "Picture")
        pick("Aspect ratio", note: "How the picture fills the screen.", named: { $0.name }, \.player.shape)
        pick("Smooth motion", note: "Deinterlacing, for channels sent in 1080i.", named: { $0.name }, \.player.smoothing)
        toggle("Upscaling", note: "Sharper SD and 720p channels, with AetherEngine.", \.player.upscale)
        toggle("Match the frame rate", note: "Needs Match Content > Match Frame Rate in the Apple TV's settings.", \.matchRate)
        toggle("True HDR and Dolby Vision", note: "For live channels on VLC. Needs Match Content > Match Dynamic Range.", \.hdr)
        link("Picture colors", .colors, note: "Look, brightness, contrast and color, with VLC.", value: model.preferences.player.look.name)
        PanelHeading(text: "Sound")
        pick("Preferred audio language", note: "What channels, movies and episodes start with, when they have it.", named: { $0.name }, \.player.language)
        toggle("Surround by default", note: "Starts with 5.1 when a channel has stereo too.", \.player.surround)
        pick("Clearer voices", note: "Makes speech louder than the rest. Turns Dolby Atmos into ordinary surround.", named: { $0.name }, \.player.voices)
        pick("Volume leveling", note: "With AetherEngine. Turns Dolby Atmos into ordinary surround.", named: { $0.name }, \.player.leveling) { $0.note }
        pick("Volume boost", note: "With VLC.", named: { $0.name }, \.player.loudness)
        pick("Tone", note: "With VLC.", named: { $0.name }, \.player.tone)
        link("Home theater", .theater, note: "For a receiver or soundbar: Atmos speakers, lossless sound, pass-through, audio delay, and the full Dolby Vision layer.")
        PanelHeading(text: "Subtitles")
        toggle("Subtitles by default", note: "On from the start, for movies, episodes and channels that have them.", \.captions)
        pick("Preferred subtitle language", note: "Without subtitles in it, none come on.", named: { $0 == .automatic ? "Same as the sound" : $0.name }, \.player.textLanguage)
        pick("Subtitle size", named: { $0.name }, \.player.textSize)
        pick("Subtitle style", named: { $0.name }, \.player.textStyle)
        toggle("Softer subtitles in HDR", note: "With AetherEngine. White letters are very bright over an HDR picture.", \.player.softText)
        toggle("Read subtitles aloud", note: "Movies and episodes with AetherEngine, in the Apple TV's own voice. Not picture subtitles, as most discs have.", \.player.readAloud)
        TextField("OpenSubtitles key", text: $subtitleKey)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .fieldBase("OpenSubtitles key", subtitleKey)
            .onSubmit { OnlineSubtitles.key = subtitleKey }
            .onAppear { subtitleKey = OnlineSubtitles.key }
        hint("To search subtitles online from the player. Make a free account at opensubtitles.com, create an API key there, and type it here: the iPhone's keyboard can paste it.")
    }

    /// What only matters with a receiver, a soundbar or discs copied whole.
    @ViewBuilder private var theater: some View {
        PanelHeading(text: "Sound")
        toggle("Lossless surround", note: "TrueHD, DTS-HD and DTS in movies, up to 7.1. Needs a receiver, or a soundbar on eARC. On older ARC it plays as stereo.", \.player.lossless)
        pick("Atmos speakers", note: "Your speakers, for the height effects of TrueHD Atmos and DTS:X in movies. Needs a Dolby Atmos receiver or soundbar.", named: { $0.name }, \.player.speakers)
        toggle("Pass-through", note: "Experimental: your receiver decodes Dolby and DTS itself. Turn the volume down first, wrong gear plays loud noise. Needs Continuous Audio Connection off on the Apple TV.", \.player.passthrough)
        pick("Audio delay", note: "For a soundbar that is out of step with the picture.", PlayerSettings.delays.map { (name: PlayerSettings.delay($0), value: $0) }, \.player.soundDelay)
        PanelHeading(text: "Picture")
        toggle("Full Dolby Vision layer", note: "For 4K Blu-ray rips with a full enhancement layer. Dolby Digital Plus Atmos plays as ordinary surround.", \.player.fullLayer)
    }

    @ViewBuilder private var colors: some View {
        let player = model.preferences.player
        PanelHeading(text: "Colors, with VLC")
        PanelRow(title: "Look", value: player.look.name) { model.setPlayer { $0.look = $0.look.next } }
        PanelRow(title: "Brightness", value: PlayerSettings.step(player.brightness)) { model.setPlayer { $0.brightness = PlayerSettings.after($0.brightness) } }
        PanelRow(title: "Contrast", value: PlayerSettings.step(player.contrast)) { model.setPlayer { $0.contrast = PlayerSettings.after($0.contrast) } }
        PanelRow(title: "Color", value: PlayerSettings.step(player.color)) { model.setPlayer { $0.color = PlayerSettings.after($0.color) } }
        PanelRow(title: "Reset picture", icon: "arrow.counterclockwise") { model.setPlayer { $0.resetPicture() } }
        hint("Movies and TV shows always play with VLC. AetherEngine shows live channels in their own colors.")
    }

    // MARK: Guide

    static func offset(_ hours: Int) -> String { hours == 0 ? "On time" : String(format: "%+d h", hours) }
    private static let hours = (-12...12).map { (name: offset($0), value: $0) }

    @ViewBuilder private var guide: some View {
        let preferences = model.preferences
        PanelHeading(text: "Channels")
        link("Order of the groups", .order, note: "Move groups up and down.")
        link("Hide groups and channels", .groups, note: "What the guide, search and Home leave out.")
        PanelRow(title: "One entry per channel", note: "ABC, ABC HD and ABC FHD become one.", value: preferences.fold ? "On" : "Off") { model.toggleFold() }
        PanelHeading(text: "Guide")
        toggle("Play channels as you highlight them", note: "When off, nothing plays until you click a channel.", \.preview)
        if preferences.preview {
            pick("Wait before a channel plays", note: "How long the highlight has to rest on it.",
                 [("Automatic", 0), ("0.5 s", 5), ("1 s", 10), ("2 s", 20), ("3 s", 30)], \.previewWait)
            toggle("Sound for every channel", note: "When off, you only hear the channel you just watched.", \.previewAllSound)
        }
        pick("Past shows", note: "How far left goes back in the guide.", GuideSpan.pasts.map { (name: GuideSpan.name($0), value: $0) }, \.guidePast)
        pick("Upcoming shows", note: "How far ahead the guide looks. More days take longer to load.", GuideSpan.aheads.map { (name: GuideSpan.name($0), value: $0) }, \.guideAhead)
        pick("Time offset", note: "For shows listed too early or too late.", Self.hours, \.guideShift)
        if preferences.catchUp { pick("Past shows time correction", note: "For when starting over plays the wrong show.", Self.hours, \.archiveShift) }
        PanelHeading(text: "Reminders")
        pick("Remind me", note: preferences.remindSwitch ? "Waits for the start, because reminders change the channel." : "On whatever screen of Thor you're on.",
             [("When it starts", 0), ("5 minutes before", 5), ("15 minutes before", 15)], \.remindEarly)
        toggle("Reminders change the channel", note: "By themselves, when the show or game starts.", \.remindSwitch)
        link("Your reminders", .reminders, note: "See them, remove them, or try one.", value: "\(model.library.reminders.count)")
        PanelHeading(text: "Recording")
        link("Recordings", .recordings, note: "What you recorded, what is coming up, and how to record.", value: model.recordings.isBusy ? "Recording" : nil)
    }

    @ViewBuilder private var reminders: some View {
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
            PanelRow(title: reminder.title, note: reminder.start.formatted(.dateTime.weekday(.abbreviated)) + " " + reminder.start.timeOfDay
                        + (reminder.channel.map { " · \($0.title)" } ?? ""), icon: "trash") { model.toggle(reminder) }
        }
        if model.library.reminders.isEmpty {
            Text("Click a later show in the guide, or open an upcoming game in Sports.")
                .font(.system(size: 24)).foregroundStyle(Theme.faint).padding(.horizontal, 34)
        }
    }

    // MARK: Sports

    @ViewBuilder private var games: some View {
        PanelHeading(text: "Scores")
        PanelRow(title: "Hide all scores", note: "No spoilers anywhere. Games and channels stay.", value: sports.hidesScores ? "On" : "Off") {
            sports.edit { $0.hideScores.toggle() }
        }
        if !sports.hidesScores {
            pick("Live scores in the player", note: "Over the picture while you watch.", named: { $0.title }, \.scores)
            if model.preferences.rewind { toggle("Big plays on the timeline", note: "Marks each score in a game once you've seen it. Swipe near one to go back to it.", \.bigPlays) }
        }
        if let news = sports.news { hint(news) }
    }

    // MARK: Appearance

    /// Everything about how Thor looks and moves.
    @ViewBuilder private var look: some View {
        let preferences = model.preferences
        PanelHeading(text: "Style")
        link("Colors", .accent, note: "The accent color, and how the selected item looks.", value: Accent.named(preferences.accent).name)
        link("Animations", .motion, note: "Everything that moves: the launch, pages, the highlight, icons and what opens.", value: preferences.animations && !still ? "On" : "Off")
        link("Left menu", .menu, note: "The shield and Thor's name.", value: preferences.shieldLook.name)
        toggle("24-hour clock", note: "Times as 19:30 rather than 7:30 PM.", \.fullClock)
        PanelHeading(text: "Layouts")
        if model.showsTitles { link("Movies & TV layout", .layout, note: "Shelves, a filter bar, filters on the side or genre tiles.", value: preferences.titleLook.name) }
        pick("Player menu", note: "In a movie or episode, press down. Buttons open a small card over the picture, Side panel shows everything on the right.", named: { $0.name }, \.playerMenu)
        if model.showsTitles { pick("Calendar layout", note: "The next seven days side by side, or a row of posters for each day.", named: { $0.name }, \.calendarLook) }
        pick("Leagues in Sports", note: "How the Leagues page is laid out.", named: { $0.name }, \.leagueLook)
        toggle("Compact guide", note: "Lower rows, so more channels fit.", \.compactGuide)
    }

    // MARK: Menus and Home

    /// What is in the left menu, on Home and above the apps, and where Thor starts.
    @ViewBuilder private var shown: some View {
        menuShown
        homeShown
        startShown
    }

    @ViewBuilder private var menuShown: some View {
        PanelHeading(text: "In the left menu")
        ForEach([(Page.search, "Search"), (.sports, "Sports"), (.favorites, "Favorites"), (.recordings, "Recordings")] + (model.showsTitles ? [(Page.discover, "Discover")] : []), id: \.0) { page, name in
            let off = model.preferences.menuOff.contains(page.rawValue)
            PanelRow(title: name, value: off ? "Off" : "On") {
                model.setPreferences { if off { $0.menuOff.removeAll { $0 == page.rawValue } } else { $0.menuOff.append(page.rawValue) } }
            }
        }
        toggle("Show movies", note: "In the menu, on Home and in search.", \.movies)
        toggle("Show TV shows", note: "In the menu, on Home and in search.", \.series)
        link("Order of the pages", .menuOrder, note: "Which page comes first in the menu. Home, Live TV and Settings always stay.")
    }

    @ViewBuilder private var homeShown: some View {
        PanelHeading(text: "On Home")
        toggle("Games", \.homeGames)
        toggle("Favorite channels", \.homeFavorites)
        toggle("Recent channels", \.homeRecent)
        toggle("Recorded shows", \.homeRecordings)
        link("Order of the rows", .homeRows, note: "Which row comes first on Home, and which last.")
        PanelHeading(text: "Big picture")
        pick("Change every", note: "On Home and Discover. Left from the first button and right from the last one change it by hand.",
             [5, 7, 9, 12, 15, 20, 30, 60].map { (name: "\($0) seconds", value: $0) } + [(name: "Only by hand", value: 0)], \.heroSeconds)
        toggle("Games in the big picture", note: "On Home, before movies and TV shows.", \.heroGames)
        toggle("Artwork behind rows", note: "Keeps a picture behind the posters while you move through them.", \.rowArt)
    }

    @ViewBuilder private var startShown: some View {
        let preferences = model.preferences
        PanelHeading(text: "When Thor opens")
        pick("Start with", note: "The first page you see.", named: { $0.name }, \.startPage)
        toggle("Open on the last channel", note: "Starts with what you watched last.", \.openLast)
        toggle("Always ask who's watching", note: "Starts at the profiles every time, even with only one.", \.askProfile)
        PanelHeading(text: "Elsewhere")
        link("Search", .search, note: "What it looks through, and what comes first.", value: preferences.searchScope.name)
        link("Apple TV home screen", .home, note: "Channels and games above your apps, while Thor is highlighted.", value: preferences.homeRow ? "On" : "Off")
    }

    @ViewBuilder private var homeRows: some View {
        let order = HomePart.whole(model.preferences.homeOrder)
        ForEach(order, id: \.self) { part in
            let now = order.firstIndex(of: part) ?? 0
            pick(part.name, "\(now + 1)", order.indices.map { place in
                Asking.Choice(name: place == 0 ? "Top" : place == order.count - 1 ? "Bottom" : "Place \(place + 1)", note: nil, on: place == now) {
                    model.setPreferences { $0.homeOrder = HomePart.moved(part, to: place, in: $0.homeOrder) }
                }
            })
        }
        hint("Click a row to choose its place. Rows with nothing in them don't show. Live TV shows only while there are no favorite or recent channels.")
    }

    @ViewBuilder private var menuOrder: some View {
        // Settings is open, so this is what the menu shows on every page.
        let order = model.menuParts
        ForEach(order, id: \.self) { part in
            let now = order.firstIndex(of: part) ?? 0
            pick(part.name, "\(now + 1)", order.indices.map { place in
                Asking.Choice(name: place == 0 ? "Top" : place == order.count - 1 ? "Bottom" : "Place \(place + 1)", note: nil, on: place == now) {
                    model.setPreferences { $0.menuOrder = MenuPart.moved(part, to: place, among: order, in: $0.menuOrder) }
                }
            })
        }
        if model.preferences.menuOrder != MenuPart.allCases {
            PanelRow(title: "Back to Thor's order", icon: "arrow.counterclockwise") {
                // The row goes away with the click.
                model.rearrange()
                model.setPreferences { $0.menuOrder = MenuPart.allCases }
            }
        }
        hint("Click a page to choose its place. Update, Settings and your profile stay at the bottom.")
    }

    @ViewBuilder private var searching: some View {
        PanelHeading(text: "Search in")
        radios(SearchScope.allCases.map { ($0.name, $0) }, \.searchScope)
        if !model.showsTitles { hint("Movies and TV shows are off in Settings > Menus and Home, so only live TV is searched.") }
        if model.preferences.searchScope != .live {
            PanelHeading(text: "Order of the results")
            let order = SearchPart.whole(model.preferences.searchOrder)
            ForEach(order.indices, id: \.self) { place in
                // One press moves a kind up, and the first one to the end, so that every order is a few presses away.
                PanelRow(title: ["First", "Second", "Third"][place], value: order[place].name, icon: "arrow.up.arrow.down") {
                    model.setPreferences { $0.searchOrder = SearchPart.moved(order[place], to: place == 0 ? order.count - 1 : place - 1, in: order) }
                }
            }
            hint("Click one to move it up. The first one swaps with the last.")
        }
    }

    @ViewBuilder private var launch: some View {
        PanelHeading(text: "When Thor opens")
        toggle("Launch animation", note: still ? held : "Thor's name and the shield, every time you open Thor", \.intro)
        if model.preferences.intro {
            toggle("Launch sound", note: "A calm swell, with the animation", \.introSound)
            // Also says how the last one went, for finding out why nothing is heard.
            PanelRow(title: "Play it now", note: model.preferences.introSound ? "Last sound: \(model.opening ? "…" : LaunchSound.report)" : nil, icon: "play.fill") { model.introShows += 1 }
            PanelHeading(text: "Animation")
            radios(LaunchLook.allCases.map { ($0.name, $0) }, \.launchLook)
        }
    }

    @ViewBuilder private var menuRows: some View {
        PanelHeading(text: "Shield by Thor's name")
        ShieldPicker()
        PanelHeading(text: "Thor's name")
        ThorNamePicker()
    }

    @ViewBuilder private var menuStyles: some View {
        PanelHeading(text: "Opening and closing")
        ForEach(MenuStyle.allCases, id: \.self) { style in
            PanelRow(title: style.name, note: style.note, icon: radio(model.preferences.menuStyle == style)) {
                model.setPreferences { $0.menuStyle = style }
            }
        }
    }

    /// Above the choices in Animations: what else moves, each with a page of its own.
    @ViewBuilder private var moving: some View {
        let preferences = model.preferences
        PanelHeading(text: "What opens")
        link("Launch", .launch, note: "The animation when Thor opens, and its sound.", value: preferences.intro ? preferences.launchLook.name : "Off")
        link("Left menu opening", .menuMotion, note: "How it opens and closes.", value: preferences.menuStyle.name)
        link("Guide sections opening", .sections, note: "How the list of groups opens when you go left in the guide.", value: preferences.guideSections.name)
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
                     value: seen.map { $0.at.timeOfDay } ?? "Never") {}
            Text(HomeRowStore.obstacle() ?? "The extension is installed and signed. Keep Thor in the top row of the home screen, highlight it and wait a few seconds. If it stays \"Never\", restart the Apple TV once.")
                .font(.system(size: 22)).foregroundStyle(Theme.faint).padding(.horizontal, 34).padding(.top, 10)
        }
    }

    // MARK: Playlists

    @ViewBuilder private var lists: some View {
        let preferences = model.preferences
        PanelHeading(text: "Your playlists")
        link("Playlist details", .playlist, note: "Login, end date, order, editing and removing.", value: model.info?.status ?? model.account.map { model.title(of: $0) })
        PanelRow(title: "Add another playlist", note: "An Xtream login or an M3U link.", icon: "plus") { model.addingPlaylist = true }
        if model.accounts.count > 1 {
            PanelRow(title: "Use all playlists as one", note: "One guide, one search and one set of favorites.", value: preferences.together ? "On" : "Off") {
                model.setTogether(!preferences.together)
            }
            pick("Default playlist", note: "Comes first, and the guide's list opens on it.", model.defaultAccount.map { model.title(of: $0) } ?? "",
                 model.accounts.map { one in Asking.Choice(name: model.title(of: one), on: one.id == model.defaultAccount?.id) { model.setDefault(one) } })
        }
        PanelHeading(text: "Updates")
        pick("Update playlists", note: (model.listsUpdated.map { "Last updated \(AppModel.moment($0)). " } ?? "") + "Happens while Thor is open.", named: { $0.name }, \.listRefresh)
        pick("Update TV guide", note: model.guideStatus, named: { $0.name }, \.guideRefresh)
        PanelRow(title: "Update everything now", note: model.updateTrouble ?? "Channels, titles and the guide.", value: model.update == .working ? "Updating" : model.update == .done ? "Up to date" : model.update == .failed ? "Didn't work" : nil,
                 icon: "arrow.clockwise") { Task { await model.updateAll() } }
        link("Extra guide link", .link, note: "An XMLTV link, for channels your provider has no guide for.", value: preferences.extraGuide.isEmpty ? "None" : "On")
        link("Storage", .storage, note: "What Thor keeps to load faster.")
    }

    @ViewBuilder private var guideLink: some View {
        PanelHeading(text: "An XMLTV guide of your own")
        TextField("Extra guide link (XMLTV), optional", text: $link)
            .keyboardType(.URL)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .fieldBase("Extra guide link (XMLTV), optional", link)
            .onSubmit {
                model.setPreferences { $0.extraGuide = link.trimmingCharacters(in: .whitespaces) }
                Task { await model.loadGuide(force: true) }
            }
        PanelRow(title: "Update TV guide now", note: model.guideStatus, icon: "arrow.clockwise") { Task { await model.loadGuide(force: true) } }
        hint("Used for channels your provider has no guide for.")
    }

    @ViewBuilder private var playlist: some View {
        let several = model.accounts.count > 1
        PanelHeading(text: several ? "Your playlists" : "Your playlist")
        ForEach(model.accounts) { account in
            let primary = several && account.id == model.defaultAccount?.id
            PlaylistCard(account: account, name: model.title(of: account), info: model.infos[account.id],
                         first: account.id == model.accounts.first?.id, primary: primary) { editing = account }
            HStack(spacing: 24) {
                if several {
                    // Not disabled when there is nothing to do: the highlight would jump away.
                    Button(primary ? "Primary" : "Make primary") { model.makePrimary(account) }.opacity(primary ? 0.5 : 1)
                }
                Button("Edit") { editing = account }
                if several {
                    Button { model.move(account, by: -1) } label: { Image(systemName: "arrow.up") }
                        .opacity(account.id == model.accounts.first?.id ? 0.5 : 1)
                        .accessibilityLabel("Move up")
                    Button { model.move(account, by: 1) } label: { Image(systemName: "arrow.down") }
                        .opacity(account.id == model.accounts.last?.id ? 0.5 : 1)
                        .accessibilityLabel("Move down")
                }
                Button("Remove") {
                    removed = account
                    removing = true
                }
                Spacer(minLength: 0)
            }
            .buttonStyle(PillStyle())
            .padding(.vertical, 8)
            .focusSection()
            PlaylistName(account: account)
        }
        hint(several ? "The primary playlist comes first in the guide. The arrows change the order." : "Edit changes its login. Favorites stay.")
    }

    // MARK: Movies and series

    @ViewBuilder private var titles: some View {
        // First, because it decides what all the rest is about.
        PanelHeading(text: "Your own server")
        link("Jellyfin", .jellyfin, note: "Sign in, and its movies and TV shows are in Thor, in place of your provider's.", value: model.jellyfin?.serverName ?? "Off")
        if model.jellyfin?.catalogs == true {
            PanelRow(title: "Auto play first source", note: "Play takes the first source your server found. Off, it shows them all to pick from.", value: model.preferences.pickSource ? "Off" : "On") {
                model.setPreferences { $0.pickSource.toggle() }
            }
            toggle("Auto play previous source", note: "A movie or show you've watched plays with the source you had before.", \.previousSource)
            PanelRow(title: "Sources first", note: "Where there are several, Play takes the first of this sharpness.", value: model.preferences.firstSharpness.isEmpty ? "Server's order" : model.preferences.firstSharpness) {
                let all = ["", "4K", "1080p", "720p"]
                model.setPreferences { $0.firstSharpness = all[((all.firstIndex(of: $0.firstSharpness) ?? 0) + 1) % all.count] }
            }
        }
        PanelHeading(text: "Movies & TV")
        if model.showsTitles {
            link("Lists", .rows, note: "Trending, popular and anime from Trakt, and lists you add with a link.")
        } else {
            hint("Movies and TV shows are off. Switch them on in Settings > Menus and Home.")
        }
        if model.preferences.movies {
            link("Movie categories", .movies, note: "Pick the ones to show.")
            link("Order of the movie categories", .movieOrder, note: "Move them up and down.")
        }
        if model.preferences.series {
            link("TV show categories", .series, note: "Pick the ones to show.")
            link("Order of the TV show categories", .seriesOrder, note: "Move them up and down.")
        }
        if !TrackService.offered.isEmpty {
            PanelHeading(text: "What you've watched")
            link("Trakt and Simkl", .tracking, note: "Adds what you watch to your profile there.", value: model.tracker.summary(model.profile.id))
        }
    }

    // MARK: Profiles and help

    @ViewBuilder private var helping: some View {
        PanelHeading(text: "Profiles")
        link("Profiles and phone setup", .people, note: "Scan a code to change names, pictures and backups on your phone.", value: model.profile.name)
            .tourSpot("phone")
        if Sync.isOffered { link(model.sync.code == nil ? "Create a Thor account" : "Thor account", .sync, note: "The same favorites and styles on every Apple TV.", value: model.sync.code == nil ? nil : "On") }
        PanelHeading(text: "Help")
        PanelRow(title: "Tutorial", note: "The tour from the first start, once more.", icon: "questionmark.circle") { model.tutorial = true }
            .tourSpot("again")
        link("Report a problem", .log, note: "Opens the test log on your phone, to copy and send.")
        if Community.isShown { link("Community", .community, note: "Thor's Discord, for help, new versions and ideas.", value: Community.isOpen ? nil : "Opening soon") }
        PanelHeading(text: "About")
        link("What's New", .news, note: "What changed in this version.", value: model.newVersion.map { "\($0.name) is out" } ?? AppModel.version)
        link("About Thor", .about, note: "Who made it, what it is built with, and your privacy.", value: "Kaden Ward")
    }

    // MARK: Deeper pages, on the left

    @ViewBuilder private var emblem: some View {
        VStack(spacing: 34) {
            if section == .about {
                MakerFace(size: 230)
            } else if section == .motion {
                MotionStage(shown: shownMotion ?? .page(model.preferences.pageMotion))
            } else if section == .layout {
                LayoutStage(look: shownLook ?? model.preferences.titleLook)
            } else if section == .sections {
                SectionStage(style: shownSections ?? model.preferences.guideSections)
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

    // MARK: Deeper pages, on the right

    @ViewBuilder private var list: some View {
        switch section {
        // These bring their own scrolling.
        case .order: ArrangePanel(section: .live, group: nil)
        case .movieOrder: ArrangePanel(section: .movies, group: nil)
        case .seriesOrder: ArrangePanel(section: .series, group: nil)
        case .groups: ManagePanel(section: .live)
        case .movies: ManagePanel(section: .movies)
        case .series: ManagePanel(section: .series)
        default:
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 12) {
                    switch section {
                    case .connection: connection
                    case .recordings: recordings
                    case .agent: agents
                    case .colors: colors
                    case .theater: theater
                    case .sections: SectionRows(shown: $shownSections)
                    case .layout: LayoutRows(shown: $shownLook)
                    case .reminders: reminders
                    case .accent: AccentGrid()
                    case .motion:
                        moving
                        MotionRows(shown: $shownMotion, still: still)
                    case .launch: launch
                    case .menu: menuRows
                    case .menuMotion: menuStyles
                    case .home: home
                    case .homeRows: homeRows
                    case .menuOrder: menuOrder
                    case .search: searching
                    case .playlist: playlist
                    case .link: guideLink
                    case .storage: StorageRows()
                    case .tracking: TrackingRows()
                    case .jellyfin: JellyfinRows()
                    case .rows: ListRows()
                    case .sync: SyncRows()
                    case .news: NewVersionRows()
                    case .log: TestLogRows()
                    case .about: about
                    case .privacy: PrivacyRows()
                    case .licenses: LicenseRows()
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

    private func hint(_ words: String) -> some View {
        Text(words).font(.system(size: 24)).foregroundStyle(Theme.faint).padding(.horizontal, 34).padding(.top, 10)
    }

    @ViewBuilder private var about: some View {
        PanelHeading(text: "Thor")
        PanelRow(title: "Version", value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "–") {}
        PanelRow(title: "Built by", value: "Kaden Ward") {}
        PanelRow(title: "Playback", note: "© VideoLAN, LGPL 2.1", value: "VLCKit") {}
        PanelRow(title: "Playback", note: "© Vincent Herbst, LGPL 3. Uses FFmpeg", value: "AetherEngine \(EnginePlayer.version)") {}
        PanelRow(title: "Scores and schedules", value: "TheSportsDB") {}
        PanelRow(title: "When intros and credits are", value: "TheIntroDB") {}
        PanelRow(title: "Calendar, missing episode and cast pictures", note: "tvmaze.com, CC BY-SA", value: "TVmaze") {}
        PanelRow(title: "Cast pictures", value: "Trakt") {}
        if MovieDatabase.isOn { PanelRow(title: "About movies and TV shows", note: MovieDatabase.notice, value: "TMDB") {} }
        link("Privacy", .privacy)
        link("Licenses", .licenses)
        if let crash = Trail.report {
            PanelHeading(text: "Closed by itself")
            PanelRow(title: crash.step, note: crash.off.map { "Switched off: \($0.name)" },
                     value: crash.at.dayAndTime) {}
            if let error = crash.error {
                Text(error).font(.system(size: 22)).foregroundStyle(Theme.faint).padding(.horizontal, 34)
            }
        }
    }
}

/// A playlist and everything known about its subscription. A click changes its login.
private struct PlaylistCard: View {
    let account: Account
    let name: String
    let info: AccountInfo?
    /// The one a search result lands on.
    let first: Bool
    let primary: Bool
    let edit: () -> Void
    @Environment(\.sought) private var sought
    @Environment(AppModel.self) private var model
    @FocusState private var here: Bool
    @State private var size: (groups: Int, channels: Int)? = nil

    var body: some View {
        Button(action: edit) {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 20) {
                    Text(name).font(.system(size: 34, weight: .bold)).lineLimit(1)
                    Spacer()
                    if primary { Image(systemName: "star.fill").font(.system(size: 28)) }
                    Image(systemName: "pencil").font(.system(size: 28))
                }
                Divider()
                HStack(alignment: .top, spacing: 20) {
                    fact(account.isList ? "Kind" : "Username", account.isList ? "M3U list" : account.username)
                    fact("Status", info?.status ?? "–")
                    fact("Expires", info.map { $0.expires?.formatted(date: .abbreviated, time: .omitted) ?? "No end date" } ?? "–")
                    fact("Streams at once", info?.maxConnections.map(String.init) ?? "–")
                }
                HStack(alignment: .top, spacing: 20) {
                    fact("Categories", size.map { $0.groups.formatted() } ?? "–")
                    fact("Channels", size.map { $0.channels.formatted() } ?? "–")
                    // Keeps the two under the first columns of the row above.
                    ForEach(0..<2, id: \.self) { _ in Color.clear.frame(maxWidth: .infinity, maxHeight: 1) }
                }
            }
            .padding(.vertical, 14)
        }
        .buttonStyle(RowStyle(selected: true))
        .focused($here)
        .task(id: model.lineup) { size = await model.size(of: account) }
        .task(id: sought) {
            guard first, sought == "Remove this playlist" else { return }
            // Once the list is on screen.
            try? await Task.sleep(for: .milliseconds(150))
            if !Task.isCancelled { here = true }
        }
    }

    private func fact(_ name: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(name).font(.system(size: 20, weight: .medium)).opacity(0.6)
            Text(value).font(.system(size: 26, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Where a playlist gets its name, which shows in place of its address.
private struct PlaylistName: View {
    let account: Account
    @Environment(AppModel.self) private var model
    @State private var typed = ""

    var body: some View {
        TextField("Name this playlist", text: $typed)
            .autocorrectionDisabled()
            .fieldBase("Name this playlist", typed)
            .onSubmit { model.rename(account, to: typed) }
            .onAppear { typed = model.preferences.playlistNames[Playlist.mark(account)] ?? "" }
    }
}

/// One line under the list, about the row with the highlight.
private struct HelpText: View {
    let help: HelpLine

    var body: some View {
        Text(help.text)
            .font(.system(size: 25, weight: .medium))
            .foregroundStyle(.white.opacity(0.72))
            .lineLimit(2)
            .frame(maxWidth: .infinity, minHeight: 100, maxHeight: 100, alignment: .leading)
            .overlay(alignment: .top) { Rectangle().fill(Theme.hairline).frame(height: 1) }
            .padding(.bottom, 22)
            .animation(.easeOut(duration: 0.15), value: help.text)
    }
}

/// What a row in Settings can be set to.
struct Asking {
    struct Choice {
        let name: String
        var note: String?
        let on: Bool
        let take: () -> Void
    }
    let title: String
    let choices: [Choice]
}

/// The choices of one row, over the page. A click takes one and closes them.
private struct ChoiceCard: View {
    let asking: Asking
    let close: () -> Void
    @FocusState private var focus: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(asking.title).font(.system(size: 34, weight: .bold)).lineLimit(2).padding(.horizontal, 34).padding(.top, 6)
            ScrollView(showsIndicators: false) {
                VStack(spacing: 10) {
                    ForEach(asking.choices.indices, id: \.self) { i in
                        let one = asking.choices[i]
                        PanelRow(title: one.name, note: one.note, icon: one.on ? "checkmark" : nil) { one.take(); close() }
                            .focused($focus, equals: i)
                    }
                }
                .padding(.horizontal, 26)
                .padding(.vertical, 12)
            }
            .scrollBounceBehavior(.basedOnSize)
            .fixedSize(horizontal: false, vertical: asking.choices.count < 9)
        }
        .padding(.vertical, 28)
        .frame(width: 680)
        .frame(height: asking.choices.count < 9 ? nil : 900)
        .solidPanel(radius: 48)
        .tiledRows()
        .focusSection()
        .shadow(color: .black.opacity(0.6), radius: 60, y: 30)
        .padding(.trailing, 70)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
        .ignoresSafeArea()
        .task {
            let wanted = asking.choices.firstIndex { $0.on } ?? 0
            for (i, wait) in [60, 200, 300, 300].enumerated() {
                try? await Task.sleep(for: .milliseconds(wait))
                guard !Task.isCancelled, i == 0 || focus == nil else { return }
                focus = wanted
            }
        }
    }
}
