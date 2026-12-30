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
    var playing: PlayRequest? { watching.map { request($0) } }

    func request(_ watching: PhoneWatching) -> PlayRequest {
        let list = watching.list.contains { $0.id == watching.item.id } ? watching.list : [watching.item]
        return PlayRequest(queue: list, index: list.firstIndex { $0.id == watching.item.id } ?? 0,
                           startAt: watching.fromStart ? nil : resumeSeconds(watching.item))
    }

    var jellyfin: JellyfinLogin? { jelly.login }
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
