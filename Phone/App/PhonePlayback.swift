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

/// Recording hasn't come to the phone yet, so there is never one running.
@MainActor final class Recordings {
    var isBusy: Bool { false }
    func feed(of channel: Playable) -> LiveRecorder? { nil }
    func streams(of source: String?) -> Int { 0 }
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
    func streamsLeft(_ item: Playable) -> Int { info?.maxConnections ?? 1 }
    func recordingInTheWay(of item: Playable) -> Recording? { nil }
    func watched(_ channel: Playable) { library.watched(channel: channel) }
    func unwatched(_ channel: Playable) { library.unwatched(channel: channel) }

    func streamURL(_ item: Playable, attempt: Int, from: Int = 0) -> URL? {
        item.remote == nil ? address(item, attempt: attempt, from: from) : nil
    }

    /// Watched to the end.
    func finish(_ item: Playable, next: Playable?) {
        if item.remote != nil { jelly.finish(item, next: next) } else { library.finish(item, next: next) }
    }
}
