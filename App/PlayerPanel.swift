import SwiftUI

/// More, on live TV: one short list, with picture, sound and subtitles a step further in. A movie opens one of those pages from its tabs.
struct PlayerPanel: View {
    let player: PlayerModel
    /// When the programme on now ends, for the sleep timer.
    /// What is on right now.
    let show: Programme?
    let close: () -> Void
    /// Called on every move, so the panel stays while it is in use.
    let touch: () -> Void
    @Environment(AppModel.self) private var app
    /// The page it opens at. Back from there closes it.
    var start = Page.top
    @State private var page = Page.top
    @FocusState private var focus: String?
    /// The search for subtitles: nil while it looks.
    @State private var language = ""
    @State private var results: [SubtitleSearch.Found]?
    @State private var trouble: String?

    enum Page: String { case top, versions, picture, sound, subtitles, find }

    private var settings: PlayerSettings { app.preferences.player }

    var body: some View {
        HStack {
            Spacer()
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 10) {
                    switch page {
                    case .top: top
                    case .versions: versions
                    case .picture: picture
                    case .sound: sound
                    case .subtitles: subtitles
                    case .find: find
                    }
                }
                .padding(30)
            }
            .frame(width: 640)
            .clipShape(RoundedRectangle(cornerRadius: 44, style: .continuous))
            .glassPanel(radius: 44)
            .padding(24)
            .focusSection()
        }
        .ignoresSafeArea()
        .animation(Theme.spring, value: page)
        .onExitCommand { if page == start { close() } else { show(page == .find ? .subtitles : .top, from: page.rawValue) } }
        .task(id: page == .find ? language : nil) { await search() }
        .onAppear { page = start; focus = start == .top ? "favourite" : "first" }
        .onChange(of: focus) { _, _ in touch() }
        .onChange(of: settings) { _, _ in player.dress(); touch() }
    }

    private func show(_ next: Page, from row: String) {
        page = next
        Task {
            await Task.yield()
            focus = next == .top ? row : "first"
        }
    }

    private func row(_ id: String, _ title: String, note: String? = nil, value: String? = nil, icon: String? = nil,
                     action: @escaping () -> Void) -> some View {
        PanelRow(title: title, note: note, value: value, icon: icon) { action(); touch() }.focused($focus, equals: id)
    }

    @ViewBuilder private var top: some View {
        let item = player.item
        PanelHeading(text: "More")
        if item.kind != .episode {
            let saved = app.isFavourite(item)
            row("favourite", saved ? "In your favorites" : "Add to favorites", icon: saved ? "heart.fill" : "heart") { app.toggleFavourite(item) }
        }
        // Read here, so that the row is drawn again once it is pressed.
        if app.sharpMarks >= 0, Sharpness.canMark(item) {
            row("stretched", "Not real 4K", note: "For a channel that only stretches HD. Sports stops picking it first.",
                value: Sharpness.stretched.contains(item.id) ? "Marked" : nil, icon: "4k.tv") { app.toggleStretched(item) }
        }
        let copies = app.versions(of: item).count
        if copies > 1 {
            row("versions", "Version", value: Sharpness.label(item) ?? "1 of \(copies)", icon: "chevron.right") { show(.versions, from: "versions") }
        }
        if item.remote != nil {
            row("source", "Source", note: player.sourceName, icon: "chevron.right") {
                app.chooseSource(player.queue, at: player.index, from: player.seconds)
                player.close()
            }
        }
        row("picture", "Picture", icon: "chevron.right") { show(.picture, from: "picture") }
        row("sound", "Sound", icon: "chevron.right") { show(.sound, from: "sound") }
        row("subtitles", "Subtitles", icon: "chevron.right") { show(.subtitles, from: "subtitles") }
        row("sleep", "Sleep timer", value: player.sleep.name) {
            var all: [PlayerModel.Sleep] = [.off, .minutes(15), .minutes(30), .minutes(60), .minutes(90)]
            if show != nil { all.append(.end) }
            player.setSleep(all[((all.firstIndex(of: player.sleep) ?? 0) + 1) % all.count], showEnds: show?.end)
        }
        if player.canSwitchEngine {
            row("player", "Player", note: "Switch for this one only", value: player.onAether ? "AetherEngine" : "VLC") {
                player.switchEngine()
                close()
            }
        }
        row("facts", "Stream info", value: player.showsFacts ? "On" : "Off") { player.showsFacts.toggle() }
    }

    @ViewBuilder private var versions: some View {
        PanelHeading(text: "Version")
        let all = app.versions(of: player.item)
        ForEach(all.indices, id: \.self) { i in
            row(i == 0 ? "first" : all[i].id, all[i].title, note: app.place(of: all[i]), value: Sharpness.label(all[i]), icon: radio(all[i].id == player.item.id)) {
                app.pick(all[i], of: player.item)
                player.swap(to: all[i])
            }
        }
    }

    @ViewBuilder private var picture: some View {
        PanelHeading(text: "Picture")
        row("first", "Shape", value: settings.shape.name) { app.setPlayer { $0.shape = $0.shape.next } }
        // AetherEngine leaves the colors alone: picking a look moves to VLC. Not from HDR, which is worth more.
        if player.onAether, player.range == nil, player.canSwitchEngine {
            row("look", "Look", note: "Plays on VLC", value: settings.look.name) {
                app.setPlayer { $0.look = $0.look.next }
                if app.preferences.player.wantsVLC { player.switchEngine() }
            }
        }
        // It smooths 1080i by itself.
        if !player.onAether {
            row("look", "Look", value: settings.look.name) { app.setPlayer { $0.look = $0.look.next } }
            row("smoothing", "Smooth motion", note: "For channels sent in 1080i", value: settings.smoothing.name) { app.setPlayer { $0.smoothing = $0.smoothing.next } }
        }
    }

    @ViewBuilder private var sound: some View {
        PanelHeading(text: "Sound")
        row("first", "Clearer voices", value: settings.voices.name) { app.setPlayer { $0.voices = $0.voices.next } }
        if player.onAether { row("leveling", "Volume leveling", value: settings.leveling.name) { app.setPlayer { $0.leveling = $0.leveling.next } } }
        row("tone", "Tone", value: settings.tone.name) { app.setPlayer { $0.tone = $0.tone.next } }
        row("loudness", "Volume boost", value: settings.loudness.name) { app.setPlayer { $0.loudness = $0.loudness.next } }
        if player.soundDelay != 0 { delay(player.soundDelay) }
        row("later", "Play sound later", icon: "plus") { player.shiftSound(50) }
        row("earlier", "Play sound earlier", icon: "minus") { player.shiftSound(-50) }
    }

    @ViewBuilder private var subtitles: some View {
        PanelHeading(text: "Subtitles")
        row("first", "Size", value: settings.textSize.name) { app.setPlayer { $0.textSize = $0.textSize.next } }
        row("style", "Style", value: settings.textStyle.name) { app.setPlayer { $0.textStyle = $0.textStyle.next } }
        if player.textDelay != 0 { delay(player.textDelay) }
        row("later", "Show later", icon: "plus") { player.shiftText(250) }
        row("earlier", "Show earlier", icon: "minus") { player.shiftText(-250) }
        if player.onAether { row("soft", "Softer in HDR", value: settings.softText ? "On" : "Off") { app.setPlayer { $0.softText.toggle() } } }
        if player.onAether, !player.item.isLive { row("aloud", "Read aloud", value: settings.readAloud ? "On" : "Off") { app.setPlayer { $0.readAloud.toggle() } } }
        if player.canSync { row("sync", "Line up with the speech", note: player.syncNote.isEmpty ? "For subtitles that run early or late" : player.syncNote) { player.lineUp() } }
        if player.canFindText { row("find", "Search online", icon: "chevron.right") { show(.find, from: "find") } }
    }

    // MARK: OpenSubtitles

    private var wanted: String { language.isEmpty ? player.subtitleLanguage : language }

    @ViewBuilder private var find: some View {
        PanelHeading(text: "Find subtitles")
        // A Jellyfin server may search by itself, with no key here.
        if OnlineSubtitles.key.isEmpty, player.item.remote == nil {
            row("first", "Add your OpenSubtitles key", note: "Settings > Picture and Sound") { close() }
        } else {
            row("first", "Language", value: Locale(identifier: "en_US").localizedString(forIdentifier: wanted) ?? wanted) {
                let all = SubtitleSearch.languages
                language = all[((all.firstIndex(of: wanted) ?? 0) + 1) % all.count]
            }
            if let trouble { words(trouble) } else if results == nil { words("Looking…") } else if results?.isEmpty == true { words("None found in this language.") }
            ForEach(results ?? []) { one in
                row("found\(one.id)", one.name, note: (one.forDeaf ? "For the hard of hearing · " : "") + "\(one.downloads) downloads") { fetch(one) }
            }
        }
    }

    private func words(_ text: String) -> some View {
        Text(text).font(.system(size: 24, weight: .medium)).foregroundStyle(Theme.secondary).padding(22)
    }

    private func search() async {
        guard page == .find else { return }
        results = nil
        trouble = nil
        let item = player.item, language = wanted
        if item.remote != nil {
            let found = await app.jelly.subtitles(item, language: language)
            if Task.isCancelled { return }
            if !found.isEmpty { results = found; return }
        }
        guard !OnlineSubtitles.key.isEmpty, let url = player.subtitleSearch(language: language) else {
            trouble = "Your server found none. With your own OpenSubtitles key, in Settings > Picture and Sound, Thor can also look itself."
            return
        }
        do {
            let found = try await OnlineSubtitles.search(url)
            if !Task.isCancelled { results = found }
        } catch { if !Task.isCancelled { trouble = error.localizedDescription } }
    }

    private func fetch(_ one: SubtitleSearch.Found) {
        let item = player.item.id
        trouble = nil
        Task {
            do {
                let file = one.server == nil ? try await OnlineSubtitles.fetch(one.id) : try await app.jelly.subtitleFile(one)
                guard player.item.id == item else { return }
                player.show(found: one, at: file, language: wanted)
                close()
            } catch { trouble = error.localizedDescription }
        }
    }

    private func delay(_ milliseconds: Int) -> some View {
        Text(String(format: "%.2f s %@", Double(abs(milliseconds)) / 1000, milliseconds > 0 ? "later" : "earlier"))
            .font(.system(size: 24, weight: .medium))
            .monospacedDigit()
            .foregroundStyle(Theme.secondary)
            .padding(.leading, 22)
    }
}
