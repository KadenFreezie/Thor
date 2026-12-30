import SwiftUI

// What the Apple TV's player, App/PlayerModel.swift, asks of the app. PhoneModel is its AppModel.

/// As in App/AppModel.swift.
struct PlayRequest: Identifiable {
    var id: Int { 0 }
    let token = UUID()
    let queue: [Playable]
    let index: Int
    var startAt: Int?
    var backups = false
    var multi = false
    var choosing = false
    var picked = false
}

enum Page { case live, sports }

/// The Apple TV's guide plays a small picture, which recordings make way for. The phone has none.
struct NoPreview {
    var entry: Playable? { nil }
    func end() {}
    func play(_ channel: Playable, app: PhoneModel) {}
}

extension PhoneModel {
    var playing: PlayRequest? {
        if let multi { return PlayRequest(queue: [multi.item], index: 0, multi: true) }
        return watching.map { request($0) }
    }

    func request(_ watching: PhoneWatching) -> PlayRequest {
        let list = watching.list.contains { $0.id == watching.item.id } ? watching.list : [watching.item]
        return PlayRequest(queue: list, index: list.firstIndex { $0.id == watching.item.id } ?? 0,
                           startAt: watching.fromStart ? nil : resumeSeconds(watching.item), picked: watching.picked)
    }

    var jellyfin: JellyfinLogin? { jelly.login }

    /// As on the Apple TV (App/JellyfinApp.swift): a server made of catalogs has many sources to pick from.
    func asksSource(_ item: Playable) -> Bool {
        item.remote != nil && jelly.login?.catalogs == true && preferences.pickSource && !(preferences.previousSource && jelly.remembers(item))
    }

    func chooseSource(_ item: Playable, in list: [Playable] = []) {
        watching = PhoneWatching(item: item, list: list, choosing: true)
    }
    var page: Page { .sports }
    var leavesToGuide: Bool { false }
    var dozing: Bool { false }
    func doze() {}
    func saw(_ item: Playable, lines: Int) {}
    func versions(of channel: Playable) -> [Playable] { [channel] }
    func extra(_ title: Title, _ detail: TitleDetail?) async -> TitleExtra? { nil }
    func watched(_ channel: Playable) { library.watched(channel: channel) }
    func unwatched(_ channel: Playable) { library.unwatched(channel: channel) }

    var preview: NoPreview? { nil }
    func streamLimit(_ item: Playable) -> Int? { info?.maxConnections }
    func play(_ queue: [Playable], at index: Int) { if queue.indices.contains(index) { play(queue[index], in: queue) } }

    /// Always as one long broadcast, which can simply be written down.
    func recordURL(_ channel: Playable) -> URL? {
        guard let url = provider.streamURL(channel, attempt: 0, format: .ts), !url.isPieces else { return nil }
        return url
    }

    func streamURL(_ item: Playable, attempt: Int, from: Int = 0) -> URL? {
        if item.isRecording { return recordings.file(for: item) }
        return item.remote == nil ? address(item, attempt: attempt, from: from) : nil
    }

    /// Watched to the end.
    func finish(_ item: Playable, next: Playable?) {
        if item.remote != nil { jelly.finish(item, next: next) } else { library.finish(item, next: next) }
    }
}

// What the Apple TV's lists, App/ListStore.swift, ask of the app.

enum Going: Equatable { case title(Title) }

/// Everything there is to watch, for finding what a list names.
@MainActor final class TitleStore {
    private(set) var titles: [Title] = []
    private(set) var anime: Set<String> = []
    private(set) var stamp = ""

    func load(_ model: PhoneModel) async {
        titles = model.titles(.movies) + model.titles(.series)
        stamp = "\(model.titleSource)|\(titles.count)"
    }
}

extension PhoneModel {
    var titleSource: String { jelly.login?.mark ?? account.id }
    var generation: Int { titlesReady ? 1 : 0 }
    var listRound: Int { 0 }
    func shows(_ kind: Playable.Kind) -> Bool { kind == .live || !profile.kids }
    var showsTitles: Bool { hasTitles }
    var titlesByGroup: Bool { jelly.login?.catalogs == true }
    func searchTitles(_ words: String) async -> [Title] { await search(words) }
}
