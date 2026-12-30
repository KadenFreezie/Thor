import Foundation

/// Pictures from TVmaze for the episodes a Jellyfin server has none of. Free under CC BY-SA, so it is credited in Settings > About.
enum EpisodeStills {
    /// Which show is which there. It answers by sending on to the show.
    static func find(_ imdb: String) -> URL? {
        guard imdb.hasPrefix("tt"), imdb.dropFirst(2).allSatisfy(\.isNumber) else { return nil }
        return URL(string: "https://api.tvmaze.com/lookup/shows?imdb=\(imdb)")
    }

    static func show(_ data: Data) -> Int? {
        struct Show: Decodable { let id: Int }
        return (try? JSONDecoder().decode(Show.self, from: data))?.id
    }

    static func list(_ show: Int) -> URL? { URL(string: "https://api.tvmaze.com/shows/\(show)/episodes") }

    private struct One: Decodable {
        struct Picture: Decodable { let original: String? }
        let name: String?
        let airdate: String?
        let image: Picture?
    }

    /// A picture for each episode that is surely the same one, by its own number here. Seasons are often split differently there,
    /// so it goes by the name, or else by the day it was first shown.
    static func match(_ seasons: [Season], _ data: Data) -> [Int: String] {
        guard let there = try? JSONDecoder().decode([One].self, from: data) else { return [:] }
        func plain(_ name: String?) -> String? {
            let out = String((name ?? "").lowercased().filter { $0.isLetter || $0.isNumber })
            // "Episode 3" is what every show calls some of them.
            return out.isEmpty || out.hasPrefix("episode") || out.hasPrefix("untitled") ? nil : out
        }
        let named = Dictionary(grouping: there.filter { plain($0.name) != nil }) { plain($0.name)! }
        let dated = Dictionary(grouping: there.filter { !($0.airdate ?? "").isEmpty }) { $0.airdate! }
        let here = seasons.filter { $0.number > 0 }.sorted { $0.number < $1.number }.flatMap { $0.episodes.sorted { $0.number < $1.number } }
        let days = Dictionary(grouping: here.filter { $0.released != nil }) { String($0.released!.prefix(10)) }
        var found: [Int: String] = [:]
        for episode in here {
            var same: One?
            if let name = plain(episode.title), named[name]?.count == 1 { same = named[name]?.first }
            // Several on one day go in order, but only when both have as many.
            else if let day = episode.released.map({ String($0.prefix(10)) }), let ours = days[day], let theirs = dated[day], ours.count == theirs.count,
                    let at = ours.firstIndex(where: { $0.id == episode.id }) { same = theirs[at] }
            if let picture = same?.image?.original { found[episode.id] = picture }
        }
        return found
    }
}
