import Foundation

/// When a show's next episode comes, as TVmaze knows it. Free under CC BY-SA, credited in Settings > About.
enum ReleaseCalendar {
    struct Next: Equatable, Sendable {
        let season: Int
        let number: Int
        let name: String
        let date: Date
    }

    static func address(_ show: String) -> URL? {
        var parts = URLComponents(string: "https://api.tvmaze.com/singlesearch/shows")
        parts?.queryItems = [URLQueryItem(name: "q", value: show), URLQueryItem(name: "embed", value: "nextepisode")]
        return parts?.url
    }

    /// Nil where none is announced.
    static func read(_ data: Data) -> Next? {
        struct Episode: Decodable { let season, number: Int?; let name, airstamp: String? }
        struct Embedded: Decodable { let nextepisode: Episode? }
        struct Show: Decodable { let _embedded: Embedded? }
        guard let next = (try? JSONDecoder().decode(Show.self, from: data))?._embedded?.nextepisode,
              let season = next.season, let number = next.number,
              let date = next.airstamp.flatMap({ try? Date.ISO8601FormatStyle().parse($0) }) else { return nil }
        return Next(season: season, number: number, name: next.name ?? "", date: date)
    }
}
