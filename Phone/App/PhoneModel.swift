import SwiftUI

/// What is on the screen in the player, and for a channel the list to step through.
struct PhoneWatching: Identifiable {
    let item: Playable
    var list: [Playable] = []
    var id: String { item.id }
}

@MainActor @Observable
final class PhoneModel {
    let account: Account
    private let provider: TVProvider
    var groups: [Category] = []
    /// Copies of a channel as one entry, as on the Apple TV.
    var channels: [Playable] = []
    var movies: [Playable] = []
    var newest: [Playable] = []
    var problem: String?
    var loaded = false
    var watching: PhoneWatching?
    /// Favorites, recent channels and where films were left, kept the way the Apple TV keeps them.
    var library: Library { didSet { UserDefaults.standard.set(try? JSONEncoder().encode(library), forKey: key) } }
    private var file: GuideFile?
    private var short: [String: [Programme]] = [:]
    private var key: String { "library|\(account.id)" }

    init(account: Account) {
        self.account = account
        provider = account.provider
        library = UserDefaults.standard.data(forKey: "library|\(account.id)")
            .flatMap { try? JSONDecoder().decode(Library.self, from: $0) } ?? Library()
    }

    func load() async {
        do {
            problem = nil
            groups = try await provider.categories(.live)
            channels = ChannelFold.fold(try await provider.channels(category: nil)).map(\.shown)
            loaded = true
        } catch {
            problem = error.localizedDescription
            return
        }
        // Not every provider has films.
        movies = (try? await provider.movies(category: nil)) ?? []
        newest = Array(movies.filter { $0.art != nil }.sorted { ($0.added ?? 0) > ($1.added ?? 0) }.prefix(8))
        if account.isList { await readGuide() }
    }

    func channels(in group: String?) -> [Playable] {
        guard let group else { return library.favourites.filter(\.isLive) }
        return channels.filter { $0.group == group || $0.also?.contains(group) == true }
    }

    func play(_ item: Playable, in list: [Playable] = []) {
        if item.isLive { library.watched(channel: item) }
        watching = PhoneWatching(item: item, list: list)
    }

    func address(_ item: Playable, attempt: Int) -> URL? { provider.streamURL(item, attempt: attempt, format: .automatic) }

    /// What is on and what comes after.
    func guide(_ channel: Playable) -> [Programme] {
        let all = account.isList ? file?.programmes(id: channel.guideID, name: channel.title) ?? [] : short[channel.id] ?? []
        return Array(all.filter { $0.end > Date() }.prefix(2))
    }

    /// An Xtream server is asked channel by channel, as each comes into view.
    func askGuide(_ channel: Playable) async {
        guard !account.isList, guide(channel).isEmpty else { return }
        if let found = try? await provider.guide(channel: channel.streamID, limit: 4) { short[channel.id] = found }
    }

    private func readGuide() async {
        guard let url = await provider.guideFiles().first else { return }
        file = await Task.detached { () -> GuideFile? in
            let new = FileManager.default.temporaryDirectory.appendingPathComponent("guide.xml")
            guard (try? await XtreamClient.download(url, to: new, .shared)) != nil,
                  var data = try? Data(contentsOf: new, options: .mappedIfSafe) else { return nil }
            if let body = GuideFile.gzipBody(data), let open = try? (body as NSData).decompressed(using: .zlib) { data = open as Data }
            return GuideFile(data: data, window: Date().addingTimeInterval(-3600)...Date().addingTimeInterval(43200))
        }.value
    }
}
