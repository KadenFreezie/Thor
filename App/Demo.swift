import SwiftUI

/// Made-up channels, films and artwork, for trying the screens without a provider
/// (launch arguments: -demo YES -page live). Nothing here runs in normal use.
enum Demo {
    static let isOn = UserDefaults.standard.bool(forKey: "demo")
    private static let requested = UserDefaults.standard.string(forKey: "page") ?? ""
    static var page: Page? { isOn ? ["game", "leagues", "tiles"].contains(requested) ? .sports : requested == "about" ? .settings : Page(rawValue: requested) : nil }
    static var drawer: Drawer? { isOn ? requested == "arrange" ? .arrange(.live, nil) : nil : nil }
    static var showsLeagues: Bool { isOn && ["leagues", "tiles"].contains(requested) }
    static var showsGame: Bool { isOn && requested == "game" }
    static var showsOptions: Bool { isOn && requested == "options" }
    static var showsProfiles: Bool { isOn && requested == "profiles" }
    static var showsPhone: Bool { isOn && requested == "phone" }
    static var household: Household {
        var home = Household()
        home.edit(Household.first) { $0.name = "Alex" }
        home.add(name: "Sam", id: "sam")
        home.add(name: "Robin", kids: true, id: "robin")
        return home
    }
    static var showsAbout: Bool { isOn && requested == "about" }
    static var showsMulti: Bool { isOn && requested == "multi" }
    /// Every picture but "menu" shows the page with the sidebar folded.
    static var foldsMenu: Bool { isOn && !["menu", "game", "detail", "arrange", "player", "options", "multi", "film", "remote", "profiles", "phone"].contains(requested) }
    static var preferences: Preferences {
        var p = Preferences()
        p.movies = ["movies", "series", "detail", "film"].contains(requested)
        p.series = p.movies
        p.leagueLook = requested == "tiles" ? .tiles : .columns
        return p
    }
    static var showsDetail: Bool { isOn && requested == "detail" }

    static var sports: SportsChoices {
        var choices = SportsChoices()
        for i in [0, 3] { choices.toggle(DemoSports.team(i, "football/nfl")) }
        choices.toggle(league: "basketball/nba")
        return choices
    }

    /// "player" shows live TV, "film" a film.
    static var showsPlayer: Bool { isOn && ["player", "film", "options"].contains(requested) }
    static var playerItem: Playable? { requested == "film" ? library.resume.first?.item : library.recentChannels.first }

    static let account = Account(server: "http://demo.invalid", username: "demo", password: "demo")
    static let still = "http://demo.invalid/wide/901"

    static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [DemoProtocol.self]
        return URLSession(configuration: config)
    }()

    static let films = ["The Long Orbit", "Saltwater Kings", "Paper Lanterns", "Night Freight", "Glass Harbor",
                        "A Quiet Ridge", "Ember Season", "The Cartographer", "Low Tide", "Northbound"]
    static let channels = ["Harbor News HD", "Summit Sports 4K", "Kite Kids", "Cinema Nine FHD", "Atlas Nature",
                           "Copper Comedy", "Signal Music", "Hearth & Home", "Vector Science", "Prairie Local", "Game 01: Gulls @ Wolves HD"]

    static var library: Library {
        var lib = Library()
        for i in [3, 2, 1, 0] {
            lib.progress(Playable(kind: .movie, streamID: 100 + i, title: films[i], subtitle: "Movie",
                                  art: "http://demo.invalid/wide/\(100 + i)", fileExtension: "mp4"),
                         seconds: 1500 + i * 900, duration: 6600)
        }
        let live = channels.enumerated().map {
            Playable(kind: .live, streamID: $0.offset + 1, title: $0.element, subtitle: nil,
                     art: "http://demo.invalid/logo/\($0.offset + 1)", fileExtension: "ts")
        }
        for channel in live[..<3].reversed() { lib.watched(channel: channel) }
        for channel in live[3..<9] { lib.toggleFavourite(channel) }
        for i in [6, 7, 8] {
            lib.toggleFavourite(Playable(kind: .movie, streamID: 100 + i, title: films[i], subtitle: nil,
                                         art: "http://demo.invalid/poster/\(100 + i)", fileExtension: "mp4", rating: "7.8"))
        }
        return lib
    }
}

/// Invented teams and scores.
enum DemoSports {
    private static let clubs = [("Harbor City", "Gulls", "1f6fb2"), ("Ridgeline", "Wolves", "7a2f8f"), ("Copper Bay", "Miners", "b4551d"),
                                ("Northfield", "Owls", "22714a"), ("Red Mesa", "Hawks", "a8232f"), ("Lakeshore", "Pilots", "1b3f73"),
                                ("Stonebridge", "Rams", "5a6470"), ("Palm Point", "Rays", "0f7f86")]

    /// The letter and colour for a badge, by the number its picture is asked for with.
    static func badge(_ seed: Int) -> (text: String, color: UIColor)? {
        if seed >= 20, seed < 20 + clubs.count {
            let club = clubs[seed - 20], hex = Int(club.2, radix: 16) ?? 0
            return (String(club.1.prefix(1)), UIColor(red: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: 1))
        }
        guard seed >= 1, seed <= Demo.channels.count else { return nil }
        let words = Demo.channels[seed - 1].split(separator: " ").filter { $0.first?.isLetter == true && !["HD", "FHD"].contains($0) }
        return (words.prefix(2).compactMap(\.first).map(String.init).joined(), UIColor(hue: CGFloat((seed * 47) % 360) / 360, saturation: 0.55, brightness: 0.62, alpha: 1))
    }

    static func team(_ i: Int, _ league: String) -> Team {
        let c = clubs[i % clubs.count]
        return Team(league: league, teamID: "\(i % clubs.count)", name: "\(c.0) \(c.1)", short: c.1, others: [c.0, c.1],
                    logo: "http://demo.invalid/logo/\(20 + i % clubs.count)", color: c.2)
    }

    private static func node(_ i: Int) -> [String: Any] {
        let c = clubs[i % clubs.count]
        return ["id": "\(i % clubs.count)", "displayName": "\(c.0) \(c.1)", "shortDisplayName": c.1, "location": c.0, "name": c.1,
                "color": c.2, "logo": "http://demo.invalid/logo/\(20 + i % clubs.count)"]
    }

    static func reply(_ url: URL) -> Data {
        let path = url.path
        let object: Any
        if path.hasSuffix("/standings") {
            let names = ["wins", "losses", "ties", "winPercent", "gamesBehind", "pointsFor", "pointsAgainst", "streak", "gamesPlayed", "points", "pointDifferential", "otLosses"]
            object = ["children": ["East", "West"].enumerated().map { group -> [String: Any] in
                let entries = (0..<4).map { i -> [String: Any] in
                    let values = ["\(12 - i * 2)", "\(3 + i * 2)", "0", String(format: ".%03d", 800 - i * 130), i == 0 ? "-" : "\(i * 2)", "\(410 - i * 31)",
                                  "\(290 + i * 22)", i % 2 == 0 ? "W3" : "L1", "15", "\(36 - i * 5)", "+\(24 - i * 9)", "2"]
                    return ["team": node(group.offset * 4 + i), "stats": zip(names, values).map { ["name": $0, "displayValue": $1] }]
                }
                return ["name": group.element, "standings": ["entries": entries]]
            }]
        } else if path.hasSuffix("/teams") {
            object = ["sports": [["leagues": [["teams": clubs.indices.map { ["team": node($0)] }]]]]]
        } else if path.contains("nfl") || path.contains("nba") || path.contains("nhl") || path.contains("eng.1") {
            let offsets = [-1.5, 1, 3, 26, 50, -26]
            let shift = path.contains("nba") ? 4 : path.contains("nhl") ? 2 : path.contains("eng.1") ? 5 : 0
            let score = path.contains("nba") ? ("91", "88", "Q4 2:40") : path.contains("nhl") ? ("2", "3", "P3 11:05") : path.contains("eng.1") ? ("1", "1", "78'") : ("17", "24", "4th 6:12")
            object = ["events": offsets.enumerated().map { i, hours -> [String: Any] in
                let state = i == 0 ? "in" : hours < 0 ? "post" : "pre"
                let a = (i == 0 ? 0 : i + 1) + shift, b = (i == 0 ? 1 : i + 4) + shift
                func side(_ n: Int, _ home: Bool) -> [String: Any] {
                    ["homeAway": home ? "home" : "away", "score": home ? score.0 : score.1, "winner": !home, "team": node(n),
                     "records": [["summary": "\(11 - n % 8)-\(4 + n % 8)"]], "linescores": state == "pre" ? [] : [["displayValue": home ? "3" : "10"], ["displayValue": home ? "14" : "7"], ["displayValue": home ? "0" : "7"]]]
                }
                return ["id": "\(path.count)\(i)", "name": "Game", "date": ISO8601DateFormatter().string(from: Date().addingTimeInterval(hours * 3600)),
                        "competitions": [["competitors": [side(b, true), side(a, false)], "broadcasts": [["names": ["Summit Sports"]]],
                                          "venue": ["fullName": "Foundry Field", "address": ["city": "Ridgeline"]],
                                          "status": ["type": ["state": state, "shortDetail": state == "in" ? score.2 : "Final"]]] as [String: Any]]]
            }]
        } else {
            object = ["events": [[String: Any]]()]
        }
        return (try? JSONSerialization.data(withJSONObject: object)) ?? Data()
    }
}

final class DemoProtocol: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        guard let url = request.url else { return }
        let parts = url.pathComponents
        let body: Data
        if url.host == "site.api.espn.com" {
            body = DemoSports.reply(url)
        } else if parts.count == 3, let seed = Int(parts[2]) {
            body = Self.picture(parts[1], seed)
        } else {
            let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
            body = Self.json(query.first { $0.name == "action" }?.value ?? "", query)
        }
        let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: body)
        client?.urlProtocolDidFinishLoading(self)
    }

    private static func json(_ action: String, _ query: [URLQueryItem]) -> Data {
        let base = "http://demo.invalid"
        let object: Any
        switch action {
        case "get_live_categories":
            object = ["News", "Sports", "Kids", "Movies", "Documentary", "Music", "Local", "World"].enumerated()
                .map { ["category_id": "\($0.offset + 1)", "category_name": $0.element] }
        case "get_vod_categories", "get_series_categories":
            object = ["New this week", "Popular", "Drama", "Science fiction", "Comedy", "Family"].enumerated()
                .map { ["category_id": "\($0.offset + 1)", "category_name": $0.element] }
        case "get_live_streams":
            object = Demo.channels.enumerated()
                .map { ["stream_id": $0.offset + 1, "name": $0.element, "stream_icon": "\(base)/logo/\($0.offset + 1)"] as [String: Any] }
        case "get_vod_streams", "get_series":
            let shift = Int(query.first { $0.name == "category_id" }?.value ?? "") ?? 0
            object = Demo.films.indices.map { i -> [String: Any] in
                let n = (i + shift * 3) % Demo.films.count
                return ["stream_id": 100 + n, "series_id": 200 + n, "name": Demo.films[n], "rating": "\(7.0 + Double(n) / 5)",
                        "stream_icon": "\(base)/poster/\(100 + n)", "cover": "\(base)/poster/\(200 + n)"]
            }
        case "get_vod_info", "get_series_info":
            let id = query.first { ["vod_id", "series_id"].contains($0.name) }?.value ?? "1"
            object = ["info": ["plot": "A crew that was never meant to meet has one night to bring the last ship home, and nobody aboard agrees on where home is.",
                               "genre": "Drama, Adventure", "releasedate": "2026-03-01", "duration": "1h 50m",
                               "backdrop_path": ["\(base)/wide/\(id)"]]]
        case "get_short_epg":
            let id = Int(query.first { $0.name == "stream_id" }?.value ?? "") ?? 1
            let shows = ["Evening Report", "The Long View", "City Limits", "Weather Desk", "Late Edition", "Open Water",
                         "Kitchen Table", "Night Shift", "First Light"]
            let lengths = [60, 30, 90, 30, 45, 120, 60]
            var at = Int(Date().timeIntervalSince1970) / 1800 * 1800 - id % 3 * 1800
            object = ["epg_listings": (0..<14).map { i -> [String: Any] in
                let start = at
                at += lengths[(i + id) % lengths.count] * 60
                return ["title": shows[(i * 2 + id) % shows.count], "start_timestamp": start, "stop_timestamp": at,
                        "description": "Tonight's stories, told live from the studio floor, with guests from along the coast and a first look at tomorrow."]
            }]
        default:
            object = ["user_info": ["auth": 1, "status": "Active", "exp_date": "1830000000", "max_connections": "2"]]
        }
        return (try? JSONSerialization.data(withJSONObject: object)) ?? Data()
    }

    /// Layered hills under a low sun, coloured by the seed.
    private static func picture(_ kind: String, _ seed: Int) -> Data {
        let size = kind == "poster" ? CGSize(width: 500, height: 750) : kind == "logo" ? CGSize(width: 300, height: 180) : CGSize(width: 1920, height: 1080)
        let hue = CGFloat((seed * 47) % 360) / 360
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).pngData { context in
            let g = context.cgContext
            if kind == "logo" {
                let (text, color) = DemoSports.badge(seed) ?? ("T", UIColor(hue: hue, saturation: 0.6, brightness: 0.7, alpha: 1))
                let team = seed >= 20
                // A round badge for a team, a plain plate for a channel.
                let area = team ? CGRect(x: 65, y: 5, width: 170, height: 170) : CGRect(origin: .zero, size: size)
                color.setFill()
                UIBezierPath(roundedRect: area, cornerRadius: team ? 85 : 0).fill()
                if team {
                    UIColor.white.withAlphaComponent(0.9).setStroke()
                    let ring = UIBezierPath(ovalIn: area.insetBy(dx: 11, dy: 11))
                    ring.lineWidth = 5
                    ring.stroke()
                }
                let look: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: team ? 100 : 96, weight: .heavy), .foregroundColor: UIColor.white]
                let box = (text as NSString).size(withAttributes: look)
                (text as NSString).draw(at: CGPoint(x: area.midX - box.width / 2, y: area.midY - box.height / 2), withAttributes: look)
                return
            }
            let sky = [UIColor(hue: hue, saturation: 0.75, brightness: 0.35, alpha: 1).cgColor,
                       UIColor(hue: (hue + 0.12).truncatingRemainder(dividingBy: 1), saturation: 0.6, brightness: 0.95, alpha: 1).cgColor]
            if let gradient = CGGradient(colorsSpace: nil, colors: sky as CFArray, locations: nil) {
                g.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 0, y: size.height * 0.75), options: .drawsAfterEndLocation)
            }
            let sun = size.height * 0.3
            UIColor(white: 1, alpha: 0.9).setFill()
            g.fillEllipse(in: CGRect(x: size.width * 0.62 - sun / 2, y: size.height * 0.28, width: sun, height: sun))
            for layer in 0..<4 {
                UIColor(hue: hue, saturation: 0.7, brightness: 0.34 - CGFloat(layer) * 0.08, alpha: 1).setFill()
                g.move(to: CGPoint(x: 0, y: size.height))
                for x in stride(from: CGFloat(0), through: size.width, by: 8) {
                    let wave = sin(x / size.width * (4 + CGFloat(layer) * 2) + CGFloat(seed + layer * 3)) * size.height * 0.06
                    g.addLine(to: CGPoint(x: x, y: size.height * (0.56 + CGFloat(layer) * 0.11) + wave))
                }
                g.addLine(to: CGPoint(x: size.width, y: size.height))
                g.fillPath()
            }
        }
    }
}
