import SwiftUI

/// Tabs under the time bar of a movie or an episode. Down opens them, and they stand in place of the round buttons of live TV.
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
    }

    let player: PlayerModel
    /// Nil while closed, when only the names show.
    let tab: Tab?
    var focus: FocusState<PlayerTarget?>.Binding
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
        VStack(alignment: .leading, spacing: 22) {
            HStack(spacing: tab == nil ? 46 : 16) {
                ForEach(Self.tabs(player, app), id: \.self) { one in
                    if tab == nil {
                        Text(one.name).font(.system(size: 25, weight: .semibold)).foregroundStyle(Theme.faint)
                    } else {
                        Button {} label: { Text(one.name).frame(minWidth: 130) }
                            .buttonStyle(LinkStyle())
                            .background(Color.white.opacity(one == tab ? 0.18 : 0), in: Theme.link)
                            .focused(focus, equals: .tab(one))
                    }
                }
                Spacer(minLength: 0)
            }
            .focusSection()
            if let tab {
                content(tab)
                    .frame(height: 250, alignment: .top)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .focusSection()
            }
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

    private func pill(_ id: String, _ title: String, action: @escaping () -> Void) -> some View {
        Button(title, action: action).buttonStyle(PillStyle()).focused(focus, equals: .card(id))
    }

    private var info: some View {
        VStack(alignment: .leading, spacing: 24) {
            if let plot = player.about?.plot {
                Text(plot).font(.system(size: 25)).foregroundStyle(Theme.secondary).lineLimit(3).frame(maxWidth: 1100, alignment: .leading)
            }
            HStack(spacing: 16) {
                if player.item.kind != .episode {
                    let saved = app.isFavourite(player.item)
                    pill("favourite", saved ? "In your favorites" : "Add to favorites") { app.toggleFavourite(player.item) }
                }
                pill("speed", "Speed " + String(format: "%g×", Double(player.speed))) {
                    let all = PlayerModel.speeds
                    player.choose(speed: all[((all.firstIndex(of: player.speed) ?? 1) + 1) % all.count])
                }
                pill("sleep", "Sleep: \(player.sleep.name)") {
                    let all: [PlayerModel.Sleep] = [.off, .minutes(15), .minutes(30), .minutes(60), .minutes(90)]
                    player.setSleep(all[((all.firstIndex(of: player.sleep) ?? 0) + 1) % all.count], showEnds: nil)
                }
                pill("picture", "Picture") { panel(.picture) }
                pill("facts", "Stream info: \(player.showsFacts ? "On" : "Off")") { player.showsFacts.toggle() }
            }
        }
    }

    private var chapters: some View {
        let starts = player.chapters, length = player.duration
        let now = starts.lastIndex { $0 <= player.seconds } ?? 0
        return cards(starts.indices.map { i -> Card in
            let part = player.skippable(at: starts[i])
            let end = i + 1 < starts.count ? starts[i + 1] : length
            let long = end > starts[i] ? " · \(max(1, (end - starts[i]) / 60)) min" : ""
            return Card(id: "chapter\(i)", title: player.chapterName(i), note: Clock.text(starts[i]) + long + (part.map { " · \($0.rawValue), skippable" } ?? ""), on: i == now) {
                player.seek(starts[i] - player.seconds)
                close()
            }
        }, width: 320, from: "chapter\(now)")
    }

    private var episodes: some View {
        cards(player.queue.enumerated().map { i, episode in
            Card(id: "episode\(i)", title: episode.subtitle ?? episode.title, note: i == player.index ? "Playing" : "", art: episode.art, on: i == player.index) {
                close()
                player.switchTo(i)
            }
        }, width: 340, from: "episode\(player.index)")
    }

    private var sources: some View {
        let all = app.versions(of: player.item)
        var list = all.count > 1 ? all.enumerated().map { i, copy in
            Card(id: "source\(i)", title: copy.title, note: [Quality.of(copy.title), app.place(of: copy)].compactMap { $0 }.joined(separator: " · "), on: copy.id == player.item.id) {
                app.pick(copy, of: player.item)
                player.swap(to: copy)
            }
        } : []
        if player.item.remote != nil {
            list.append(Card(id: "choose", title: "Choose a source", note: player.sourceName ?? "", on: false) {
                app.chooseSource(player.queue, at: player.index, from: player.seconds)
                player.close()
            })
        }
        return cards(list, width: 360, from: nil)
    }

    private struct Card {
        let id: String
        let title: String
        let note: String
        var art: String?
        let on: Bool
        let pick: () -> Void
    }

    private func cards(_ list: [Card], width: CGFloat, from start: String?) -> some View {
        ScrollViewReader { scroll in
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 20) {
                    ForEach(list, id: \.id) { card in
                        Button(action: card.pick) {
                            VStack(alignment: .leading, spacing: 8) {
                                if let art = card.art {
                                    Art(url: art, maxPixel: 500) { Color.white.opacity(0.08) }
                                        .frame(width: width - 44, height: 130)
                                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                                }
                                HStack {
                                    Text(card.title).font(.system(size: 26, weight: .semibold)).lineLimit(card.art == nil ? 2 : 1)
                                    Spacer(minLength: 0)
                                    if card.on { Image(systemName: "checkmark") }
                                }
                                Text(card.note).font(.system(size: 21, weight: .medium)).opacity(0.65).lineLimit(1)
                            }
                            .frame(width: width - 44, alignment: .leading)
                        }
                        .buttonStyle(RowStyle(selected: card.on))
                        .focused(focus, equals: .card(card.id))
                        .id(card.id)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 14)
            }
            .onAppear { if let start { scroll.scrollTo(start, anchor: .center) } }
        }
    }

    private var tracks: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 60) {
                column("Audio", "audio", "No other audio in this stream", player.audioTracks, player.audioTrack) { player.choose(audio: $0) }
                column("Subtitles", "subtitle", player.onAether || player.range == nil ? "No subtitles in this stream" : "No subtitles while in \(player.range ?? "HDR")",
                       player.subtitleTracks, player.subtitleTrack) { player.choose(subtitle: $0) }
                VStack(alignment: .leading, spacing: 12) {
                    pill("sound", "Sound settings") { panel(.sound) }
                    pill("style", "Subtitle settings") { panel(.subtitles) }
                    if player.canFindText { pill("find", "Search online") { panel(.find) } }
                }
            }
        }
    }

    private func column(_ title: String, _ id: String, _ empty: String, _ list: [Track], _ on: Int32, pick: @escaping (Track) -> Void) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.system(size: 22, weight: .heavy)).foregroundStyle(Theme.faint)
            if list.isEmpty {
                Text(empty).font(.system(size: 25)).foregroundStyle(Theme.secondary)
            }
            ScrollView(showsIndicators: false) {
                VStack(spacing: 4) {
                    ForEach(list) { track in
                        Button { pick(track) } label: {
                            HStack {
                                Text(track.name).lineLimit(1)
                                Spacer()
                                if track.id == on { Image(systemName: "checkmark") }
                            }
                            .font(.system(size: 26, weight: .medium))
                        }
                        .buttonStyle(RowStyle())
                        .focused(focus, equals: .card("\(id)\(track.id)"))
                    }
                }
                .padding(10)
            }
        }
        .frame(width: 460, alignment: .leading)
        .focusSection()
    }
}
