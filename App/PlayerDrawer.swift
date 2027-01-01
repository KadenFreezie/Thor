import SwiftUI

/// The menu of a movie or an episode. Down brings it up: square buttons over the time bar that each open a small card,
/// or a panel on the right with the same buttons across its top. Settings > Appearance > Player menu.
struct PlayerDrawer: View {
    enum Tab: String, CaseIterable {
        case info, chapters, episodes, sources, tracks
        var name: String {
            switch self {
            case .info: return "Info"
            case .chapters: return "Chapters"
            case .episodes: return "Episodes"
            case .sources: return "Sources"
            case .tracks: return "Audio & Subtitles"
            }
        }
        var icon: String {
            switch self {
            case .info: return "info"
            case .chapters: return "list.bullet"
            case .episodes: return "rectangle.stack.fill"
            case .sources: return "arrow.left.arrow.right"
            case .tracks: return "captions.bubble.fill"
            }
        }
    }

    let player: PlayerModel
    /// The button the highlight is on, or was last. Nil while closed, when the buttons only show faintly.
    let tab: Tab?
    /// The card of that button is open.
    var popped = false
    /// The panel on the right, which always shows its list.
    var side = false
    var focus: FocusState<PlayerTarget?>.Binding
    /// Opens the card.
    var pop: () -> Void = {}
    /// Opens the options panel at one of its pages.
    let panel: (PlayerPanel.Page) -> Void
    let close: () -> Void
    @Environment(AppModel.self) private var app

    /// A tab with nothing in it doesn't show.
    static func tabs(_ player: PlayerModel, _ app: AppModel) -> [Tab] {
        Tab.allCases.filter {
            switch $0 {
            case .info: return true
            case .chapters: return player.chapters.count > 1
            case .episodes: return player.item.kind == .episode && player.queue.count > 1
            case .sources: return player.item.remote != nil || app.versions(of: player.item).count > 1
            case .tracks: return true
            }
        }
    }

    var body: some View {
        if side { sidePanel } else { row }
    }

    private var buttons: some View {
        HStack(spacing: 16) {
            ForEach(Self.tabs(player, app), id: \.self) { one in
                if tab == nil {
                    Image(systemName: one.icon)
                        .font(.system(size: 30, weight: .bold))
                        .foregroundStyle(Theme.faint)
                        .frame(width: 84, height: 84)
                        .background(Color.white.opacity(0.08), in: Theme.button)
                } else {
                    Button(action: pop) { Image(systemName: one.icon) }
                        .buttonStyle(SquareStyle(on: one == tab, wide: side))
                        .focused(focus, equals: .tab(one))
                        .accessibilityLabel(one.name)
                }
            }
        }
        .focusSection()
    }

    /// The buttons over the time bar, with the open card above them.
    private var row: some View {
        HStack(spacing: 24) {
            if let tab, !popped {
                Text(tab.name).font(.system(size: 26, weight: .semibold)).foregroundStyle(Theme.secondary)
            }
            buttons
        }
        .overlay(alignment: .bottomTrailing) {
            if let tab, popped {
                list(tab)
                    .frame(width: 600)
                    .frame(maxHeight: 560)
                    .fixedSize(horizontal: false, vertical: true)
                    .clipShape(RoundedRectangle(cornerRadius: 34, style: .continuous))
                    .glassPanel(radius: 34)
                    .offset(y: -104)
                    .transition(.opacity)
                    .task { await enter(tab) }
            }
        }
    }

    private var sidePanel: some View {
        VStack(alignment: .leading, spacing: 18) {
            buttons.padding(.horizontal, 24)
            if let tab {
                list(tab).frame(maxHeight: .infinity, alignment: .top)
            }
        }
        .padding(.vertical, 26)
        .frame(width: 640)
        .clipShape(RoundedRectangle(cornerRadius: 44, style: .continuous))
        .glassPanel(radius: 44)
        .focusSection()
    }

    private func list(_ tab: Tab) -> some View {
        ScrollViewReader { scroll in
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 6) {
                    PanelHeading(text: tab.name)
                    content(tab)
                }
                .padding(24)
            }
            .focusSection()
            .id(tab)
            .onAppear { scroll.scrollTo(first(tab), anchor: .center) }
        }
    }

    /// The row the highlight goes to as a card opens: what is playing now, where the list has such a thing.
    private func first(_ tab: Tab) -> String {
        switch tab {
        case .info: return player.item.kind == .episode ? "speed" : "favourite"
        case .chapters: return "chapter\(player.chapters.lastIndex { $0 <= player.seconds } ?? 0)"
        case .episodes: return "episode\(player.index)"
        case .sources:
            let all = app.versions(of: player.item)
            return all.count > 1 ? "source\(all.firstIndex { $0.id == player.item.id } ?? 0)" : "choose"
        case .tracks:
            if player.audioTracks.contains(where: { $0.id == player.audioTrack }) { return "audio\(player.audioTrack)" }
            return "sound"
        }
    }

    /// The card has to be on screen before a row can take the highlight.
    private func enter(_ tab: Tab) async {
        for wait in [60, 200, 300] {
            try? await Task.sleep(for: .milliseconds(wait))
            guard !Task.isCancelled, case .tab? = focus.wrappedValue else { return }
            focus.wrappedValue = .card(first(tab))
        }
    }

    @ViewBuilder private func content(_ tab: Tab) -> some View {
        switch tab {
        case .info: info
        case .chapters: chapters
        case .episodes: episodes
        case .sources: sources
        case .tracks: tracks
        }
    }

    private func line(_ id: String, _ title: String, note: String? = nil, value: String? = nil, art: String? = nil,
                      on: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 18) {
                if let art {
                    Art(url: art, maxPixel: 300) { Color.white.opacity(0.08) }
                        .frame(width: 130, height: 74)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.system(size: 27, weight: .semibold)).lineLimit(2)
                    if let note, !note.isEmpty { Text(note).font(.system(size: 20, weight: .medium)).opacity(0.65).lineLimit(1) }
                }
                Spacer(minLength: 0)
                if let value { Text(value).font(.system(size: 24, weight: .medium)).opacity(0.65) }
                if on { Image(systemName: "checkmark") }
            }
        }
        .buttonStyle(RowStyle())
        .focused(focus, equals: .card(id))
        .id(id)
    }

    @ViewBuilder private var info: some View {
        if let plot = player.about?.plot {
            Text(plot).font(.system(size: 23)).foregroundStyle(Theme.secondary).lineLimit(5).padding(.horizontal, 22).padding(.bottom, 8)
        }
        if player.item.kind != .episode {
            let saved = app.isFavourite(player.item)
            line("favourite", saved ? "In your favorites" : "Add to favorites") { app.toggleFavourite(player.item) }
        }
        line("speed", "Speed", value: String(format: "%g×", Double(player.speed))) {
            let all = PlayerModel.speeds
            player.choose(speed: all[((all.firstIndex(of: player.speed) ?? 1) + 1) % all.count])
        }
        line("sleep", "Sleep timer", value: player.sleep.name) {
            let all: [PlayerModel.Sleep] = [.off, .minutes(15), .minutes(30), .minutes(60), .minutes(90)]
            player.setSleep(all[((all.firstIndex(of: player.sleep) ?? 0) + 1) % all.count], showEnds: nil)
        }
        line("picture", "Picture") { panel(.picture) }
        line("facts", "Stream info", value: player.showsFacts ? "On" : "Off") { player.showsFacts.toggle() }
        // Dolby Vision can't be looked into, and VLC hands over no picture.
        if player.item.isLive, player.item.past == nil, player.onAether, player.range != "Dolby Vision" {
            let asked = player.checked.flatMap { $0.id == player.item.id ? $0 : nil }
            line("resolution", "Check resolution", value: asked.map { $0.words ?? "Looking…" } ?? Sharpness.label(player.item)) { player.checkPicture() }
        }
    }

    private var chapters: some View {
        let starts = player.chapters, length = player.duration
        let now = starts.lastIndex { $0 <= player.seconds } ?? 0
        return ForEach(starts.indices, id: \.self) { i in
            let part = player.skippable(at: starts[i])
            let end = i + 1 < starts.count ? starts[i + 1] : length
            let long = end > starts[i] ? " · \(max(1, (end - starts[i]) / 60)) min" : ""
            line("chapter\(i)", player.chapterName(i), note: Clock.text(starts[i]) + long + (part.map { " · \($0.rawValue), skippable" } ?? ""), on: i == now) {
                player.seek(starts[i] - player.seconds)
                close()
            }
        }
    }

    private var episodes: some View {
        ForEach(Array(player.queue.enumerated()), id: \.offset) { i, episode in
            line("episode\(i)", episode.subtitle ?? episode.title, art: episode.art, on: i == player.index) {
                close()
                player.switchTo(i)
            }
        }
    }

    @ViewBuilder private var sources: some View {
        let all = app.versions(of: player.item)
        if all.count > 1 {
            ForEach(Array(all.enumerated()), id: \.offset) { i, copy in
                line("source\(i)", Sharpness.title(copy), note: [Sharpness.label(copy), app.place(of: copy)].compactMap { $0 }.joined(separator: " · "), on: copy.id == player.item.id) {
                    app.pick(copy, of: player.item)
                    player.swap(to: copy)
                }
            }
        }
        if player.item.remote != nil {
            line("choose", "Choose a source", note: player.sourceName) {
                app.chooseSource(player.queue, at: player.index, from: player.seconds)
                player.close()
            }
        }
    }

    @ViewBuilder private var tracks: some View {
        trackList("Audio", "audio", "No other audio in this stream", player.audioTracks, player.audioTrack) { player.choose(audio: $0) }
        trackList("Subtitles", "subtitle", player.onAether || player.range == nil ? "No subtitles in this stream" : "No subtitles while in \(player.range ?? "HDR")",
                  player.subtitleTracks, player.subtitleTrack) { player.choose(subtitle: $0) }
        Divider().padding(.vertical, 8)
        if player.canKeepTracks { line("keep", player.item.kind == .movie ? "Remember for this movie" : "Remember for this show",
                                            note: player.item.kind == .movie ? "It starts with this sound and these subtitles" : "Every episode starts with this sound and these subtitles", on: player.keepsTracks) { player.toggleKeepTracks() } }
        line("style", "Subtitle settings") { panel(.subtitles) }
        line("sound", "Sound settings") { panel(.sound) }
        if player.canSwitchEngine {
            line("player", "Player", note: "Switch for this one only", value: player.onAether ? "AetherEngine" : "VLC") {
                close()
                player.switchEngine()
            }
        }
    }

    @ViewBuilder private func trackList(_ title: String, _ id: String, _ empty: String, _ list: [Track], _ on: Int32, pick: @escaping (Track) -> Void) -> some View {
        Text(title).font(.system(size: 22, weight: .heavy)).foregroundStyle(Theme.faint).padding(.horizontal, 22).padding(.top, 8)
        if list.isEmpty {
            Text(empty).font(.system(size: 25)).foregroundStyle(Theme.secondary).padding(22)
        }
        ForEach(list) { track in
            line("\(id)\(track.id)", track.name, on: track.id == on) { pick(track) }
        }
    }
}

/// A button with an icon: square over the time bar, a rectangle across the side panel. The one whose list shows stays lit a little.
private struct SquareStyle: ButtonStyle {
    let on: Bool
    var wide = false

    func makeBody(configuration: Configuration) -> some View { Square(configuration: configuration, on: on, wide: wide) }

    private struct Square: View {
        let configuration: Configuration
        let on: Bool
        let wide: Bool
        @Environment(\.isFocused) private var focused

        var body: some View {
            configuration.label
                .font(.system(size: 30, weight: .bold))
                .foregroundStyle(Theme.filled(focused) ? Theme.onAccent : Color.white)
                .frame(minWidth: wide ? 0 : 84, maxWidth: wide ? .infinity : 84)
                .frame(height: wide ? 66 : 84)
                .background(Theme.filled(focused) ? Theme.accent : Color.white.opacity(on ? 0.26 : 0.12), in: Theme.button)
                .rainbow(focused, Theme.button)
                .scaleEffect(configuration.isPressed ? 0.97 : focused ? 1.06 : 1)
                .animation(Theme.spring, value: focused)
        }
    }
}
