import Foundation

// Also part of the iPhone app: see Phone/project.yml.

/// A film or a series, as shown on shelves, in the hero and on the details page.
enum Title: Hashable, Identifiable {
    case movie(Playable)
    case series(Series)

    var id: String {
        switch self {
        case .movie(let m): return m.id
        case .series(let s): return "series-\(s.id)" + (s.source.map { "@\($0)" } ?? "")
        }
    }
    var name: String {
        switch self {
        case .movie(let m): return m.title
        case .series(let s): return s.title
        }
    }
    var art: String? {
        switch self {
        case .movie(let m): return m.art
        case .series(let s): return s.art
        }
    }
    var rating: String? {
        switch self {
        case .movie(let m): return m.rating
        case .series(let s): return s.rating
        }
    }
    var group: String? {
        switch self {
        case .movie(let m): return m.group
        case .series(let s): return s.group
        }
    }
}

extension Title {
    /// How favourites store it.
    var playable: Playable {
        switch self {
        case .movie(let m): return m
        case .series(let s):
            return Playable(kind: .series, streamID: s.id, title: s.title, art: s.art, fileExtension: "", rating: s.rating, group: s.group, source: s.source, remote: s.remote)
        }
    }

    /// The page a started movie or episode belongs to. Recordings and past shows have none.
    /// Not an init: a second one with a label makes `compactMap(Title.init)` ambiguous.
    static func continuing(_ item: Playable) -> Title? {
        guard !item.isRecording, item.past == nil else { return nil }
        guard item.kind == .episode else { return Title(item) }
        // A server's episode without its show's name on the server has no page to ask for.
        guard let id = item.series, item.remote == nil || item.show != nil else { return nil }
        var series = Series(id: id, title: item.title, art: item.art, rating: item.rating, group: item.group, source: item.source)
        series.remote = item.show
        return .series(series)
    }

    init?(_ item: Playable) {
        switch item.kind {
        case .movie: self = .movie(item)
        case .series:
            var series = Series(id: item.streamID, title: item.title, art: item.art, rating: item.rating, group: item.group, source: item.source)
            series.remote = item.remote
            self = .series(series)
        case .live, .episode: return nil
        }
    }
}

struct TitleDetail {
    var plot: String?
    var genre: String?
    var cast: String?
    var duration: String?
    var year: String?
    var backdrop: String?
    var tmdb: Int?
    var seasons: [Season] = []
    var director: String?
    var country: String?
    var age: String?
    /// "4K", "HDR", "5.1".
    var badges: [String] = []
    /// Only from a Jellyfin server: what finds episode pictures it lacks.
    var imdb: String?
    /// The trailer's number at YouTube.
    var trailer: String?
    /// Only from a Jellyfin server.
    var studio: String?

    /// All episodes in order, ready to play.
    func queue(of series: Series) -> [Playable] {
        seasons.flatMap(\.episodes).map { $0.playable(of: series, tmdb: tmdb, year: year.flatMap { Int($0) }) }
    }
}
