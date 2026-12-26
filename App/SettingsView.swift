import SwiftUI

/// Settings as a screen of its own: a large mark on the left, and short lists of what can be changed on the right.
struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.menuOpen) private var menuOpen
    @State private var section = Demo.showsAbout ? Section.about : nil
    @State private var removing = false
    @State private var link = ""
    @FocusState private var focus: Section?

    enum Section: String, Hashable {
        case playback, scores, guide
        case order, groups, titles, movies, series
        case home, playlist, about

        var name: String {
            switch self {
            case .playback: return "Playback"
            case .scores: return "Live Scores"
            case .guide: return "TV Guide"
            case .order: return "Order of the Groups"
            case .groups: return "Groups and Channels"
            case .titles: return "Movies and Series"
            case .movies: return "Movie Categories"
            case .series: return "Series Categories"
            case .home: return "Apple TV Home Screen"
            case .playlist: return "Playlist"
            case .about: return "About"
            }
        }

        var icon: String {
            switch self {
            case .playback: return "play.fill"
            case .scores: return "trophy.fill"
            case .guide: return "tv"
            case .order: return "arrow.up.arrow.down"
            case .groups: return "eye"
            case .titles, .movies, .series: return "film"
            case .home: return "square.grid.2x2.fill"
            case .playlist: return "list.bullet"
            case .about: return "info"
            }
        }

        /// Where Back leads.
        var parent: Section? { self == .movies || self == .series ? .titles : nil }
    }

    var body: some View {
        ZStack {
            Theme.canvas.ignoresSafeArea()
            HStack(spacing: 0) {
                emblem
                    .frame(maxWidth: .infinity)
                    .opacity(menuOpen ? 0 : 1)
                list
                    .environment(\.rowRadius, 42)
                    .frame(width: 900)
                    .padding(.trailing, 70)
            }
            .padding(.leading, Theme.railInset)
            .ignoresSafeArea()
        }
        .animation(.easeInOut(duration: 0.25), value: section)
        .animation(Theme.spring, value: menuOpen)
        .onExitCommand(perform: section == nil ? nil : back)
        .onAppear { link = model.preferences.extraGuide }
        .onDisappear(perform: apply)
        .alert("Remove this playlist?", isPresented: $removing) {
            Button("Remove", role: .destructive) { model.removePlaylist() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Its login, favorites and resume points are removed from this Apple TV.")
        }
    }

    private func open(_ next: Section) { section = next }

    private func back() {
        let from = section
        section = section?.parent
        apply()
        Task {
            await Task.yield()
            focus = from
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
            } else {
                ZStack {
                    LinearGradient(colors: [Color(white: 0.34), Color(white: 0.17)], startPoint: .topLeading, endPoint: .bottomTrailing)
                    if let section {
                        Image(systemName: section.icon).font(.system(size: 150, weight: .semibold))
                    } else {
                        Image("Mark").resizable().aspectRatio(contentMode: .fit).padding(44)
                    }
                }
                .frame(width: 440, height: 440)
                .clipShape(RoundedRectangle(cornerRadius: 104, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 104, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 2))
            }
            Text(section == .about ? "Kaden Ward" : section?.name ?? "Thor")
                .font(.system(size: 42, weight: .bold))
                .multilineTextAlignment(.center)
                .lineLimit(2)
            if section == .about {
                Text("Made Thor, for live TV and sports on Apple TV").font(.system(size: 26)).foregroundStyle(Theme.secondary)
            }
        }
        .id(section)
        .transition(.opacity)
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
                    case .scores: scores
                    case .guide: guide
                    case .titles: titles
                    case .home: home
                    case .playlist: playlist
                    case .about: about
                    default: top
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

    @ViewBuilder private var top: some View {
        PanelHeading(text: "Watching")
        link(.playback)
        link(.scores)
        link(.guide)
        PanelHeading(text: "Channels")
        link(.order)
        link(.groups)
        link(.titles)
        PanelHeading(text: "People")
        PanelRow(title: "Profiles and Phone Setup", icon: "iphone") { model.settingUp = true }
        link(.home)
        PanelHeading(text: "Thor")
        link(.playlist)
        Button { open(.about) } label: {
            HStack(spacing: 20) {
                Text("About").font(.system(size: 28, weight: .semibold))
                Spacer()
                MakerFace(size: 46)
                Image(systemName: "chevron.right").font(.system(size: 28))
            }
        }
        .buttonStyle(RowStyle(selected: true))
        .focused($focus, equals: .about)
    }

    @ViewBuilder private var playback: some View {
        let preferences = model.preferences
        PanelRow(title: "Preferred language", note: "Sound and subtitles, when a stream has several", value: preferences.player.language.name) {
            model.setPlayer { $0.language = $0.language.next }
        }
        PanelHeading(text: "Buffer")
        ForEach(Buffer.allCases, id: \.self) { choice in
            PanelRow(title: choice.name, note: choice.note, icon: radio(choice == preferences.buffer)) { model.setPreferences { $0.buffer = choice } }
        }
        PanelHeading(text: "Live stream format")
        ForEach(StreamFormat.allCases, id: \.self) { choice in
            PanelRow(title: choice.name, icon: radio(choice == preferences.format)) { model.setPreferences { $0.format = choice } }
        }
    }

    @ViewBuilder private var scores: some View {
        PanelHeading(text: "Show over the picture")
        ForEach(ScoresBar.allCases, id: \.self) { choice in
            PanelRow(title: choice.title, icon: radio(choice == model.preferences.scores)) { model.setPreferences { $0.scores = choice } }
        }
    }

    @ViewBuilder private var guide: some View {
        let shift = model.preferences.guideShift
        PanelHeading(text: "Picture in the guide")
        toggle("Show the highlighted channel", \.preview)
        if model.preferences.preview { toggle("Play its sound", \.previewSound) }
        PanelHeading(text: "Guide data")
        PanelRow(title: "Refresh now", note: model.guideStatus, icon: "arrow.clockwise") { Task { await model.loadGuide(force: true) } }
        HStack(spacing: 10) {
            PanelRow(title: "Earlier", icon: "minus") { model.setPreferences { $0.guideShift = max(-12, $0.guideShift - 1) } }
            Text(shift == 0 ? "On time" : String(format: "%+d h", shift)).font(.system(size: 26, weight: .semibold)).frame(width: 150)
            PanelRow(title: "Later", icon: "plus") { model.setPreferences { $0.guideShift = min(12, $0.guideShift + 1) } }
        }
        TextField("Extra guide link (XMLTV), optional", text: $link)
            .keyboardType(.URL)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .fieldBase()
            .onSubmit {
                model.setPreferences { $0.extraGuide = link.trimmingCharacters(in: .whitespaces) }
                Task { await model.loadGuide(force: true) }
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
    }

    @ViewBuilder private var home: some View {
        toggle("Channels and games above your apps", note: "Shown while Thor is highlighted in the top row", \.homeRow)
        if model.preferences.homeRow {
            let seen = HomeRowStore.lastReport()
            PanelHeading(text: "How it's going")
            PanelRow(title: "Ready to show", note: model.homeRowWay == "" ? "This certificate lets Thor share nothing with the home screen" : model.homeRowWay.map { "Shared by \($0)" } ?? "Being prepared",
                     value: "\(model.homeRowCount)") {}
            PanelRow(title: "Last asked for", note: seen.map { "The home screen \($0.text)" } ?? "The home screen hasn't started Thor's extension yet",
                     value: seen.map { $0.at.formatted(date: .omitted, time: .shortened) } ?? "Never") {}
            Text("Move Thor to the top row of the home screen, highlight it and wait a few seconds. If it stays \"Never\", the signing certificate doesn't let the extension run.")
                .font(.system(size: 22)).foregroundStyle(Theme.faint).padding(.horizontal, 34).padding(.top, 10)
        }
    }

    @ViewBuilder private var playlist: some View {
        VStack(spacing: 14) {
            line("Provider", model.account?.name ?? "–")
            line("Username", model.account?.username ?? "–")
            line("Status", model.info?.status ?? "–")
            line("Expires", model.info?.expires.map { $0.formatted(date: .long, time: .omitted) } ?? "No end date")
            line("Streams at once", model.info?.maxConnections.map(String.init) ?? "–")
        }
        .padding(30)
        PanelRow(title: "Reload channels and titles", icon: "arrow.clockwise") { model.clearCaches() }
        PanelRow(title: "Add another playlist", icon: "plus") { model.addingPlaylist = true }
        PanelRow(title: "Remove this playlist", icon: "trash") { removing = true }
    }

    @ViewBuilder private var about: some View {
        PanelHeading(text: "Thor")
        PanelRow(title: "Version", value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "–") {}
        PanelRow(title: "Built by", value: "Kaden Ward") {}
        PanelRow(title: "Playback", note: "© VideoLAN, LGPL 2.1", value: "VLCKit") {}
        PanelRow(title: "Scores", value: "ESPN") {}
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
