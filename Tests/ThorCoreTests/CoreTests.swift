import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import ThorCore

final class TrailerTests: XCTestCase {
    func testTrailerNumbers() {
        for one in ["dQw4w9WgXcQ", "https://www.youtube.com/watch?v=dQw4w9WgXcQ&t=1", "https://youtu.be/dQw4w9WgXcQ", "http://youtube.com/embed/dQw4w9WgXcQ"] {
            XCTAssertEqual(Trailer.youTube(one), "dQw4w9WgXcQ", one)
        }
        XCTAssertNil(Trailer.youTube("https://vimeo.com/12345678901"))
        XCTAssertNil(Trailer.youTube(""))
    }
}

final class SpokenTests: XCTestCase {
    func testLines() {
        XCTAssertEqual(Spoken.line("<i>JOHN: Wait!</i>\n- [door slams] Who's there?"), "Wait! Who's there?")
        XCTAssertNil(Spoken.line("♪ [music] ♪"))
        XCTAssertEqual(Spoken.line("Note: this stays."), "Note: this stays.")
    }
}

final class ReleaseCalendarTests: XCTestCase {
    func testNextEpisode() {
        let answer = #"{"name":"X","_embedded":{"nextepisode":{"season":2,"number":4,"name":"Salt","airstamp":"2027-01-02T01:00:00+00:00"}}}"#
        XCTAssertEqual(ReleaseCalendar.read(Data(answer.utf8)), .init(season: 2, number: 4, name: "Salt", date: Date(timeIntervalSince1970: 1_798_851_600)))
        XCTAssertNil(ReleaseCalendar.read(Data(#"{"name":"X"}"#.utf8)))
    }
}

final class SubtitleSyncTests: XCTestCase {
    func testFindsTheDelay() throws {
        // Lines at uneven places, and speech that comes 2.3 seconds after each.
        let lines = (0..<15).map { i -> (from: Double, to: Double) in
            let from = Double(i) * 6 + Double(i * i % 7) * 0.7
            return (from, from + 1.5 + Double(i % 3))
        }
        var loudness: [Int: Float] = [:]
        for step in 0..<800 {
            let time = (Double(step) + 0.5) * SubtitleSync.step - 2.3
            loudness[step] = lines.contains { time >= $0.from && time < $0.to } ? 0.2 : 0.002
        }
        XCTAssertEqual(try XCTUnwrap(SubtitleSync.delay(loudness: loudness, lines: lines)), 2.3, accuracy: 0.15)
        XCTAssertNil(SubtitleSync.delay(loudness: loudness, lines: []))
    }
}

final class EditTests: XCTestCase {
    func testRenames() {
        var channel = Playable(kind: .live, streamID: 7, title: "US| ESPN", fileExtension: "m3u8")
        channel.group = "3"
        var library = Library()
        library.toggleFavourite(channel)
        library.rename(channel: channel, to: " ESPN ")
        library.rename(.live, group: "3", was: "US| SPORTS", to: "Sports")
        XCTAssertEqual(library.favourites.first?.title, "ESPN")
        XCTAssertEqual(library.renamed([channel]).first?.title, "ESPN")
        XCTAssertEqual(library.name(.live, Category(id: "3", name: "US| SPORTS")).name, "Sports")

        library.rename(channel: channel, to: "")
        XCTAssertEqual(library.favourites.first?.title, "US| ESPN")
        XCTAssertTrue(library.channelNames.isEmpty)
    }
}

final class CoreTests: XCTestCase {
    private func decode<T: Decodable>(_ json: String) throws -> T {
        try JSONDecoder().decode(T.self, from: Data(json.utf8))
    }

    func testAccountParsing() {
        XCTAssertEqual(Account.parse(server: " tv.example.com:8080/ ", username: "u", password: "p")?.server, "http://tv.example.com:8080")
        let m3u = Account.parse(server: "http://tv.example.com:80/get.php?username=bob&password=s%26x&type=m3u_plus", username: "", password: "")
        XCTAssertEqual(m3u, Account(server: "http://tv.example.com:80", username: "bob", password: "s&x"))
        XCTAssertEqual(Account.parse(server: "HTTPS://x.tv/player_api.php", username: "u", password: "p")?.server, "https://x.tv")
        XCTAssertNil(Account.parse(server: "tv.example.com", username: "", password: "p"))
        XCTAssertNil(Account.parse(server: "", username: "u", password: "p"))
    }

    func testDemo() {
        let demo = Account.parse(server: " Demo ", username: "", password: "")
        XCTAssertEqual(demo?.server, Account.demo)
        XCTAssertEqual(demo?.isList, true)
        XCTAssertEqual(demo?.name, "Demo")
        // Some people fill in all three.
        XCTAssertEqual(Account.parse(server: "demo", username: "demo", password: "demo"), demo)
        for (link, pieces) in [("https://h/a.ism/.m3u8", true), ("https://h/a.M3U8?key=1", true), ("http://h/live/u/p/1.ts", false), ("http://h/u/p/1", false)] {
            XCTAssertEqual(URL(string: link)?.isPieces, pieces, link)
        }
    }

    func testSampleGames() throws {
        let calendar = Calendar(identifier: .gregorian)
        func stamp(_ date: Date) -> String {
            let c = calendar.dateComponents([.year, .month, .day], from: date)
            return String(format: "%04d%02d%02d", c.year!, c.month!, c.day!)
        }
        for minutes in stride(from: 0, to: 24 * 60, by: 95) {
            let now = Date(timeIntervalSince1970: 1_798_480_000 + Double(minutes) * 60)
            var games: [Game] = []
            for day in -1...6 {
                let page = try ScoresFeed.day(SampleGames.reply("/v1/day/\(stamp(now.addingTimeInterval(Double(day) * 86_400))).json", now: now))
                XCTAssertFalse(page.scoresDown)
                games += page.games.values.flatMap { $0 }
            }
            XCTAssertEqual(Set(games.map(\.id)).count, games.count)
            let live = games.filter { $0.state == .live }
            XCTAssertEqual(Set(live.map(\.league.path)), Set(SampleGames.series.map(\.path)))
            XCTAssertEqual(live.count, 4)
            // Nobody plays twice at once.
            XCTAssertEqual(Set(live.flatMap(\.sides).map(\.team.teamID)).count, 8)
            XCTAssertGreaterThan(games.filter { $0.state == .upcoming }.count, 40)
            for game in games {
                XCTAssertEqual(game.state == .upcoming, game.start > now)
                XCTAssertEqual(game.note, SampleGames.note)
                for side in game.sides where game.state != .upcoming {
                    XCTAssertEqual(side.score.flatMap(Int.init), side.periods.compactMap(Int.init).reduce(0, +))
                }
            }

            // The demo's own channel shows it, going by its guide.
            let one = try XCTUnwrap(live.first { $0.league.path == "football/nfl" })
            let channel = Playable(kind: .live, streamID: 1, title: "Summit Sports", fileExtension: "m3u8", guideID: "summit.sports")
            let shown = Programme(title: "NFL: \(one.title)", summary: nil, start: one.start, end: one.start + SampleGames.length)
            XCTAssertEqual(GameFinder.game(on: channel, showing: shown, of: live), one)
        }
        for number in 0..<400 {
            for league in 0..<3 {
                let end = SampleGames.score(league, number, 1)
                XCTAssertNotEqual(end.away.reduce(0, +), end.home.reduce(0, +))
                let half = SampleGames.score(league, number, 0.5)
                XCTAssertLessThanOrEqual(half.home.reduce(0, +), end.home.reduce(0, +))
            }
        }
        XCTAssertEqual(try ScoresFeed.tables(SampleGames.reply("/v1/tables.json")).count, 4)
        for one in SampleGames.series {
            let league = try XCTUnwrap(League.at(one.path))
            XCTAssertEqual(league.name, one.name)
            let table = try ScoresFeed.table(SampleGames.reply("v1/table/\(one.path).json"), league: league)
            XCTAssertEqual(table.groups.flatMap(\.rows).count, 8)
            XCTAssertFalse(table.groups.flatMap(\.rows).contains { $0.values.contains("-") && league.path.hasPrefix("soccer") })
            XCTAssertEqual(try ScoresFeed.teams(SampleGames.reply("v1/teams/\(one.path).json"), league: one.path).count, 8)
        }
        XCTAssertTrue(SampleGames.choices.outdated.isEmpty)

        // The guide of the demo playlist is written elsewhere, and has to hold the same games.
        let script = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("demo/make.py")
        let text = try String(contentsOf: script, encoding: .utf8)
        let clubs = SampleGames.clubs.map { "\"\($0.0) \($0.1)\"" }.joined(separator: ", ")
        let series = SampleGames.series.map { "(\"\($0.name)\", \"\($0.network)\", \($0.pair.0), \($0.pair.1))" }.joined(separator: ", ")
        XCTAssertTrue(text.contains("CLUBS = [\(clubs)]"))
        XCTAssertTrue(text.contains("SERIES = [\(series)]"))
    }

    func testURLsEscapeCredentials() {
        let c = XtreamClient(account: Account(server: "http://h:80", username: "a b", password: "p+/&"))
        XCTAssertEqual(c.apiURL("get_series", ["category_id": "4"])?.absoluteString,
                       "http://h:80/player_api.php?username=a%20b&password=p%2B%2F%26&action=get_series&category_id=4")
        let ch = Playable(kind: .live, streamID: 7, title: "x", fileExtension: "ts")
        XCTAssertEqual(c.streamURL(ch)?.absoluteString, "http://h:80/live/a%20b/p%2B%2F%26/7.ts")
        XCTAssertEqual(c.streamURL(ch, attempt: 1)?.pathExtension, "m3u8")
    }

    func testMessyLists() throws {
        let rows: LossyList<LiveRow> = try decode(#"[{"stream_id":"5","name":"A"},{"name":"broken"},null,{"stream_id":6,"name":null}]"#)
        XCTAssertEqual(rows.items.map(\.playable.streamID), [5, 6])
        let keyed: LossyList<LiveRow> = try decode(#"{"10":{"stream_id":2},"9":{"stream_id":1}}"#)
        XCTAssertEqual(keyed.items.map(\.playable.streamID), [1, 2])
        for empty in ["{}", "[]", "null", "false"] {
            let e: LossyList<LiveRow> = try decode(empty)
            XCTAssertTrue(e.items.isEmpty)
        }
    }

    func testSeriesShapes() throws {
        let dict: SeriesDetail = try decode(#"{"info":{"plot":"P","backdrop_path":["b.jpg"]},"episodes":{"2":[{"id":"9","episode_num":1,"season":2,"title":"T","info":[]}],"1":[{"id":"8","episode_num":"2","season":1},{"id":7,"episode_num":1,"season":1,"container_extension":"mkv"}]}}"#)
        XCTAssertEqual(dict.seasons.map(\.number), [1, 2])
        XCTAssertEqual(dict.seasons[0].episodes.map(\.id), [7, 8])
        XCTAssertEqual(dict.backdrop, "b.jpg")
        let nested: SeriesDetail = try decode(#"{"info":[],"episodes":[[{"id":1,"episode_num":1,"season":1}]]}"#)
        XCTAssertEqual(nested.seasons.count, 1)
        let none: SeriesDetail = try decode(#"{"episodes":[]}"#)
        XCTAssertTrue(none.seasons.isEmpty)
    }

    func testGuide() throws {
        let r: EPGResponse = try decode(#"{"epg_listings":[{"title":"TmV3cw==","description":"","start_timestamp":"200","stop_timestamp":"300"},{"title":"Live: Sport!","start_timestamp":100,"stop_timestamp":200},{"title":"dup","start_timestamp":100,"stop_timestamp":200}]}"#)
        XCTAssertEqual(r.programmes.map(\.title), ["Live: Sport!", "News"])
        XCTAssertEqual(r.programmes[0].progress(at: Date(timeIntervalSince1970: 150)), 0.5)
    }

    func testPreferences() {
        let c = XtreamClient(account: Account(server: "http://h", username: "u", password: "p"))
        let ch = Playable(kind: .live, streamID: 1, title: "x", fileExtension: "ts")
        XCTAssertEqual([0, 1].map { c.streamURL(ch, attempt: $0, format: .hls)?.pathExtension }, ["m3u8", "m3u8"])
        XCTAssertEqual([0, 1].map { c.streamURL(ch, attempt: $0, format: .ts)?.pathExtension }, ["ts", "ts"])
        XCTAssertNil(c.streamURL(Playable(kind: .series, streamID: 1, title: "x", fileExtension: "")))
        XCTAssertEqual(["US: News HD", "Sport 4K", "Movies FHD", "HDTV Shop", "Kids", "US: Old 720p"].map(Quality.of), ["HD", "4K", "FHD", nil, nil, "720p"])
        XCTAssertFalse(c.account.id.contains("p@"))
        XCTAssertEqual(c.account.name, "h")
    }

    func testLogoTone() {
        func image(_ px: [UInt8], edge: [UInt8]) -> [UInt8] {
            (0..<16).flatMap { i in [5, 6, 9, 10].contains(i) ? px : edge }
        }
        let clear: [UInt8] = [0, 0, 0, 0]
        XCTAssertLessThan(LogoTone.pick(image([255, 255, 255, 255], edge: clear)).red, 0.3)
        XCTAssertGreaterThan(LogoTone.pick(image([0, 0, 0, 255], edge: clear)).red, 0.7)
        let red = LogoTone.pick(image([230, 10, 10, 255], edge: clear))
        XCTAssertGreaterThan(red.red, red.green + 0.1)
        XCTAssertEqual(LogoTone.pick(image([255, 255, 255, 255], edge: [0, 0, 255, 255])).blue, 1, accuracy: 0.01)
        XCTAssertEqual(LogoTone.pick([]).red, 0.16)
    }

    private func day(_ s: String) -> Date {
        let f = ISO8601DateFormatter()
        return f.date(from: s)!
    }

    func testGuideFile() {
        let xml = """
        <?xml version="1.0"?><tv>
        <channel id="Espn.us"><display-name lang="en">ESPN</display-name><display-name>ESPN HD</display-name></channel>
        <channel id='bbc1'><display-name>BBC One</display-name></channel>
        <programme start="20261226143000 -0500" stop="20261226153000 -0500" channel="Espn.us"><title lang="en">Tom &amp; Jerry&#39;s</title><desc><![CDATA[A <b> day]]></desc></programme>
        <programme start="20261226153000 -05:00" stop="20261226163000 -05:00" channel="Espn.us" ><title>Q&A broken & fine</title><desc/></programme>
        <programme start="20261226200000" channel="bbc1"><title>No end</title></programme>
        <programme start="20261226203000 +0000" channel="bbc1"><title>Next</title></programme>
        <programme start="20260101000000 +0000" stop="20260101010000 +0000" channel="bbc1"><title>Old</title></programme>
        <programme start="garbage" channel="bbc1"><title>Bad</title></programme>
        <programme start="20261226210000 +0000" stop="20261226220000 +0000" channel="bbc1"><title>Late</title></programme>
        """
        let g = GuideFile(data: Data(xml.utf8), window: day("2026-12-26T12:00:00Z")...day("2026-12-27T12:00:00Z"))
        let espn = g.programmes(id: "ESPN.US", name: "")!
        XCTAssertEqual(espn.map(\.title), ["Tom & Jerry's", "Q&A broken & fine"])
        XCTAssertEqual(espn[0].summary, "A <b> day")
        XCTAssertNil(espn[1].summary)
        XCTAssertEqual(espn[0].start, day("2026-12-26T19:30:00Z"))
        XCTAssertEqual(espn[1].start, day("2026-12-26T20:30:00Z"))
        let bbc = g.programmes(id: nil, name: "UK: BBC One FHD")!
        XCTAssertEqual(bbc.map(\.title), ["No end", "Next", "Late"])
        XCTAssertEqual(bbc[0].end, day("2026-12-26T20:30:00Z"))
        XCTAssertNil(g.programmes(id: "zzz", name: "Unknown"))
        XCTAssertTrue(GuideFile(data: Data("<html>no</html>".utf8), window: Date.distantPast...Date.distantFuture).channels.isEmpty)
    }

    /// A large file is read in pieces, one to a core. Nothing may get lost or change places where they meet.
    func testLargeGuideInPieces() {
        let padding = String(repeating: "x", count: 900)
        var xml = #"<tv><channel id="One"><display-name>One</display-name></channel>"#
        for i in 0..<6000 {
            let start = String(format: "202612%02d%02d%02d00 +0000", 1 + i / 1440, i / 60 % 24, i % 60)
            xml += "<programme start=\"\(start)\" channel=\"Ch\(i % 3)\"><title> Show \(i) </title><desc>\(padding)</desc></programme>\n"
        }
        let g = GuideFile(data: Data((xml + "</tv>").utf8), window: Date.distantPast...Date.distantFuture)
        XCTAssertEqual(g.channels.values.map(\.count).reduce(0, +), 6000)
        XCTAssertEqual(g.programmes(id: "ch1", name: "")?.map(\.title), (0..<2000).map { "Show \($0 * 3 + 1)" })
    }

    func testGuideRow() {
        let t = day("2026-12-26T20:00:00Z")
        func p(_ a: Double, _ b: Double) -> Programme { Programme(title: "\(a)", summary: nil, start: t.addingTimeInterval(a * 60), end: t.addingTimeInterval(b * 60)) }
        let row = GuideCell.row([p(-30, 20), p(40, 60), p(60, 300)], from: t, to: t.addingTimeInterval(7200))
        XCTAssertEqual(row.map { $0.end.timeIntervalSince($0.start) / 60 }, [20, 20, 20, 60])
        XCTAssertEqual(row.map { $0.programme == nil }, [false, true, false, false])
        XCTAssertEqual(GuideCell.row([], from: t, to: t.addingTimeInterval(7200)).count, 1)
        XCTAssertEqual(Programme.tidy([p(10, 30), p(0, 20), p(0, 5)]).map { $0.end.timeIntervalSince($0.start) / 60 }, [10, 20])
        XCTAssertEqual(p(0, 30).shifted(hours: -2).start, t.addingTimeInterval(-7200))
    }

    func testOldPreferencesStillLoad() throws {
        let p: Preferences = try decode(#"{"buffer":"long","captions":true}"#)
        XCTAssertEqual(p.buffer, .long)
        XCTAssertTrue(p.captions)
        XCTAssertTrue(p.autoplayNext)
    }

    private func game() throws -> Game {
        func side(_ city: String, _ nick: String) -> Side {
            Side(team: Team(league: "football/nfl", teamID: nick, name: "\(city) \(nick)", short: nick, others: [city, nick]), score: nil, record: nil, winner: false, periods: [])
        }
        return Game(league: try XCTUnwrap(League.at("football/nfl")), eventID: "401", title: "Cincinnati Bengals at Indianapolis Colts", start: day("2026-12-26T21:30:00Z"),
                    state: .live, status: "4:12 - 3rd", away: side("Cincinnati", "Bengals"), home: side("Indianapolis", "Colts"), networks: ["NFL Net"], venue: nil, note: nil)
    }

    func testBriefRecords() throws {
        func brief(_ path: String, _ values: [String]) throws -> String { try XCTUnwrap(League.at(path)).brief(values) }
        XCTAssertEqual(try brief("football/nfl", ["10", "5", "0", ".667", "1", "2", "W1"]), "10-5")
        XCTAssertEqual(try brief("football/nfl", ["5", "9", "1", ".367", "1", "2", "L1"]), "5-9-1")
        XCTAssertEqual(try brief("football/college-football", ["7-1", "11", "3", ".786", "1", "2", "W1"]), "7-1 · 11-3")
        XCTAssertEqual(try brief("football/college-football", ["-", "10", "2", ".833", "1", "2", "W1"]), "10-2")
        XCTAssertEqual(try brief("hockey/nhl", ["37", "24", "9", "4", "52", "W2"]), "24-9-4")
        XCTAssertEqual(try brief("soccer/eng.1", ["18", "12", "3", "3", "+20", "39"]), "39")
        XCTAssertEqual(try brief("basketball/nba", ["-", "-", "-", "-", "-"]), "-")
    }

    func testFindsChannels() throws {
        func ch(_ id: Int, _ name: String, _ guide: String? = nil) -> Playable {
            Playable(kind: .live, streamID: id, title: name, fileExtension: "ts", guideID: guide)
        }
        let channels = [ch(1, "US: NFL Network HD"), ch(2, "US: NFL Network ᵁᴴᴰ 4K"), ch(3, "NFL 05 | Bengals @ Colts 4:30PM"),
                        ch(4, "US: Local 9 WCPO", "wcpo.us"), ch(5, "NFL Films"), ch(6, "US: ESPN HD"), ch(7, "NFL: Cincinnati Bengals"),
                        ch(8, "##### NFL #####"), ch(9, "US: Talk", "talk.us"), ch(10, "Colts Classics")]
        let xml = """
        <tv><programme start="20261226210000 +0000" stop="20261227003000 +0000" channel="wcpo.us"><title>NFL Football</title><desc>The Bengals visit Indianapolis.</desc></programme>
        <programme start="20261226210000 +0000" stop="20261227003000 +0000" channel="talk.us"><title>Bengals Weekly</title></programme>
        <programme start="20261227210000 +0000" stop="20261228003000 +0000" channel="talk.us"><title>Bengals at Colts replay</title></programme></tv>
        """
        let guide = GuideFile(data: Data(xml.utf8), window: Date.distantPast...Date.distantFuture)
        let found = GameFinder(channels: channels, guide: guide).channels(for: try game())
        XCTAssertEqual(found.filter { $0.certainty == .showing }.map(\.channel.streamID).sorted(), [3, 4])
        XCTAssertEqual(found.filter { $0.certainty == .maybe }.map(\.channel.streamID), [2, 1, 7])
        let liked = GameFinder(channels: channels, guide: guide).channels(for: try game(), favourites: ["live-4"])
        XCTAssertEqual(liked.first?.channel.streamID, 4)
    }

    func testSharpestChannelFirst() throws {
        func ch(_ id: Int, _ name: String, _ guide: String? = nil) -> Playable {
            Playable(kind: .live, streamID: id, title: name, fileExtension: "ts", guideID: guide)
        }
        let channels = [ch(1, "US: NFL Network HD", "nfln.us"), ch(2, "US: NFL Network 4K"), ch(3, "US: NFL Network FHD"), ch(4, "US: NFL Network 4K Backup"),
                        ch(5, "NFL 05 | Bengals @ Colts")]
        let xml = #"<tv><programme start="20261226210000 +0000" stop="20261227003000 +0000" channel="nfln.us"><title>Bengals at Colts</title></programme></tv>"#
        let finder = GameFinder(channels: channels, guide: GuideFile(data: Data(xml.utf8), window: Date.distantPast...Date.distantFuture))
        // Only the HD copy has a guide, yet the 4K one shows the same and comes first. A favorite doesn't beat a sharper one.
        let found = finder.channels(for: try game(), favourites: ["live-1"])
        XCTAssertEqual(found.map(\.channel.streamID), [2, 4, 3, 1, 5])
        XCTAssertTrue(found.allSatisfy { $0.certainty == .showing })
        // What the picture turned out to be counts for more than the name.
        XCTAssertEqual(finder.channels(for: try game(), measured: Measured(lines: ["live-2": 720, "live-4": 720, "live-5": 720])).first?.channel.streamID, 3)
        XCTAssertEqual(finder.channels(for: try game(), favourites: ["live-5"], measured: Measured(lines: ["live-2": 720, "live-4": 720, "live-5": 1080])).first?.channel.streamID, 5)
        // One that was checked goes before one that only says 4K, and among those real 4K before stretched.
        XCTAssertEqual(finder.channels(for: try game(), measured: Measured(lines: ["live-3": 1080])).first?.channel.streamID, 3)
        XCTAssertEqual(finder.channels(for: try game(), measured: Measured(lines: ["live-3": 720])).first?.channel.streamID, 2)
        let now = Date()
        var moving = Measured(lines: ["live-2": 1080, "live-3": 1080, "live-4": 1080])
        func note(_ index: Int, _ frames: Double, _ rate: Double, _ codec: String = "h264") {
            if let flow = Flow(frames: frames, rate: rate, codec: codec) { moving.note(channels[index], flow: flow) }
        }
        note(1, 29.97, 12)
        note(2, 59.94, 6)
        note(3, 59.94, 5, "hevc")
        XCTAssertEqual(Array(finder.channels(for: try game(), measured: moving).map(\.channel.streamID).prefix(3)), [4, 3, 2])
        XCTAssertNil(Flow(frames: 59.94, rate: nil))
        // A playlist update gave a channel a new number: what was measured comes along with its name.
        var kept = Measured()
        kept.note(channels[2], lines: 1080)
        if let flow = Flow(frames: 59.94, rate: 7) { kept.note(channels[2], flow: flow) }
        let renumbered = ch(30, channels[2].title)
        XCTAssertTrue(kept.adopt([renumbered, channels[0]]))
        XCTAssertEqual(kept.flows[renumbered.id]?.rate, 7)
        XCTAssertEqual(kept.lines[renumbered.id], 1080)
        XCTAssertNil(kept.flows[channels[2].id])
        XCTAssertFalse(kept.adopt([renumbered]))
        XCTAssertTrue(SportsChannel.fits("US: ESPN2 HD"))
        XCTAssertTrue(SportsChannel.fits("US: TNT", group: "NBA League Pass"))
        XCTAssertFalse(SportsChannel.fits("US: CNN", group: "News"))
        var aged = Measured()
        aged.note(channels[0], lines: 1080, at: Date(timeIntervalSinceNow: -40 * 86400))
        XCTAssertTrue(aged.isStale("live-1"))
        XCTAssertTrue(aged.note(channels[0], lines: 1080), "Seeing it again dates it anew")
        XCTAssertFalse(aged.isStale("live-1"))
        // A stretched 1080p goes after the real ones, and watching it again doesn't forget that.
        if var flow = Flow(frames: 59.94, rate: 9) { flow.holds = 720; moving.note(channels[3], flow: flow) }
        note(3, 59.94, 8)
        XCTAssertTrue(moving.upscaled("live-4"))
        XCTAssertEqual(finder.channels(for: try game(), measured: moving).prefix(2).map(\.channel.streamID), [3, 2])

        var measured = Measured(lines: ["live-2": 2160, "live-3": 1080, "live-4": 2160])
        for i in 0..<8 { measured.note(channels[1], .coarse(), at: now + Double(i) * 60); measured.note(channels[3], .fine, at: now + Double(i) * 60) }
        XCTAssertEqual(Array(finder.channels(for: try game(), measured: measured).map(\.channel.streamID).prefix(3)), [4, 2, 3])
    }

    func testBitratesAreWeighedByCodec() throws {
        func score(_ rate: Double, _ codec: String, range: String? = nil) -> Int { Flow(frames: 59.94, rate: rate, codec: codec, range: range)?.score ?? 0 }
        // Within one codec, more data is better.
        XCTAssertGreaterThan(score(8, "h264"), score(5, "h264"))
        XCTAssertGreaterThan(score(8, "hevc"), score(5, "hevc"))
        // Across codecs a bitrate says less: 5 Mbps of HEVC holds about what 7.5 of H.264 does, and MPEG-2 needs far more.
        XCTAssertGreaterThan(score(5, "hevc"), score(6, "h264"))
        XCTAssertLessThan(score(5, "hevc"), score(8, "h264"))
        XCTAssertLessThan(score(10, "mpeg2video"), score(8, "h264"))
        XCTAssertGreaterThan(score(5, "av1"), score(5, "hevc"))
        // Smooth motion still comes before any bitrate.
        XCTAssertGreaterThan(Flow(frames: 59.94, rate: 3, codec: "h264")?.score ?? 0, Flow(frames: 29.97, rate: 20, codec: "h264")?.score ?? 0)
        // HLG is a good sign only where the TV shows it, and only with a real bitrate behind it.
        Flow.screenHDR = false
        XCTAssertEqual(score(10, "hevc", range: "HLG"), score(10, "hevc"))
        Flow.screenHDR = true
        defer { Flow.screenHDR = false }
        XCTAssertGreaterThan(score(10, "hevc", range: "HLG"), score(10, "hevc"))
        XCTAssertLessThan(score(3, "hevc", range: "HLG"), score(10, "hevc"))
        XCTAssertEqual(score(10, "hevc", range: "HDR10"), score(10, "hevc"))
        // What was saved before the codec and range were kept still reads, and ranks as it did.
        let old = Data(#"{"frames":60,"rate":8,"hevc":true,"interlaced":false}"#.utf8)
        XCTAssertEqual(try JSONDecoder().decode(Flow.self, from: old).score, 20_000 + 120)
        XCTAssertEqual(Flow(frames: 59.94, rate: 8, codec: "hevc", range: "HLG")?.words, "60 fps · 8.0 Mbps · HEVC · HLG")
    }

    func testRealAndStretched4K() {
        func channel(_ n: Int, _ title: String) -> Playable { Playable(kind: .live, streamID: n, title: title, fileExtension: "ts", group: "Ultra") }
        let one = channel(1, "ABC 4K"), plain = channel(2, "ABC FHD"), now = Date()
        var measured = Measured(lines: [one.id: 2160, plain.id: 1080])
        XCTAssertEqual(measured.label(one), "4K")
        for i in 0..<7 { measured.note(one, .coarse(), at: now + Double(i) * 10) }
        XCTAssertEqual(measured.label(one), "4K", "All of that may have been one advertisement")
        XCTAssertTrue(measured.note(one, .coarse(), at: now + 300))
        XCTAssertEqual(measured.label(one), "Upscaled")
        XCTAssertEqual(measured.rank(one), measured.rank(plain))
        XCTAssertTrue(measured.isDenied(one.id))
        measured.toggle(one)
        XCTAssertEqual(measured.label(one), "True 4K", "The viewer knows better")
        for i in 0..<20 { measured.note(one, .coarse(), at: now + 400 + Double(i) * 60) }
        XCTAssertEqual(measured.label(one), "True 4K")
        measured.toggle(one)
        XCTAssertEqual(measured.label(one), "HD")

        // 720p made into 4K counts as what it was.
        let low = channel(3, "ESPN 4K")
        measured.note(low, lines: 2160)
        for i in 0..<8 { measured.note(low, .coarse(low: 2), at: now + Double(i) * 60) }
        XCTAssertEqual(measured.label(low), "Upscaled")
        XCTAssertEqual(measured.truth(low.id), 720)
        XCTAssertFalse(measured.isChecked(low))
        XCTAssertLessThan(measured.rank(low), measured.rank(plain))

        var evidence = FineDetail.Evidence(at: now)
        for i in 0..<3 { evidence.add(.fine, at: now + Double(i)) }
        XCTAssertEqual(evidence.isReal, true)
        XCTAssertFalse(evidence.isOpen(at: now))
        XCTAssertTrue(evidence.isOpen(at: now + 40 * 86400))
        evidence.add(.coarse(), at: now + 40 * 86400)
        XCTAssertEqual(evidence.isReal, true, "Stands until the new looks say something")
        for i in 0..<6 { evidence.add(.coarse(), at: now + 40 * 86400 + 300 + Double(i)) }
        XCTAssertEqual(evidence.isReal, false)
        XCTAssertEqual(try JSONDecoder().decode(FineDetail.Evidence.self, from: JSONEncoder().encode(evidence)), evidence)
    }

    func testStretchedHD() {
        func channel(_ n: Int, _ title: String) -> Playable { Playable(kind: .live, streamID: n, title: title, fileExtension: "ts", group: "US") }
        let fake = channel(1, "ABC FHD"), real = channel(2, "ABC HD"), old = channel(3, "ABC"), now = Date()
        var measured = Measured(lines: [fake.id: 1080, real.id: 1080, old.id: 1080])
        for i in 0..<12 {
            let at = now + Double(i) * 25
            XCTAssertEqual(measured.label(fake), "1080p")
            measured.note(fake, .scored(hd: i % 3 == 0 ? -0.5 : 1.5, sd: -2), at: at)
            measured.note(real, .scored(hd: i % 4 == 0 ? 0.5 : -2, sd: -4), at: at)
            measured.note(old, .scored(hd: 3, sd: 2), at: at)
        }
        XCTAssertEqual([fake, real, old].map(measured.label), ["Upscaled", "1080p", "Upscaled"])
        XCTAssertEqual(ChannelFold.byQuality([old, fake, real], measured: measured), [real, fake, old])
        XCTAssertEqual([fake, real].map(measured.isChecked), [false, true], "A stretched one gets no head start for a game")
        XCTAssertTrue(measured.lying.isEmpty)
        measured.toggle(fake)
        XCTAssertEqual(measured.label(fake), "1080p", "The viewer knows better")
        // The provider now sends it larger, so what was known is about another picture.
        measured.note(fake, lines: 2160)
        XCTAssertEqual(measured.label(fake), "4K")
        for _ in 0..<3 { measured.note(fake, .fine, at: now + 900) }
        XCTAssertEqual(measured.label(fake), "True 4K")
    }

    func testWhatWasFoundIsKept() {
        let one = Playable(kind: .live, streamID: 7, title: "ABC 4K", fileExtension: "ts", source: "b")
        var measured = Measured()
        measured.settle(one, lines: 2160, holds: 1080)
        XCTAssertEqual(measured.label(one), "Upscaled")
        // Through the packed form, which has no looks.
        let back = Packed.unpack(Packed.pack(lines: measured.lines, found: measured.found))
        var again = Measured(lines: back.lines, found: back.found)
        XCTAssertEqual(again.lines, [one.id: 2160])
        XCTAssertEqual(again.label(one), "Upscaled")
        XCTAssertFalse(again.isOpen(one.id))
        // Sent in another size now, so that is forgotten.
        again.note(one, lines: 720)
        XCTAssertEqual(again.label(one), "720p")
        again.note(one, lines: 2160)
        XCTAssertEqual(again.label(one), "4K")
    }

    func testNamesAreCorrected() {
        func channel(_ n: Int, _ title: String) -> Playable { Playable(kind: .live, streamID: n, title: title, fileExtension: "ts") }
        let low = channel(1, "US: ABC 4K UHD"), fine = channel(2, "ABC HD"), unknown = channel(3, "ABC 4K")
        var measured = Measured()
        measured.note(low, lines: 1080)
        measured.note(fine, lines: 2160)
        XCTAssertEqual([low, fine, unknown].map(measured.name), ["US: ABC FHD", "ABC HD", "ABC 4K"])
    }

    func testDetailInAPicture() {
        // Texture as a camera sees it, at its own size and stretched to twice that.
        var state: UInt64 = 7
        func texture(_ w: Int, _ h: Int) -> [Double] {
            var all = (0..<w * h).map { _ -> Double in state = state &* 6364136223846793005 &+ 1442695040888963407; return Double((state >> 40) % 800) - 272 }
            for i in all.indices where i % w > 0 { all[i] = all[i - 1] * 0.6 + all[i] * 0.4 }
            for i in all.indices where i >= w { all[i] = all[i - w] * 0.6 + all[i] * 0.4 }
            return all
        }
        func bytes(_ all: [Double]) -> [UInt8] { all.map { UInt8(min(max($0, 0), 255)) } }
        let w = 2560, h = 256, small = texture(w / 2, h / 2)
        func between(_ v: [Double]) -> Double { (150 * (v[2] + v[3]) - 25 * (v[1] + v[4]) + 3 * (v[0] + v[5])) / 256 }
        func wide(_ x: Int, _ y: Int) -> Double {
            func at(_ i: Int) -> Double { small[min(max(y, 0), h / 2 - 1) * (w / 2) + min(max(i, 0), w / 2 - 1)] }
            let i = x / 2
            return x % 2 == 0 ? at(i) : between((-2...3).map { at(i + $0) })
        }
        let fine = bytes(texture(w, h))
        let soft = bytes((0..<w * h).map { i in
            let x = i % w, y = i / w, j = y / 2
            return y % 2 == 0 ? wide(x, j) : between((-2...3).map { wide(x, j + $0) })
        })
        XCTAssertEqual(FineDetail.look(.init(width: w, height: h, luma: fine)), .fine)
        XCTAssertNil(FineDetail.look(.init(width: w, height: h, luma: [UInt8](repeating: 90, count: w * h))))
        guard case .coarse? = FineDetail.look(.init(width: w, height: h, luma: soft)) else { return XCTFail("Stretched, yet not noticed") }
        let sketch = FineDetail.sketch(.init(width: w, height: h, luma: fine))
        XCTAssertEqual(sketch.count, 144)
        XCTAssertFalse(FineDetail.isNew(sketch, after: sketch))
        XCTAssertTrue(FineDetail.isNew(sketch.map { $0 + 5 }, after: sketch))
    }

    func testLocalStationsAndExactNetworks() {
        let fox = Game(league: League.all[0], eventID: "1", title: "", start: Date(), state: .live, status: "", away: nil, home: nil, networks: ["FOX", "ESPN"], venue: nil, note: nil)
        let names = ["US: FOX 5 New York", "FOX News", "US: ESPN2", "ESPN FHD", "Foxtrot"]
        let channels = names.enumerated().map { Playable(kind: .live, streamID: $0.offset, title: $0.element, fileExtension: "ts") }
        let found = GameFinder(channels: channels, guide: nil).channels(for: fox).map(\.channel.title)
        XCTAssertEqual(Set(found), ["US: FOX 5 New York", "ESPN FHD"])
    }

    func testTheRestOfAName() {
        func rest(_ name: String, _ short: String) -> String? { Team(league: "x", teamID: "1", name: name, short: short).rest }
        let norfolk = Team(league: "x", teamID: "1", name: "Norfolk State Spartans", short: "Norfolk St", others: ["Norfolk State", "Spartans", "Norfolk St"])
        XCTAssertEqual([norfolk.headline, norfolk.rest], ["Norfolk State", "Spartans"])
        XCTAssertEqual(rest("Tennessee Volunteers", "Tennessee"), "Volunteers")
        XCTAssertEqual(rest("Cincinnati Bengals", "Bengals"), "Cincinnati")
        XCTAssertEqual(rest("Norfolk State Spartans", "Norfolk St"), "Norfolk State Spartans")
        XCTAssertNil(rest("Arsenal", "Arsenal"))
    }

    func testNetworkInTheList() {
        let now = Date(timeIntervalSince1970: 1_798_400_000)
        func game(_ networks: [String], days: Double = 4, _ state: Game.State = .upcoming) -> Game {
            func side(_ name: String) -> Side { Side(team: Team(league: "football/nfl", teamID: name, name: name, short: name), score: nil, record: nil, winner: false, periods: []) }
            return Game(league: League.all[0], eventID: "1", title: "", start: now.addingTimeInterval(days * 86400), state: state, status: "", away: side("Ravens"), home: side("Bengals"),
                        networks: networks, venue: nil, note: nil)
        }
        func look(_ game: Game, _ names: String...) -> (first: String?, place: WhereToWatch?) {
            let list = names.enumerated().map { Playable(kind: .live, streamID: $0.offset, title: $0.element, fileExtension: "ts") }
            let found = GameFinder(channels: list, guide: nil).channels(for: game)
            return (found.first?.channel.title, WhereToWatch.of(game, matches: found, searched: true, now: now))
        }
        // The guide doesn't reach that far yet, but the network is in the list, whatever it is called there.
        for name in ["US: ESPN HD", "USA ESPN FHD", "ESPN (US)", "US | ESPN ᴴᴰ"] {
            XCTAssertEqual(look(game(["ESPN"]), "ESPN2", "US: ESPN News", name).first, name)
            XCTAssertEqual(look(game(["ESPN"]), name).place, WhereToWatch(text: "ESPN", have: true))
        }
        XCTAssertEqual(look(game(["ESPN"]), "AU: ESPN 4K", "US: ESPN HD").first, "US: ESPN HD")
        XCTAssertEqual(look(game(["Prime Video"]), "US: Amazon Prime Video 02").place, WhereToWatch(text: "Prime Video", have: true))
        XCTAssertEqual(look(game(["Prime Video"]), "US: ESPN", "Prime Video Movies").place, WhereToWatch(text: "Prime Video · not in your playlist", have: false))
        // ESPN+ is not ESPN.
        XCTAssertNil(look(game(["ESPN+"]), "US: ESPN HD").first)
        XCTAssertEqual(look(game([]), "US: ESPN HD").place, WhereToWatch(text: "No channel announced yet", have: false))
        // One that names the game: behind the network days ahead, before it on the day.
        let abroad = "CA (TSN+ 045) | NFL: Ravens vs Bengals"
        XCTAssertEqual(look(game(["ESPN"]), abroad, "US: ESPN").place, WhereToWatch(text: "ESPN", have: true))
        XCTAssertEqual(look(game(["ESPN"], days: 0.1), abroad, "US: ESPN").place, WhereToWatch(text: "TSN+ 045", have: true))
        XCTAssertEqual(look(game([]), abroad).place, WhereToWatch(text: "TSN+ 045", have: true))
        XCTAssertEqual(WhereToWatch.of(game(["ESPN"], days: -1, .final), matches: [], searched: true, now: now), WhereToWatch(text: "ESPN", have: false))
        XCTAssertEqual(["US: ESPN FHD", "NFL 05 | Ravens @ Bengals", "WCPO 9", "NBA 4: Boston"].map(GameFinder.short), ["ESPN FHD", "NFL 05 | Ravens @ Bengals", "WCPO 9", "NBA 4: Boston"])
    }

    func testServicesByAnyName() {
        func game(_ network: String) -> Game {
            Game(league: League.all[0], eventID: "1", title: "", start: Date().addingTimeInterval(4 * 86400), state: .upcoming, status: "", away: nil, home: nil, networks: [network], venue: nil, note: nil)
        }
        func feed(_ network: String, _ title: String) -> String? {
            GameFinder(channels: [Playable(kind: .live, streamID: 1, title: title, fileExtension: "ts")], guide: nil).feed(for: game(network))
        }
        for title in ["US (SEC+ 012) | No event", "SECN+ 04", "US: SEC Network Plus 3 HD", "SEC NETWORK+ 01: Kentucky at Florida", "USA | SEC PLUS 12", "US (ESPN+ 045) | Hockey", "ESPN Plus 7", "SEC Network Extra"] {
            XCTAssertEqual(feed("SECN+", title), "SEC Network+", title)
        }
        for title in ["US: SEC Network HD", "US: ESPN 2", "CA (TSN+ 045) | Hockey", "ESPN"] { XCTAssertNil(feed("SEC Network+", title), title) }
        XCTAssertEqual(feed("Prime Video", "US (Prime 03) | NFL"), "Prime Video")
        XCTAssertEqual(feed("ACCNX", "ACC Extra 2"), "ACC Network Extra")
        XCTAssertNil(feed("ESPN", "ESPN+ 02"))
        XCTAssertEqual(WhereToWatch.of(game("SECN+"), matches: [], searched: true, feed: "SEC Network+"), WhereToWatch(text: "SEC Network+", have: true))
    }

    func testNamesOfNetworks() {
        XCTAssertEqual(GameFinder.fullName("USA Net"), "USA Network")
        XCTAssertEqual(GameFinder.fullName("Tele"), "Telemundo")
        XCTAssertEqual(GameFinder.fullName("ESPN"), "ESPN")
    }

    func testSameCitiesInTwoSports() throws {
        func side(_ league: League, _ city: String, _ nick: String) -> Side {
            Side(team: Team(league: league.path, teamID: nick, name: "\(city) \(nick)", short: nick, others: [city, nick]), score: nil, record: nil, winner: false, periods: [])
        }
        func match(_ path: String, _ away: (String, String), _ home: (String, String)) throws -> Game {
            let league = try XCTUnwrap(League.at(path))
            return Game(league: league, eventID: path, title: "", start: Date(), state: .live, status: "", away: side(league, away.0, away.1), home: side(league, home.0, home.1),
                        networks: [], venue: nil, note: nil)
        }
        let games = [try match("basketball/nba", ("Boston", "Celtics"), ("New York", "Knicks")), try match("hockey/nhl", ("Boston", "Bruins"), ("New York", "Rangers")),
                     try match("soccer/eng.1", ("Leeds United", "Leeds"), ("Manchester United", "Man United"))]
        func channels(_ names: String...) -> [[String]] {
            let list = names.enumerated().map { Playable(kind: .live, streamID: $0.offset, title: $0.element, fileExtension: "ts") }
            let finder = GameFinder(channels: list, guide: nil)
            return games.map { finder.channels(for: $0).filter { $0.certainty == .showing }.map(\.channel.title) }
        }
        let found = channels("NHL 1: Boston Bruins at New York Rangers", "NBA 4: Boston vs New York", "Celtics @ New York", "Soccer: Leeds v Man Utd")
        XCTAssertEqual(Set(found[0]), ["NBA 4: Boston vs New York", "Celtics @ New York"])
        XCTAssertEqual(found[1], ["NHL 1: Boston Bruins at New York Rangers"])
        XCTAssertEqual(found[2], ["Soccer: Leeds v Man Utd"])
    }

    func testChoices() throws {
        var c = SportsChoices()
        let t = Team(league: "football/nfl", teamID: "4", name: "Cincinnati Bengals", short: "Bengals")
        c.toggle(t); c.toggle(league: "hockey/nhl")
        XCTAssertEqual(c.needed.map(\.name), ["NFL", "NHL"])
        XCTAssertEqual(try JSONDecoder().decode(SportsChoices.self, from: JSONEncoder().encode(c)), c)
        c.toggle(t)
        XCTAssertFalse(c.follows(t))

        // The usual leagues are on, the rest wait.
        let nfl = try XCTUnwrap(League.at("football/nfl")), atp = try XCTUnwrap(League.at("tennis/atp"))
        XCTAssertEqual(c.shown, League.usual)
        XCTAssertFalse(c.shows(atp))
        c.show(true, [atp]); c.show(false, [nfl])
        XCTAssertTrue(c.shows(atp)); XCTAssertFalse(c.shows(nfl))
        XCTAssertEqual(try JSONDecoder().decode(SportsChoices.self, from: JSONEncoder().encode(c)), c)
        c.show(false, League.all)
        XCTAssertTrue(c.shown.isEmpty)
        c.show(true, League.all)
        XCTAssertEqual(c.shown.count, League.all.count)
        c.showUsual()
        XCTAssertEqual(c.shown, League.usual)
        // Saved by a version that knew no such switches.
        let old: SportsChoices = try decode(#"{"teams":[{"league":"football/nfl","teamID":"4","name":"Cincinnati Bengals","short":"Bengals","others":[]}],"leagues":["hockey/nhl"],"hideScores":true}"#)
        XCTAssertTrue(old.follows(t)); XCTAssertTrue(old.hideScores)
        XCTAssertEqual(old.shown, League.usual)
    }

    func testLibrary() {
        var lib = Library()
        let film = Playable(kind: .movie, streamID: 1, title: "F", fileExtension: "mkv")
        lib.progress(film, seconds: 30, duration: 1000); XCTAssertNil(lib.resumeSeconds(film))
        lib.progress(film, seconds: 500, duration: 1000); XCTAssertEqual(lib.resumeSeconds(film), 500)
        lib.progress(film, seconds: 990, duration: 1000); XCTAssertNil(lib.resumeSeconds(film))
        lib.toggleFavourite(film); XCTAssertTrue(lib.isFavourite(film))
        lib.toggleFavourite(film); XCTAssertFalse(lib.isFavourite(film))
        lib.setHidden(true, .live, groups: ["1", "2"])
        lib.setHidden(false, .live, groups: ["2"])
        XCTAssertTrue(lib.isHidden(.live, group: "1"))
        XCTAssertFalse(lib.isHidden(.live, group: "2") || lib.isHidden(.movies, group: "1") || lib.isHidden(.live, group: nil))
        lib.setHidden(true, channel: film); XCTAssertTrue(lib.isHidden(channel: film))
        lib.setHidden(false, channel: film); XCTAssertFalse(lib.isHidden(channel: film))
        XCTAssertEqual(try? JSONDecoder().decode(Library.self, from: JSONEncoder().encode(lib)), lib)
        XCTAssertEqual(try? JSONDecoder().decode(Library.self, from: Data("{}".utf8)), Library())
        // One entry that can't be read doesn't cost the others.
        lib.toggleFavourite(film)
        if let whole = try? JSONEncoder().encode(lib), var parts = (try? JSONSerialization.jsonObject(with: whole)) as? [String: Any], let list = parts["favourites"] as? [Any] {
            parts["favourites"] = [["kind": "hologram"]] + list
            XCTAssertEqual((try? JSONSerialization.data(withJSONObject: parts)).flatMap { try? JSONDecoder().decode(Library.self, from: $0) }?.favourites, [film])
        } else { XCTFail("No library to read") }
        XCTAssertEqual(Clock.text(3725), "1:02:05")
        XCTAssertEqual((1...6).map(Reconnect.delay), [1, 2, 4, 8, 8, 8])
    }

    func testADeadChannelLeavesTheRecentOnes() {
        func channel(_ id: Int) -> Playable { Playable(kind: .live, streamID: id, title: "C\(id)", fileExtension: "ts") }
        var lib = Library()
        for id in 1...3 { lib.watched(channel: channel(id)) }
        lib.unwatched(channel: channel(3))
        XCTAssertEqual(lib.recentChannels.map(\.streamID), [2, 1])
        lib.unwatched(channel: channel(9))
        XCTAssertEqual(lib.recentChannels.count, 2)
    }

    func testArtGlow() {
        func picture(_ colour: (Int, Int) -> (UInt8, UInt8, UInt8)) -> [UInt8] {
            (0..<256).flatMap { i -> [UInt8] in let c = colour(i % 16, i / 16); return [c.0, c.1, c.2, 255] }
        }
        // A big white sun over a purple sky on the left, green on the right: the white leaves no trace.
        let picks = ArtGlow.pick(picture { x, y in y > 3 && y < 12 ? (240, 240, 240) : x < 8 ? (110, 50, 190) : (40, 160, 70) })
        let left = picks[0]!, right = picks[1]!
        XCTAssertTrue(left.blue > left.red && left.red > left.green)
        XCTAssertTrue(right.green > right.red && right.green > right.blue)
        for c in [left, right] { XCTAssertLessThanOrEqual(0.3 * c.red + 0.59 * c.green + 0.11 * c.blue, 0.281) }
        XCTAssertGreaterThan(left.blue - left.green, 0.25)
        // Black and white art has no colour to give, nor does an empty picture.
        XCTAssertTrue(ArtGlow.pick(picture { x, _ in x % 2 == 0 ? (255, 255, 255) : (0, 0, 0) }).allSatisfy { $0 == nil })
        XCTAssertTrue(ArtGlow.pick([]).allSatisfy { $0 == nil })
    }

    func testRefresh() {
        let opened = Date(timeIntervalSince1970: 1_800_000_000)
        func at(_ hours: Double) -> Date { opened.addingTimeInterval(hours * 3600) }
        for one in Refresh.allCases { XCTAssertTrue(one.isDue(nil, opened: opened, now: at(0)), "Nothing there yet: \(one)") }
        XCTAssertTrue(Refresh.opening.isDue(at(-1), opened: opened, now: at(0)))
        XCTAssertFalse(Refresh.opening.isDue(at(-0.1), opened: opened, now: at(0)), "Only gone for a moment")
        XCTAssertFalse(Refresh.opening.isDue(at(-0.1), opened: opened, now: at(3)), "And not later on either")
        XCTAssertFalse(Refresh.opening.isDue(at(0.01), opened: opened, now: at(23)))
        XCTAssertTrue(Refresh.opening.isDue(at(0.01), opened: opened, now: at(24.1)), "Left open for days")
        XCTAssertFalse(Refresh.halfDay.isDue(at(-11), opened: opened, now: at(0)))
        XCTAssertTrue(Refresh.halfDay.isDue(at(-12), opened: opened, now: at(0)))
        XCTAssertTrue(Refresh.fourHours.isDue(at(5), opened: opened, now: at(0)), "The clock was wrong")
        XCTAssertFalse(Refresh.never.isDue(at(-500), opened: opened, now: at(0)))
        XCTAssertFalse(Refresh.isResting(nil, opened: opened, now: at(0)))
        XCTAssertTrue(Refresh.isResting(at(0.1), opened: opened, now: at(1)))
        XCTAssertFalse(Refresh.isResting(at(0.1), opened: opened, now: at(1.2)))
        XCTAssertFalse(Refresh.isResting(at(-0.5), opened: opened, now: at(0)), "Thor was opened again since")
    }

    func testGuideSpan() throws {
        XCTAssertEqual(GuideSpan.pasts.map(GuideSpan.name), ["None", "½ day", "1 day", "2 days", "3 days"])
        XCTAssertEqual(GuideSpan.aheads.map(GuideSpan.name), ["½ day", "1 day", "1½ days", "2 days", "3 days"])
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        XCTAssertEqual(GuideSpan(past: 0, ahead: 36).window(now).lowerBound, now.addingTimeInterval(-7200))
        XCTAssertEqual(GuideSpan(past: 24, ahead: 36).window(now).lowerBound, now.addingTimeInterval(-86_400))
        let old: Preferences = try decode(#"{"guideShift":2,"remindEarly":5}"#)
        XCTAssertEqual(old.guideSpan, GuideSpan(past: 0, ahead: 36))
        XCTAssertEqual(old.guideRefresh, .halfDay)
        XCTAssertEqual(old.listRefresh, .opening)
        XCTAssertEqual(old.remindLead, 5)
        var new = old
        new.guidePast = 24; new.guideAhead = 72; new.remindSwitch = true
        XCTAssertEqual(try JSONDecoder().decode(Preferences.self, from: JSONEncoder().encode(new)), new)
        XCTAssertEqual(new.remindLead, 0, "Not before it starts")
        XCTAssertTrue(SettingsIndex.find("epg").contains { $0.title == "Update" })
    }

    func testMoviesAndSeriesStartHidden() throws {
        // Settings saved before the switches existed keep their values and leave both off.
        let old: Preferences = try decode(#"{"buffer":"long","guideShift":2}"#)
        XCTAssertFalse(old.movies || old.series)
        XCTAssertEqual(old.guideShift, 2)
        var on = old
        on.movies = true
        let back = try JSONDecoder().decode(Preferences.self, from: JSONEncoder().encode(on))
        XCTAssertTrue(back.movies && !back.series)
    }

    private func channel(_ id: Int, _ title: String, _ guide: String? = nil) -> Playable {
        Playable(kind: .live, streamID: id, title: title, subtitle: nil, art: nil, fileExtension: "ts", rating: nil, guideID: guide, group: "1")
    }

    func testOwnOrder() {
        var lib = Library()
        let groups = ["1", "2", "3", "4"].map { Category(id: $0, name: $0) }
        lib.arrange(.live, groups: ["3", "1", "2", "4"], original: groups.map(\.id))
        XCTAssertEqual(lib.arranged(.live, groups).map(\.id), ["3", "1", "2", "4"])
        XCTAssertEqual(lib.groupOrder["live"], ["3", "1", "2"])
        // A group the provider adds later still shows up; one it drops leaves no hole.
        XCTAssertEqual(lib.arranged(.live, [Category(id: "9", name: "New")] + groups.dropLast()).map(\.id), ["3", "1", "2", "9"])
        XCTAssertEqual(lib.arranged(.movies, groups), groups)
        lib.arrange(.live, groups: groups.map(\.id), original: groups.map(\.id))
        XCTAssertNil(lib.groupOrder["live"])

        let list = (1...4).map { channel($0, "C\($0)") }
        lib.arrange(channels: ["live-4", "live-1", "live-2", "live-3"], in: "1", original: list.map(\.id))
        XCTAssertEqual(lib.arranged(channels: list, in: "1").map(\.streamID), [4, 1, 2, 3])
        let film = Playable(kind: .movie, streamID: 8, title: "F", fileExtension: "mp4")
        for item in [list[0], film, list[1], list[2]] { lib.toggleFavourite(item) }
        lib.arrange(favouriteChannels: ["live-3", "live-1", "live-2"])
        XCTAssertEqual(lib.favourites.map(\.id), ["live-3", "movie-8", "live-1", "live-2"])
    }

    func testArranging() {
        var list = Arranging(["a", "b", "c", "d", "e"])
        // Nothing moves until something is picked up.
        list.carry(to: 3)
        XCTAssertFalse(list.changed)
        list.pick(1)
        list.carry(to: 2)
        list.carry(to: 4)
        XCTAssertEqual(list.rows, ["a", "c", "d", "e", "b"])
        XCTAssertEqual(list.held, 4)
        XCTAssertEqual(list.putBack(), 1)
        XCTAssertEqual(list.rows, ["a", "b", "c", "d", "e"])
        XCTAssertNil(list.held)
        XCTAssertNil(list.putBack())
        // The highlight moves on alone after a drop.
        list.pick(4)
        list.carry(to: 0)
        list.drop()
        list.carry(to: 3)
        XCTAssertEqual(list.rows, ["e", "a", "b", "c", "d"])
        XCTAssertTrue(list.changed)

        // Sent to the top one after another, they stay in that order.
        var quick = Arranging(["a", "b", "c", "d", "e"])
        quick.send(3)
        quick.send(4)
        quick.send(2)
        XCTAssertEqual(quick.rows, ["d", "e", "a", "b", "c"])
        quick.move(0, to: 9)
        quick.pick(7)
        XCTAssertNil(quick.held)
    }

    func testTracksKeptForAShow() {
        let sounds: [(id: Int32, name: String)] = [(1, "English · AAC 2.0"), (2, "Japanese · AAC 2.0"), (3, "Japanese · AC3 5.1")]
        XCTAssertEqual(TrackChoice.again("Japanese · AAC 2.0", sounds), 2)
        XCTAssertEqual(TrackChoice.again("Japanese · Opus 5.1", sounds), 3)
        XCTAssertNil(TrackChoice.again("German · AAC 2.0", sounds))
        XCTAssertEqual(TrackChoice.again("", [(-1, "Off"), (4, "English")]), -1)
    }

    func testGuideSearch() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        func stamp(_ minutes: Double) -> String {
            let f = DateFormatter()
            f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = TimeZone(identifier: "UTC"); f.dateFormat = "yyyyMMddHHmmss"
            return f.string(from: now.addingTimeInterval(minutes * 60)) + " +0000"
        }
        func show(_ id: String, _ from: Double, _ to: Double, _ title: String) -> String {
            "<programme start=\"\(stamp(from))\" stop=\"\(stamp(to))\" channel=\"\(id)\"><title>\(title)</title></programme>"
        }
        let xml = "<tv><channel id=\"espn.us\"><display-name>ESPN</display-name></channel>"
            + show("espn.us", -30, 30, "NFL Live") + show("espn.us", 30, 90, "Pokémon Tour") + show("espn.us", -90, -30, "NFL Rewind")
            + show("cnn.us", 60, 120, "The NFL Report") + "</tv>"
        let guide = GuideFile(data: Data(xml.utf8), window: now.addingTimeInterval(-7200)...now.addingTimeInterval(86400))
        let list = [channel(1, "US: ESPN 2 HD"), channel(2, "US: ESPN HD", "ESPN.us"), channel(3, "US: ESPN 4K"), channel(4, "CNN", "cnn.us")]
        let search = GuideSearch(channels: list, guides: [guide])
        XCTAssertEqual(search.find("espn", now: now).channels.map(\.streamID), [2, 3, 1])
        XCTAssertEqual(search.find("espn", now: now, only: { $0.streamID != 2 }).channels.map(\.streamID), [3, 1])
        let nfl = search.find("nfl", now: now)
        XCTAssertEqual(nfl.now.map(\.programme.title), ["NFL Live"])
        XCTAssertEqual(nfl.now.first?.channel.streamID, 3, "The sharpest copy")
        XCTAssertEqual(nfl.later.map(\.programme.title), ["The NFL Report"])
        XCTAssertEqual(search.find("nfl", now: now, favourites: ["live-2"]).now.first?.channel.streamID, 2)
        XCTAssertEqual(search.find("pokemon tour", now: now).later.count, 1)
        XCTAssertEqual(search.find("nfl live", now: now, shift: 1).later.first?.programme.start, now.addingTimeInterval(1800))
        XCTAssertTrue(search.find("zzz", now: now).isEmpty)
        XCTAssertTrue(search.find(" ", now: now).isEmpty)
    }

    func testRaisedTags() {
        XCTAssertEqual(Programme.untag("Bengals at Colts \u{1D38}\u{1DA6}\u{1D5B}\u{1D49}").0, "Bengals at Colts")
        XCTAssertEqual(Programme.untag("Bengals at Colts \u{1D38}\u{1DA6}\u{1D5B}\u{1D49}").1, "LIVE")
        XCTAssertEqual(Programme.untag("Chicago Fire \u{1D3A}\u{1D49}\u{02B7}").1, "NEW")
        for plain in ["Something New", "Pokémon", "Élite", "New", "SNL Live", "ニュース", "Tokyo ニュース"] {
            XCTAssertEqual(Programme.untag(plain).0, plain); XCTAssertNil(Programme.untag(plain).1)
        }
        let p = Programme(title: "Game \u{1D38}\u{2071}\u{1D5B}\u{1D49}", summary: nil, start: Date(), end: Date().addingTimeInterval(60))
        XCTAssertEqual(p.shifted(hours: 1).tag, "LIVE")
        XCTAssertEqual(Programme.tidy([p]).first?.tag, "LIVE")
        XCTAssertNil(p.badge)
        XCTAssertEqual(Programme(title: "Chicago Fire", summary: nil, start: p.start, end: p.end, tag: "NEW").badge, "NEW")
    }

    func testUnusedMainGoesOnceSomeoneElseIsThere() {
        var home = Household()
        XCTAssertFalse(home.dropUnusedMain(blank: { true }), "alone, Main stays")
        let kaden = home.add(name: "Kaden")!
        home.activate(kaden.id)
        XCTAssertFalse(home.dropUnusedMain(blank: { false }), "Main with favorites stays")
        XCTAssertTrue(home.dropUnusedMain(blank: { true }))
        XCTAssertEqual(home.profiles.map(\.name), ["Kaden"])
        XCTAssertEqual(home.active.name, "Kaden")
    }

    func testHousehold() throws {
        var home = Household()
        XCTAssertEqual(home.active.id, "main")
        let kid = home.add(name: "  Little   One ", kids: true, id: "k")
        XCTAssertEqual(kid?.name, "Little One")
        XCTAssertNil(home.add(name: "   "))
        home.activate("k"); home.activate("nobody")
        XCTAssertEqual(home.activeID, "k")
        XCTAssertFalse(home.remove("main"), "Only a kids profile would be left")
        home.edit("main") { $0.kids = true; $0.name = "" }
        XCTAssertFalse(home.profiles[0].kids)
        XCTAssertEqual(home.profiles[0].name, "Main")
        home.setPin("1234"); XCTAssertEqual(home.pin, "1234")
        for bad in ["12", "12345", "12a4", ""] { home.setPin(bad); XCTAssertNil(home.pin) }
        home.setPin("0007")
        let back = try JSONDecoder().decode(Household.self, from: JSONEncoder().encode(home))
        XCTAssertEqual(back, home)
        XCTAssertTrue(home.remove("k"))
        XCTAssertEqual(home.activeID, "main")
        for i in 0..<9 { home.add(name: "P\(i)") }
        XCTAssertEqual(home.profiles.count, Household.most)
        XCTAssertEqual(try (decode("{}") as Household).profiles.count, 1)
        XCTAssertTrue(Household.looksForKids("US | KIDS & Family") && Household.looksForKids("Cartoons") && !Household.looksForKids("UK | Kidderminster"))
    }

    func testKidsSeeOnlyWhatWasPicked() {
        var lib = Library()
        lib.allowOnly(live: ["7"])
        XCTAssertFalse(lib.isHidden(.live, group: "7"))
        XCTAssertTrue(lib.isHidden(.live, group: "8") && lib.isHidden(.live, group: nil) && lib.isHidden(.movies, group: "7"))
        lib.setHidden(false, .live, groups: ["8"]); lib.setHidden(true, .live, groups: ["7"])
        XCTAssertTrue(lib.isHidden(.live, group: "7") && !lib.isHidden(.live, group: "8") && lib.hidesGroups)
        lib.allowOnly(live: nil)
        XCTAssertFalse(lib.isHidden(.live, group: "7") || lib.hidesGroups)
    }

    func testMovingPhotoPlan() {
        XCTAssertEqual(MovingPhoto.plan(delays: [0.1]).frames, [0])
        XCTAssertEqual(MovingPhoto.plan(delays: []).frames, [0])
        let even = MovingPhoto.plan(delays: Array(repeating: 0.1, count: 10))
        XCTAssertEqual(Double(even.frames.count) * even.step, 1, accuracy: 0.001)
        XCTAssertEqual(Set(even.frames).count, 10)
        XCTAssertEqual(even.frames, even.frames.sorted())
        let long = MovingPhoto.plan(delays: Array(repeating: 0.04, count: 900))
        XCTAssertEqual(long.frames.count, 96)
        XCTAssertEqual(long.step * 96, 8, accuracy: 0.001)
        XCTAssertLessThan(long.frames.max()!, 201)
        // Zero delays play at a tenth of a second.
        XCTAssertEqual(MovingPhoto.plan(delays: [0, 0, 0]).step * Double(MovingPhoto.plan(delays: [0, 0, 0]).frames.count), 0.3, accuracy: 0.001)
    }

    func testWebInbox() {
        var box = WebInbox()
        let raw = Data("POST /abc/photo/x%20y?id=1&name=A%26B HTTP/1.1\r\nHost: tv\r\nContent-Type: image/GIF\r\ncontent-length: 5\r\n\r\nhello".utf8)
        // However it is cut up, the request comes out whole, and only at the end.
        for byte in raw.dropLast() { XCTAssertEqual(box.add(Data([byte])), .waiting) }
        guard case .ready(let request) = box.add(raw.suffix(1)) else { return XCTFail() }
        XCTAssertEqual(request.method, "POST")
        XCTAssertEqual(request.parts, ["abc", "photo", "x y"])
        XCTAssertEqual(request.query, ["id": "1", "name": "A&B"])
        XCTAssertEqual(request.type, "image/gif")
        XCTAssertEqual(request.body, Data("hello".utf8))
        // A GIF of 26 MB, in pieces the size a network brings.
        var large = WebInbox(), whole = false
        let piece = Data(repeating: 7, count: 16_000), pieces = 1640
        XCTAssertEqual(large.add(Data("POST /abc/photo?id=1 HTTP/1.1\r\nContent-Length: \(piece.count * pieces)\r\n\r\n".utf8)), .waiting)
        for i in 1...pieces {
            if case .ready(let request) = large.add(piece) { whole = i == pieces && request.body.count == piece.count * pieces }
        }
        XCTAssertTrue(whole)
        func one(_ text: String) -> WebInbox.Progress { var b = WebInbox(); return b.add(Data(text.utf8)) }
        XCTAssertEqual(one("POST /a HTTP/1.1\r\nContent-Length: 99999999\r\n\r\n"), .refused(413))
        XCTAssertEqual(one("POST /a HTTP/1.1\r\nContent-Length: -5\r\n\r\n"), .refused(400))
        XCTAssertEqual(one("POST /a HTTP/1.1\r\nTransfer-Encoding: chunked\r\n\r\n"), .refused(411))
        XCTAssertEqual(one("nonsense\r\n\r\n"), .refused(400))
        XCTAssertEqual(one(String(repeating: "x", count: 20_000)), .refused(431))
        XCTAssertTrue(String(decoding: WebReply.problem("No").bytes, as: UTF8.self).hasSuffix("\r\n\r\n{\"error\":\"No\"}"))
    }

    func testPlayerSettings() throws {
        let p: PlayerSettings = try decode(#"{"shape":"fill","look":"from the future"}"#)
        XCTAssertEqual(p.shape, .fill)
        XCTAssertEqual(p.look, .standard)
        XCTAssertEqual(PlayerSettings.Shape.classic.next, .original)
        XCTAssertTrue(PlayerSettings.Tone.allCases.allSatisfy { ($0.bands?.count ?? 10) == 10 })
        let old: PlayerSettings = try decode(#"{"tone":"voices"}"#)
        XCTAssertEqual(old.tone, .normal)
        XCTAssertEqual(old.voices, .medium)
        XCTAssertEqual(old.bands?.count, 10)
        XCTAssertNil(PlayerSettings().bands)
        XCTAssertFalse(PlayerSettings().isTuned)
        XCTAssertEqual(PlayerSettings().tuning.contrast, 1)
        var new = old
        new.leveling = .night; new.surround = true; new.soundDelay = -150; new.brightness = 1; new.contrast = -2; new.color = 2; new.upscale = .strong; new.fullLayer = true; new.lossless = true; new.speakers = .l514; new.passthrough = true
        new.textLanguage = .spanish; new.textStyle = .boldYellow;
        XCTAssertEqual(try JSONDecoder().decode(PlayerSettings.self, from: JSONEncoder().encode(new)), new)
        XCTAssertTrue(new.isTuned)
        var louder = PlayerSettings()
        XCTAssertFalse(louder.wantsVLC)
        louder.loudness = .louder
        XCTAssertFalse(louder.wantsVLC)
        louder.brightness = 1
        XCTAssertTrue(louder.wantsVLC)
        louder.passthrough = true
        XCTAssertFalse(louder.wantsVLC)
        new.resetPicture()
        XCTAssertFalse(new.isTuned)
        XCTAssertEqual((0..<5).reduce(into: [0]) { list, _ in list.append(PlayerSettings.after(list.last!)) }, [0, 1, 2, -2, -1, 0])
        XCTAssertEqual(PlayerSettings.delay(after: 0), 50)
        XCTAssertEqual(PlayerSettings.delay(before: -400), -400)
        XCTAssertEqual(PlayerSettings.delay(-150), "150 ms earlier")
        XCTAssertEqual(StreamFacts.codec(0x34363268), "H.264")
        XCTAssertEqual(StreamFacts.codec(0x20323561), "Dolby Digital")
        XCTAssertEqual(StreamFacts.rate(bytes: 1_000_000, over: 2), "4.0 Mbps")
    }

    func testSurround() {
        typealias T = Surround.Track
        let stereo = T(id: 1, language: "eng", channels: 2), wide = T(id: 2, language: "eng", channels: 6), foreign = T(id: 3, language: "spa", channels: 8)
        XCTAssertEqual(Surround.better(than: 1, in: [stereo, foreign, wide, T(id: 4, language: "eng", channels: 6)]), 2)
        XCTAssertNil(Surround.better(than: 1, in: [stereo, foreign]), "Not in another language")
        XCTAssertNil(Surround.better(than: 2, in: [stereo, wide]), "Already there")
        XCTAssertNil(Surround.better(than: nil, in: [stereo, wide]))
    }

    func testAgent() throws {
        XCTAssertEqual(Agent.clean(" My\r\nX-Evil: 1 Player\u{e9} "), "MyX-Evil: 1 Player")
        XCTAssertEqual(Agent.name("something"), "My own")
        defer { Agent.use("") }
        Agent.use("VLC")
        XCTAssertEqual(Agent.current, "VLC")
        Agent.use(" ")
        XCTAssertEqual(Agent.current, Agent.standard)
        var prefs = Preferences()
        prefs.askPause = true; prefs.agent = "VLC"; prefs.previewWait = 20
        XCTAssertEqual(try JSONDecoder().decode(Preferences.self, from: JSONEncoder().encode(prefs)), prefs)
    }

    func testMultiviewLayoutsFit() {
        for count in 1...4 {
            for big in [false, true] {
                let boxes = MultiLayout.boxes(count, big: big)
                XCTAssertEqual(boxes.count, count)
                for (i, a) in boxes.enumerated() {
                    XCTAssertTrue(a.x >= -0.01 && a.y >= -0.01 && a.x + a.width <= 1920.01 && a.y + a.height <= 1080.01, "\(count) \(big) \(a)")
                    for b in boxes[(i + 1)...] {
                        XCTAssertTrue(a.x + a.width <= b.x || b.x + b.width <= a.x || a.y + a.height <= b.y || b.y + b.height <= a.y, "Overlap in \(count) \(big)")
                    }
                }
            }
        }
    }

    func testShortGuideGapsJoinTheNextProgramme() {
        let from = Date(timeIntervalSince1970: 1_800_000_000)
        func at(_ minutes: Double) -> Date { from.addingTimeInterval(minutes * 60) }
        let list = [Programme(title: "A", summary: nil, start: at(2), end: at(28)), Programme(title: "B", summary: nil, start: at(28), end: at(60)),
                    Programme(title: "C", summary: nil, start: at(90), end: at(200))]
        let cells = GuideCell.row(list, from: from, to: at(150))
        XCTAssertEqual(cells.map { $0.programme?.title }, ["A", "B", nil, "C"])
        XCTAssertEqual(cells.first?.start, from)
        XCTAssertEqual(cells.last?.end, at(150))
        for (a, b) in zip(cells, cells.dropFirst()) { XCTAssertEqual(a.end, b.start) }
    }

    func testReminders() throws {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        func at(_ minutes: Double) -> Date { start.addingTimeInterval(minutes * 60) }
        let channel = Playable(kind: .live, streamID: 7, title: "ESPN HD", art: nil, fileExtension: "", rating: nil)
        let show = Reminder(Programme(title: "Late Game", summary: nil, start: start, end: at(60)), on: channel)
        let later = Reminder(Programme(title: "News", summary: nil, start: at(60), end: at(90)), on: channel)
        var lib = Library()
        lib.toggle(later); lib.toggle(show)
        XCTAssertEqual(lib.reminders.map(\.title), ["Late Game", "News"])
        XCTAssertTrue(lib.reminds(Reminder.id(channel, start)))
        let saved = try JSONDecoder().decode(Library.self, from: JSONEncoder().encode(lib))
        XCTAssertEqual(saved, lib)
        XCTAssertNil(lib.takeDue(at: at(-6), early: 5))
        XCTAssertEqual(lib.takeDue(at: at(-5), early: 5)?.title, "Late Game")
        XCTAssertNil(lib.takeDue(at: at(0), early: 5), "Never twice")
        // The app was closed at the start, or for all of it.
        var late = saved
        XCTAssertEqual(late.takeDue(at: at(70), early: 0)?.title, "News")
        XCTAssertTrue(late.reminders.isEmpty)
        lib.toggle(later)
        XCTAssertTrue(lib.reminders.isEmpty)
        XCTAssertEqual(show.words(at: at(-5)), "Starts in 5 minutes on ESPN HD")
        XCTAssertEqual(show.words(at: at(0)), "Starting now on ESPN HD")
        XCTAssertEqual(show.words(at: at(10)), "Started 10 minutes ago on ESPN HD")
        XCTAssertEqual(show.words(at: at(75)), "Already playing on ESPN HD")
    }

    func testCollegeWomen() throws {
        XCTAssertGreaterThan(League.all.count, 90)
        XCTAssertEqual(League.bySport.map(\.leagues.count).reduce(0, +), League.all.count)
        XCTAssertEqual(League.bySport.first?.sport, "Football")
        XCTAssertEqual(Set(League.all.map(\.path)).count, League.all.count)
        XCTAssertEqual(Set(League.all.map(\.name)).count, League.all.count)
        let court = try XCTUnwrap(League.at("basketball/womens-college-basketball")), ice = try XCTUnwrap(League.at("hockey/mens-college-hockey"))
        func live(_ league: League, _ id: String, _ away: String, _ home: String, _ score: (Int, Int)) -> Game {
            func side(_ name: String, _ points: Int) -> Side {
                Side(team: Team(league: league.path, teamID: name, name: name, short: name), score: "\(points)", record: nil, winner: false, periods: [])
            }
            return Game(league: league, eventID: id, title: "", start: Date(), state: .live, status: "", away: side(away, score.0), home: side(home, score.1), networks: ["ESPN"], venue: nil, note: nil)
        }
        // Both are on ESPN's own list. The guide says which of them this channel has.
        let games = [live(court, "1", "LSU", "Texas", (40, 41)), live(ice, "2", "Oklahoma", "Alabama", (2, 3))]
        let espn = Playable(kind: .live, streamID: 1, title: "US: ESPN HD", fileExtension: "ts")
        func on(_ title: String) -> String? { GameFinder.game(on: espn, showing: Programme(title: title, summary: nil, start: Date(), end: Date().addingTimeInterval(7200)), of: games)?.eventID }
        XCTAssertEqual(on("Women\u{2019}s College Basketball"), "1")
        XCTAssertEqual(on("College Hockey"), "2")
        XCTAssertEqual(on("Oklahoma at Alabama"), "2")

        var log = BigPlays()
        log.take(live(ice, "2", "Oklahoma", "Alabama", (2, 3)), now: 100)
        log.take(live(ice, "2", "Oklahoma", "Alabama", (3, 3)), now: 200)
        XCTAssertEqual(log.all.map(\.title), ["Oklahoma goal"])
    }

    func testScoresFeed() throws {
        let data = Data("""
        {"v":1,"scores":"ok","leagues":{"football/nfl":[
          {"id":"t1","name":"Houston Texans vs Dallas Cowboys","start":1791133200,"state":"in","status":"Q3 4:12","tv":["CBS"],"venue":"NRG Stadium, Houston, TX",
           "home":{"id":"t26","name":"Houston Texans","short":"Texans","code":"HOU","color":"03202f","others":["Houston","Texans"],"score":"17","line":["10","7"],"rec":"10-5"},
           "away":{"id":"t34","name":"Dallas Cowboys","short":"Cowboys","code":"DAL","score":"10"}},
          {"id":"t2","name":"A vs B","start":1791147600,"state":"pre","home":{"id":"t3","name":"Buffalo Bills","short":"Bills"},"away":{"id":"t4","name":"New York Jets","short":"Jets"}},
          {"name":"broken"}],
         "golf/pga":[{"id":"t9","name":"Some Open","start":1791086400,"on":"2026-10-04","state":"in","status":""}],
         "a/league-of-tomorrow":[{"id":"t8","name":"X","start":1,"state":"pre"}]}}
        """.utf8)
        let day = try ScoresFeed.day(data)
        XCTAssertFalse(day.scoresDown)
        XCTAssertNil(day.notice)
        XCTAssertEqual(Set(day.games.keys), ["football/nfl", "golf/pga"])
        let games = try XCTUnwrap(day.games["football/nfl"])
        XCTAssertEqual(games.count, 2)
        let one = games[0]
        XCTAssertEqual(one.title, "Dallas Cowboys at Houston Texans")
        XCTAssertEqual(one.sides.map(\.score), ["10", "17"])
        XCTAssertEqual(one.home?.team.letters, "HOU")
        XCTAssertEqual(one.home?.periods, ["10", "7"])
        XCTAssertEqual(one.sides.map(\.record), [nil, "10-5"])
        XCTAssertEqual(one.networks, ["CBS"])
        XCTAssertEqual(one.state, .live)
        let nfl = try XCTUnwrap(League.at("football/nfl"))
        let table = try ScoresFeed.table(Data(#"{"v":1,"groups":[{"name":"AFC North","rows":[{"team":{"id":"t23","name":"Cincinnati Bengals","short":"Bengals"},"stats":{"wins":"10","losses":"5","ties":"0","winpercent":".667","streak":"W2"}}]}]}"#.utf8), league: nfl)
        XCTAssertEqual(table.groups.map(\.name), ["AFC North"])
        XCTAssertEqual(nfl.brief(table.groups[0].rows[0].values), "10-5")
        XCTAssertEqual(try ScoresFeed.tables(Data(#"{"v":1,"tables":["football/nfl","soccer/eng.1"]}"#.utf8)), ["football/nfl", "soccer/eng.1"])
        XCTAssertFalse(League.bySport.map(\.sport).contains("More Sports"))
        // A tournament's day is a day wherever the viewer lives.
        let open = try XCTUnwrap(day.games["golf/pga"]?.first)
        XCTAssertEqual(open.start, Calendar.current.startOfDay(for: open.start))
        XCTAssertTrue(open.sides.isEmpty)

        let down = try ScoresFeed.day(Data(#"{"v":1,"scores":"down","notice":"Back at 5","leagues":{}}"#.utf8))
        XCTAssertTrue(down.scoresDown)
        XCTAssertEqual(down.notice, "Back at 5")
        XCTAssertThrowsError(try ScoresFeed.day(Data("<html>".utf8)))
        XCTAssertNil(ScoresFeed.parse(""))
        XCTAssertNil(ScoresFeed.parse("$(SCORES_URL)"))
        for home in ["http://scores.example.com", "https://10.0.0.5:8377", "https://203.0.113.9", "https://[2001:db8::1]", "https://server.local", "https://server"] {
            XCTAssertNil(ScoresFeed.parse(home), home)
        }
        XCTAssertEqual(ScoresFeed.parse(" https://scores.example.com ")?.host, "scores.example.com")
    }

    func testWithoutScores() throws {
        let nfl = try XCTUnwrap(League.at("football/nfl")), now = Date()
        func game(_ state: Game.State, _ hours: Double) -> Game {
            let side = Side(team: Team(league: nfl.path, teamID: "t1", name: "Buffalo Bills", short: "Bills"), score: "7", record: "3-1", winner: false, periods: ["7"])
            return Game(league: nfl, eventID: "1", title: "", start: now.addingTimeInterval(hours * 3600), state: state, status: "Q1", away: side, home: side, networks: ["CBS"], venue: nil, note: nil)
        }
        let live = game(.live, -1).withoutScore(at: now)
        XCTAssertEqual(live.state, .live)
        XCTAssertNil(live.home?.score)
        XCTAssertEqual(live.home?.periods, [])
        XCTAssertEqual(live.home?.record, "3-1")
        XCTAssertEqual(live.networks, ["CBS"])
        XCTAssertEqual(live.status, "")
        // It began while nobody could say so, and by the time it must be over it no longer counts as on.
        XCTAssertEqual(game(.upcoming, -0.5).withoutScore(at: now).state, .live)
        XCTAssertEqual(game(.live, -9).withoutScore(at: now).state, .final)
        // While scores are only hidden, the server still says when it is over.
        XCTAssertEqual(game(.live, -4).withoutScore(at: now, patient: true).state, .live)
        XCTAssertEqual(game(.live, -9).withoutScore(at: now, patient: true).state, .final)
        // What was over and what is still to come stay as they are.
        XCTAssertEqual(game(.final, -5).withoutScore(at: now), game(.final, -5))
        XCTAssertEqual(game(.upcoming, 2).withoutScore(at: now), game(.upcoming, 2))

        // When they are back, what happened in between isn't a big play.
        func at(_ home: String?) -> Game {
            func side(_ id: String, _ score: String?) -> Side { Side(team: Team(league: nfl.path, teamID: id, name: id, short: id), score: score, record: nil, winner: false, periods: []) }
            return Game(league: nfl, eventID: "9", title: "", start: now, state: .live, status: "", away: side("t1", home == nil ? nil : "0"), home: side("t2", home), networks: [], venue: nil, note: nil)
        }
        var plays = BigPlays()
        plays.take(at("0"), now: 100); plays.take(at(nil), now: 200); plays.take(at("14"), now: 900)
        XCTAssertTrue(plays.all.isEmpty)
        plays.take(at("21"), now: 1000)
        XCTAssertEqual(plays.all.count, 1)
    }

    func testFollowedTeamsMoveToTheNewFeed() throws {
        let list = #"{"teams":[{"id":"t134923","name":"Cincinnati Bengals","short":"Bengals","code":"CIN","was":"4"},{"id":"t7","name":"Washington Commanders","short":"Commanders","was":"28"}]}"#
        let known = try ScoresFeed.teams(Data(list.utf8), league: "football/nfl")
        var choices = SportsChoices()
        choices.toggle(Team(league: "football/nfl", teamID: "4", name: "Cincinnati Bengals", short: "Bengals"))
        choices.toggle(Team(league: "football/nfl", teamID: "28", name: "Washington Football Team", short: "Washington"))
        choices.toggle(Team(league: "football/nfl", teamID: "99", name: "Nobody", short: "Nobody"))
        choices.toggle(Team(league: "hockey/nhl", teamID: "4", name: "Chicago Blackhawks", short: "Blackhawks"))
        XCTAssertEqual(choices.outdated, ["football/nfl", "hockey/nhl"])
        choices.adopt(known)
        XCTAssertEqual(choices.teams.map(\.teamID), ["t134923", "t7", "99", "4"])
        XCTAssertEqual(choices.teams[0].letters, "CIN")

        let epl = try XCTUnwrap(League.at("soccer/eng.1"))
        let table = try ScoresFeed.table(Data(#"{"v":1,"groups":[{"name":"Premier League","rows":[{"team":{"id":"t1","name":"Arsenal"},"stats":{"gamesplayed":"5","wins":"4","ties":null,"points":"12"}}]}]}"#.utf8), league: epl)
        XCTAssertEqual(table.groups[0].rows[0].values, ["5", "4", "-", "-", "-", "12"])
        XCTAssertEqual(table.groups[0].rows[0].team.letters, "ARS")
    }

    func testScreenRate() {
        XCTAssertEqual(ScreenRate.fitting(60000.0 / 1001), 59.94)
        XCTAssertEqual(ScreenRate.fitting(30000.0 / 1001), 59.94)
        XCTAssertEqual(ScreenRate.fitting(24000.0 / 1001), 23.976)
        XCTAssertEqual(ScreenRate.fitting(25), 50)
        XCTAssertEqual(ScreenRate.fitting(60), 60)
        XCTAssertEqual(ScreenRate.fitting(100), 50)
        XCTAssertEqual(ScreenRate.fitting(120000.0 / 1001), 59.94)
        XCTAssertNil(ScreenRate.fitting(0)); XCTAssertNil(ScreenRate.fitting(15)); XCTAssertNil(ScreenRate.fitting(90000))
        XCTAssertEqual(ScreenRate.counted(24.6), 50)
        XCTAssertEqual(ScreenRate.counted(59.1), 59.94)
        XCTAssertNil(ScreenRate.counted(41))
    }

    func testSeveralPlaylists() throws {
        let a = Account(server: "http://a", username: "u", password: "p"), b = Account(server: "http://b", username: "u", password: "p")
        let mark = Playlist.mark(b)
        XCTAssertNotEqual(Playlist.mark(a), mark)
        XCTAssertEqual(Playlist.split(Playlist.wrap("12", mark)).mark, mark)
        XCTAssertEqual(Playlist.split(Playlist.wrap("12", mark)).id, "12")
        XCTAssertNil(Playlist.split("12").mark)

        func channel(_ id: Int, _ title: String, _ group: String = "1") -> Playable {
            Playable(kind: .live, streamID: id, title: title, art: nil, fileExtension: "ts", rating: nil, group: group)
        }
        let abc = channel(7, "ABC"), fox = channel(7, "FOX", "3").from(mark)
        XCTAssertEqual(abc.id, "live-7", "What is saved already keeps its ID")
        XCTAssertNotEqual(abc.id, fox.id)
        XCTAssertEqual(fox.group, "\(mark)/3")
        XCTAssertEqual(fox.from(nil), channel(7, "FOX", "3"))
        // Saved by an older version, without a source.
        let old: Playable = try decode(#"{"kind":"live","streamID":7,"title":"ABC","fileExtension":"ts"}"#)
        XCTAssertEqual(old.id, "live-7")

        let merged = Playlist.merge([(nil, "a", [Category(id: "1", name: "Sports"), Category(id: "2", name: "News")]),
                                     (mark, "b", [Category(id: "1", name: "sports"), Category(id: "9", name: "Kids")])])
        XCTAssertEqual(merged.map(\.id), ["1", "2", "\(mark)/1", "\(mark)/9"])
        XCTAssertEqual(merged.map(\.name), ["Sports", "News", "sports · b", "Kids"])

        // Both have saved things.
        var main = Library(), second = Library()
        main.toggleFavourite(abc)
        main.setHidden(true, .live, groups: ["5"])
        second.toggleFavourite(channel(7, "FOX", "3"))
        second.setHidden(true, .live, groups: ["5"])
        second.progress(Playable(kind: .movie, streamID: 4, title: "F", fileExtension: "mkv"), seconds: 100, duration: 1000)
        main.absorb(second, from: mark)
        XCTAssertEqual(main.favourites, [abc, fox])
        XCTAssertTrue(main.isHidden(.live, group: "\(mark)/5"))
        XCTAssertFalse(main.isHidden(.live, group: "\(mark)/1"))
        XCTAssertEqual(main.resume.first?.item.source, mark)
        main.toggleFavourite(fox)
        main.absorb(second, from: mark)
        XCTAssertEqual(main.favourites, [abc], "Taken in once only")
        main.toggleFavourite(fox)
        main.watched(channel: fox)
        main.arrange(channels: [fox.id, "live-8@\(mark)"], in: "\(mark)/3", original: ["live-8@\(mark)", fox.id])
        let show = Programme(title: "Show", summary: nil, start: Date(timeIntervalSince1970: 100), end: Date(timeIntervalSince1970: 200))
        main.toggle(Reminder(show, on: abc))
        main.toggle(Reminder(show, on: fox))

        var without = main
        without.drop(mark)
        XCTAssertEqual(without.favourites, [abc])
        XCTAssertTrue(without.recentChannels.isEmpty)
        XCTAssertTrue(without.isHidden(.live, group: "5"))
        XCTAssertEqual(without.reminders.map(\.channel), [abc])

        var alone = main
        alone.promote(mark)
        let plain = channel(7, "FOX", "3")
        XCTAssertEqual(alone.favourites, [plain])
        XCTAssertEqual(alone.recentChannels, [plain])
        XCTAssertEqual(alone.reminders.map(\.id), [Reminder.id(plain, show.start)])
        XCTAssertEqual(alone.arranged(channels: [channel(8, "x"), plain], in: "3").map(\.streamID), [7, 8])
        XCTAssertTrue(alone.joined.isEmpty)
        XCTAssertEqual(try decode(String(decoding: JSONEncoder().encode(main), as: UTF8.self)) as Library, main)

        // Guides: each fills the other's gaps.
        func guide(_ id: String, _ title: String) -> GuideFile {
            GuideFile(data: Data("<tv><programme start=\"19700101000100 +0000\" stop=\"19700101000200 +0000\" channel=\"\(id)\"><title>\(title)</title></programme></tv>".utf8),
                      window: Date(timeIntervalSince1970: 0)...Date(timeIntervalSince1970: 1000))
        }
        let both = try XCTUnwrap(GuideFile.joined([guide("abc", "One"), guide("abc", "Two"), guide("fox", "Three")]))
        XCTAssertEqual(both.programmes(id: "abc", name: "")?.first?.title, "One")
        XCTAssertEqual(both.programmes(id: "fox", name: "")?.first?.title, "Three")
        XCTAssertNil(GuideFile.joined([]))
    }

    func testM3U() throws {
        let text = "\u{FEFF}#EXTM3U x-tvg-url=\"http://g/a.xml.gz,http://g/b.xml\"\r\n"
            + "#EXTINF:-1 tvg-id=\"abc.us\" tvg-logo=\"http://l/a.png\" group-title=\"News, US;Locals\",US: ABC, Atlanta\r\n"
            + "http://s/live/key1/1.ts\r\n"
            + "#EXTINF:-1 tvg-id='' tvg-name=\"Fox\",\r\n#EXTGRP:Sports\r\n#EXTVLCOPT:http-user-agent=x\r\nhttp://s/2\r\n"
            + "#EXTINF:-1,Twin\nhttp://s/3\n#EXTINF:-1,Twin\nhttp://s/4\n"
            + "#EXTINF:0 group-title=\"Films\",A Film (1999)\nhttp://s/film.mkv\nnot an address\nfile:///etc/passwd\n"
        let list = M3UList(Data(text.utf8))
        XCTAssertEqual(list.guides.map(\.absoluteString), ["http://g/a.xml.gz", "http://g/b.xml"])
        XCTAssertEqual(list.channels.map(\.title), ["US: ABC, Atlanta", "Fox", "Twin", "Twin"])
        XCTAssertEqual(list.channels.map(\.group), ["News, US", "Sports", "Other", "Other"])
        XCTAssertEqual(list.channelGroups.map(\.name), ["News, US", "Sports", "Other"])
        XCTAssertEqual(list.channels[0].guideID, "abc.us")
        XCTAssertNil(list.channels[1].guideID)
        XCTAssertEqual(list.channels[0].art, "http://l/a.png")
        XCTAssertEqual(list.movies.map(\.title), ["A Film (1999)"])
        XCTAssertEqual(Set(list.channels.map(\.id)).count, 4)
        XCTAssertTrue(list.channels.allSatisfy { $0.streamID > 0 })
        // A new key in the address keeps favourites working.
        let later = M3UList(Data(text.replacingOccurrences(of: "key1", with: "key2").utf8))
        XCTAssertEqual(later.channels.map(\.id), list.channels.map(\.id))
        XCTAssertTrue(M3UList(Data("<html>No</html>".utf8)).channels.isEmpty)

        let plain = try XCTUnwrap(Account.parse(server: "https://h.example/lists/my.m3u?token=abc", username: "", password: ""))
        XCTAssertTrue(plain.isList)
        XCTAssertEqual(plain.server, "https://h.example/lists/my.m3u?token=abc")
        XCTAssertFalse(plain.id.contains("abc"))
        XCTAssertNil(Account.parse(server: "http://h.example:80", username: "", password: ""))
        XCTAssertNil(Account.parse(server: "http://h.example:80/x", username: "u", password: ""))
        XCTAssertFalse(try XCTUnwrap(Account.parse(server: "http://h/get.php?username=u&password=p", username: "", password: "")).isList)

        let item = list.channels[0]
        XCTAssertEqual(M3UProvider(account: plain).streamURL(item, attempt: 0, format: .automatic)?.absoluteString, "http://s/live/key1/1.ts")
        var lib = Library()
        lib.toggleFavourite(item)
        lib.toggle(Reminder(Programme(title: "x", summary: nil, start: Date(), end: Date() + 60), on: item))
        var backup = Backup(household: Household(), preferences: Preferences())
        backup.shelves = [Backup.shelf(plain, "main", lib)]
        let file = String(decoding: try backup.file(), as: UTF8.self)
        XCTAssertFalse(file.contains("key1")); XCTAssertFalse(file.contains("token"))
        XCTAssertEqual(Backup.owner(of: backup.shelves[0], among: [plain]), plain)
        var back = backup.shelves[0].library
        XCTAssertNil(back.favourites[0].link)
        back.relink(from: later.channels)
        XCTAssertEqual(back.favourites[0].link, "http://s/live/key2/1.ts")
        XCTAssertEqual(back.reminders[0].channel?.link, "http://s/live/key2/1.ts")
        let other = try XCTUnwrap(Account.parse(server: "http://o/x.m3u", username: "", password: ""))
        XCTAssertNil(Backup.owner(of: backup.shelves[0], among: [other]))
    }

    func testGuideChoices() {
        func channel(_ id: String, _ name: String) -> String { "<channel id=\"\(id)\"><display-name>\(name)</display-name></channel>" }
        func show(_ id: String) -> String { "<programme start=\"19700101000100 +0000\" stop=\"19700101000200 +0000\" channel=\"\(id)\"><title>T</title></programme>" }
        let all = [("abc.us", "ABC HD"), ("abcnews.us", "ABC News"), ("wsb.us", "ABC (WSB) Atlanta, GA"), ("fox.us", "FOX")]
        let xml = "<tv>" + all.map { channel($0.0, $0.1) }.joined() + channel("empty.us", "ABC Empty") + all.map { show($0.0) }.joined() + "</tv>"
        let guide = GuideFile(data: Data(xml.utf8), window: Date(timeIntervalSince1970: 0)...Date(timeIntervalSince1970: 1000))
        XCTAssertEqual(guide.choices(like: "US: ABC FHD").first?.id, "abc.us")
        XCTAssertFalse(guide.choices(like: "US: ABC FHD").contains { $0.id == "empty.us" || $0.id == "fox.us" })
        XCTAssertEqual(guide.choices(like: "ABC Atlanta").first?.id, "wsb.us")
        XCTAssertEqual(guide.choices(like: "Whatever", query: "wsb").map(\.id), ["wsb.us"])
        XCTAssertEqual(guide.choices(like: "Whatever", query: "fox").first?.name, "FOX")
        var lib = Library()
        let abc = Playable(kind: .live, streamID: 7, title: "ABC", fileExtension: "ts")
        lib.setGuide("wsb.us", for: abc)
        XCTAssertEqual(lib.guides[abc.id], "wsb.us")
        var main = Library()
        main.absorb(lib, from: "~aaaaaaaa")
        XCTAssertEqual(main.guides[abc.from("~aaaaaaaa").id], "wsb.us")
        main.promote("~aaaaaaaa")
        XCTAssertEqual(main.guides, lib.guides)
        lib.setGuide(nil, for: abc)
        XCTAssertTrue(lib.guides.isEmpty)
    }

    /// `sample.ts`: one second of H.264 and AAC, made with ffmpeg so that its clock starts over halfway.
    func testTransportStream() throws {
        let file = try XCTUnwrap(Bundle.module.url(forResource: "sample", withExtension: "ts"))
        let data = try Data(contentsOf: file)
        func read(_ data: Data, step: Int) -> (tracks: [TransportStream.Track], pictures: [TransportStream.Picture], sounds: [TransportStream.Sound], damaged: Int) {
            let stream = TransportStream()
            var tracks: [TransportStream.Track] = [], pictures: [TransportStream.Picture] = [], sounds: [TransportStream.Sound] = []
            for at in stride(from: 0, to: data.count, by: step) {
                for event in stream.feed(data.subdata(in: at..<min(data.count, at + step))) {
                    switch event {
                    case .tracks(let t): tracks = t
                    case .picture(let p): pictures.append(p)
                    case .sound(let s): sounds.append(s)
                    }
                }
            }
            return (tracks, pictures, sounds, stream.damaged)
        }
        let all = read(data, step: 777)
        XCTAssertEqual(all.tracks.map(\.codec), [.h264, .aac])
        XCTAssertEqual(all.pictures.count, 24, "The 25th ends where the next would start")
        XCTAssertEqual(all.pictures.filter(\.key).count, 3)
        XCTAssertEqual(all.pictures[0].settings.count, 2)
        XCTAssertEqual(all.pictures.map(\.pts).sorted().first, all.pictures[0].pts)
        let times = all.pictures.map(\.pts).sorted()
        XCTAssertTrue(zip(times, times.dropFirst()).allSatisfy { $1 - $0 == 3600 }, "Keeps counting when the clock starts over")
        XCTAssertEqual(all.sounds.count, 45)
        XCTAssertEqual(all.sounds[0].format, .init(codec: .aac, rate: 44100, channels: 1, samples: 1024))
        XCTAssertEqual(read(data, step: data.count).pictures.map(\.data), all.pictures.map(\.data))
        // With a piece missing, nothing comes until a picture that stands on its own.
        var torn = data
        torn.removeSubrange(188 * 20..<188 * 34)
        let rest = read(torn, step: 1000)
        XCTAssertGreaterThan(rest.damaged, 0)
        XCTAssertLessThan(rest.pictures.count, 24)
        XCTAssertTrue(rest.pictures[0].key)
        XCTAssertTrue(read(Data((0..<20_000).map { UInt8(truncatingIfNeeded: $0 &* 31) }), step: 500).pictures.isEmpty)
    }

    func testTestLog() {
        XCTAssertEqual(TestLog.clean("GET http://tv.example.com:8080/live/me/secret/1.ts failed"), "GET [link] failed")
        XCTAssertEqual(TestLog.clean("to 192.168.1.20:8080, fe80::1c2a:3 or 2001:db8:1:2:3:4:5:6"), "to [address], [address] or [address]")
        XCTAssertEqual(TestLog.clean("me@example.com on tv.example.com username=me&password=x"), "[email] on [server] username=[hidden]&password=[hidden]")
        let fine = "Thor 3.3.62 on tvOS 26.0.1 at 12:01:22, 1.05 of 2.0 s"
        XCTAssertEqual(TestLog.clean(fine), fine)
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let log = TestLog(file: file, most: 3)
        for i in 1...5 { log.add("line \(i)") }
        XCTAssertEqual(log.lines.map { String($0.suffix(6)) }, ["line 3", "line 4", "line 5"])
        XCTAssertEqual(TestLog(file: file, most: 3).lines, log.lines)
        XCTAssertTrue(TestLog.page(["a <b>"]).contains("a &lt;b&gt;"))
        XCTAssertTrue(TestLog.page([]).contains(TestLog.report))
        log.clear()
        XCTAssertTrue(log.lines.isEmpty)
        // Old lines go by themselves, those from versions that wrote no year too.
        let kept = "2999-01-01 10:00:00.000  later"
        try? Data("12-27 10:00:00.000  before\n2020-01-01 10:00:00.000  old\n\(kept)".utf8).write(to: file)
        XCTAssertEqual(TestLog(file: file).lines, [kept])
        try? FileManager.default.removeItem(at: file)
    }

    func testNewSettings() throws {
        // Saved by an older version: everything new starts at its usual value.
        let old: Preferences = try decode(#"{"movies":true,"buffer":"long"}"#)
        XCTAssertTrue(old.movies)
        XCTAssertEqual(old.startPage, .home)
        XCTAssertTrue(old.toGuide && old.homeGames && old.homeFavorites && old.homeRecent && old.animations)
        XCTAssertEqual([old.controlsTime, old.idleHours], [5, 0])
        XCTAssertFalse(old.askProfile)
        XCTAssertEqual(old.leagueLook, .columns)
        XCTAssertEqual(old.menuStyle, .drop)
        XCTAssertEqual(old.guideSections, .unfold)
        XCTAssertEqual(old.titleLook, .shelves)
        XCTAssertEqual(MenuStyle.allCases.filter { !$0.hides }, [.strip])
        var new = old
        new.menuStyle = .pill
        new.guideSections = .logos
        new.titleLook = .tiles
        new.askProfile = true
        new.leagueLook = .tiles
        new.startPage = .sports
        new.menuOff = ["search"]
        new.controlsTime = 10
        new.nameLook = .rainbow
        new.shieldLook = .behind
        new.pageMotion = .parts
        new.highlightMotion = .glide
        new.iconMotion = .lively
        XCTAssertEqual(new.motion(still: false), Motion(page: .parts, highlight: .glide, icons: .lively))
        XCTAssertEqual(new.motion(still: true), Motion.none)
        XCTAssertEqual(old.motion(still: false), Motion())
        XCTAssertEqual(try decode(String(decoding: JSONEncoder().encode(new), as: UTF8.self)) as Preferences, new)
        let odd: Preferences = try decode(#"{"controlsTime":0,"idleHours":-3,"startPage":"moon"}"#)
        XCTAssertEqual([odd.controlsTime, odd.idleHours], [2, 0])
        XCTAssertEqual(odd.startPage, .home)
    }

    func testGuideSections() {
        func group(_ id: String, _ name: String) -> Category { Category(id: id, name: name) }
        XCTAssertEqual(SectionRun.split("US | News")?.head, "US")
        XCTAssertEqual(SectionRun.split("UK┃ Sports")?.tail, "Sports")
        XCTAssertNil(SectionRun.split("| News"))
        XCTAssertNil(SectionRun.split("News"))
        XCTAssertNil(SectionRun.split("A very long beginning | News"))
        let runs = SectionRun.of([group("favorites", "Favorites"), group("1", "US | News"), group("2", "us| Sports"), group("3", "UK | News"), group("4", "Music")])
        XCTAssertEqual(runs.map(\.heading), [nil, "US", nil])
        XCTAssertEqual(runs.map { $0.rows.map(\.name) }, [["Favorites"], ["News", "Sports"], ["UK | News", "Music"]])
        XCTAssertEqual(runs.flatMap(\.rows).map(\.id), ["favorites", "1", "2", "3", "4"])
    }

    func testTitleShelves() throws {
        let now = 2026
        XCTAssertEqual(TitleFacts.year(in: "Heat (1995)", now: now), 1995)
        XCTAssertEqual(TitleFacts.year(in: "1917 (2019) 4K", now: now), 2019)
        XCTAssertEqual(TitleFacts.year(in: "Heat - 1995", now: now), 1995)
        XCTAssertNil(TitleFacts.year(in: "Blade Runner 2049", now: now))
        XCTAssertNil(TitleFacts.year(in: "1984", now: now))
        XCTAssertNil(TitleFacts.year(in: "Wonder Woman 1984", now: now))
        XCTAssertEqual(Genre.of("Action & Adventure, Sci-Fi"), [.action, .adventure, .science])
        XCTAssertEqual(Genre.of("US | COMEDY MOVIES"), [.comedy])
        XCTAssertEqual(Genre.of("Award winners"), [])

        func film(_ id: Int, _ title: String, _ genre: String?, _ rating: String?, _ added: Int?, series: Bool = false, group: String = "1") -> TitleFacts {
            TitleFacts(id: "\(series ? "series" : "movie")-\(id)", title: title, year: nil, genre: genre, rating: rating, added: added, isSeries: series,
                       group: TitleFilter.mark(group, series: series), groupName: "US | Drama", now: now)
        }
        let all = [film(1, "Low Tide (2024)", "Thriller", "7.0", 10), film(2, "Ember Season (2026)", nil, "10", 30), film(3, "Signal Nine", "Drama", "8.6", 20, series: true)]
        XCTAssertEqual(all[1].genres, [.drama])
        XCTAssertEqual(TitleFilter().pick(all), [1, 2, 0])
        XCTAssertEqual(TitleFilter(sort: .rated).pick(all), [2, 0, 1])
        XCTAssertEqual(TitleFilter(sort: .oldest).pick(all), [0, 1, 2])
        XCTAssertEqual(TitleFilter(sort: .title).pick(all), [1, 0, 2])
        XCTAssertEqual(TitleFilter(kind: .movies, genre: .drama).pick(all), [1])
        XCTAssertEqual(TitleFilter(group: TitleFilter.mark("1", series: true)).pick(all), [2])
        XCTAssertEqual(TitleFilter(unseen: true).pick(all, seen: ["movie-2"]), [2, 0])
        XCTAssertEqual(TitleFilter(years: YearSpan(name: "2024", years: 2024...2024)).pick(all), [0])
        XCTAssertEqual(TitleShelf.plan(all, kind: .all, groups: []).map(\.name), ["New movies", "New TV shows"])
        let many = (0..<24).map { film($0, "Film \($0)", ["Drama", "Comedy", "Horror"][$0 % 3], "7", $0) }
        XCTAssertEqual(TitleShelf.plan(many, kind: .movies, groups: []).map(\.name), ["Recently added", "Best rated", "Comedy", "Drama", "Horror"])

        let row: Series = try decode(#"{"series_id":7,"name":"Signal Nine","genre":"Drama / Crime","releaseDate":"2026-03-01","last_modified":"1790000000"}"#)
        XCTAssertEqual([row.year, row.added], [2026, 1_790_000_000])
        XCTAssertEqual(row.from("x").genre, "Drama / Crime")
    }

    func testGoingOn() {
        var lib = Library()
        func episode(_ n: Int) -> Playable { Playable(kind: .episode, streamID: n, title: "Signal Nine", fileExtension: "mkv", series: 7) }
        lib.progress(episode(1), seconds: 600, duration: 1200)
        XCTAssertEqual(lib.seen, ["series-7"])
        lib.finish(episode(1), next: episode(2))
        XCTAssertEqual(lib.resume.map(\.id), ["episode-2"])
        XCTAssertNil(lib.resumeSeconds(episode(2)))
        XCTAssertEqual(lib.watched, ["series-7"])
        // Only looked into: it still waits.
        lib.progress(episode(2), seconds: 20, duration: 1200)
        XCTAssertEqual(lib.resume.map(\.id), ["episode-2"])
        lib.progress(episode(2), seconds: 300, duration: 1200)
        XCTAssertEqual(lib.resumeSeconds(episode(2)), 300)
        lib.finish(episode(2), next: nil)
        XCTAssertTrue(lib.resume.isEmpty)
        // A show stands there once.
        lib.progress(episode(3), seconds: 300, duration: 1200)
        lib.progress(episode(4), seconds: 300, duration: 1200)
        XCTAssertEqual(lib.resume.map(\.id), ["episode-4"])
    }

    // MARK: Movies and TV shows

    func testTitleWords() {
        XCTAssertEqual(TitleWords.of("Scooby-Doo!"), ["scooby", "doo"])
        XCTAssertEqual(TitleWords.plain("What’s New, Scooby-Doo? (2002)"), "whats new scooby doo 2002")
        XCTAssertEqual(TitleWords.plain("Amélie"), "amelie")
        XCTAssertEqual(TitleWords.of(" - "), [])
    }

    func testMovieInfo() throws {
        let film: MovieDetail = try decode(#"{"info":{"director":"A. Low","country":"Norway","mpaa_rating":"PG-13","video":{"width":3840,"height":1600,"color_transfer":"smpte2084"},"audio":{"channels":"6"}}}"#)
        XCTAssertEqual([film.director, film.country, film.age], ["A. Low", "Norway", "PG-13"])
        XCTAssertEqual(film.badges, ["4K", "HDR", "5.1"])
        // Panels send empty lists for what they don't know.
        let bare: MovieDetail = try decode(#"{"info":{"video":[],"audio":[],"age":"0"}}"#)
        XCTAssertNil(bare.age)
        XCTAssertEqual(bare.badges, [])
        XCTAssertEqual(CastMember.list("Anna Low, Ben Marsh,, Anna Low, N/A").map(\.name), ["Anna Low", "Ben Marsh"])
        XCTAssertEqual(CastMember(name: "Anna Maria Low").initials, "AL")
    }

    func testMovieDatabase() throws {
        let found = Data(#"{"results":[{"id":5,"name":"Signal Ten"},{"id":7,"name":"Signal: Nine"}]}"#.utf8)
        XCTAssertEqual(MovieDatabase.pick(found, title: "Signal Nine", year: nil), 7)
        XCTAssertNil(MovieDatabase.pick(found, title: "Signal", year: 2020))
        let twins = Data(#"{"results":[{"id":5,"title":"Ember"},{"id":7,"title":"Ember"}]}"#.utf8)
        XCTAssertNil(MovieDatabase.pick(twins, title: "Ember", year: nil))
        XCTAssertEqual(MovieDatabase.pick(twins, title: "Ember", year: 2020), 5)

        let show = try XCTUnwrap(MovieDatabase.read(Data(#"{"id":7,"tagline":"","overview":"A plot.","genres":[{"id":1,"name":"Drama"}],"episode_run_time":[45],"vote_average":8.1,"vote_count":200,"created_by":[{"name":"A. Low"}],"networks":[{"name":"NRK"}],"aggregate_credits":{"cast":[{"name":"Ben Marsh","profile_path":"/b.jpg","roles":[{"character":"Eli"}]},{"name":"Cara Holt","profile_path":null,"roles":[]}]},"content_ratings":{"results":[{"iso_3166_1":"DE","rating":"12"},{"iso_3166_1":"US","rating":"TV-14"}]},"images":{"logos":[{"file_path":"/a.svg"},{"file_path":"/a.png"}]},"backdrop_path":"/w.jpg"}"#.utf8)))
        XCTAssertNil(show.tagline)
        XCTAssertEqual([show.plot, show.age, show.network], ["A plot.", "TV-14", "NRK"])
        XCTAssertEqual(show.minutes, 45)
        XCTAssertEqual(show.directors, ["A. Low"])
        XCTAssertEqual(show.cast, [CastMember(name: "Ben Marsh", role: "Eli", photo: "https://image.tmdb.org/t/p/w342/b.jpg"), CastMember(name: "Cara Holt")])
        XCTAssertEqual(show.logo, "https://image.tmdb.org/t/p/w500/a.png")
        let film = try XCTUnwrap(MovieDatabase.read(Data(#"{"id":9,"runtime":148,"vote_average":9.9,"vote_count":2,"credits":{"cast":[],"crew":[{"name":"C. Holt","job":"Director"},{"name":"D. Ray","job":"Editor"}]},"release_dates":{"results":[{"iso_3166_1":"US","release_dates":[{"certification":""},{"certification":"PG-13"}]}]}}"#.utf8)))
        XCTAssertEqual([film.age, film.directors.first], ["PG-13", "C. Holt"])
        XCTAssertNil(film.score)
    }

    func testMoreLikeThis() {
        func one(_ id: String, _ title: String, _ genre: String, series: Bool = false) -> TitleFacts {
            TitleFacts(id: id, title: title, year: 2020, genre: genre, rating: "7", added: 0, isSeries: series, group: nil, groupName: nil, now: 2026)
        }
        let all = [one("a", "A", "Drama, Crime"), one("b", "B", "Comedy"), one("c", "C", "Drama"), one("d", "D", "Drama, Crime"), one("e", "E", "Drama, Crime", series: true), one("f", "D", "Drama, Crime")]
        XCTAssertEqual(TitleKin.places(of: "a", in: all), [3, 2])
        XCTAssertEqual(TitleKin.places(of: "gone", in: all), [])
    }

    func testEpisodeMarks() {
        let marks = EpisodeMarks.read(Data(#"{"tvdb_id":1,"type":"tv","recap":[{"start_ms":null,"end_ms":30000}],"intro":[{"start_ms":60000,"end_ms":90000}],"credits":[{"start_ms":2400000,"end_ms":null}]}"#.utf8))
        func offer(_ at: Int, next: Bool = true) -> EpisodeMarks.Offer? { marks.offer(at: at, duration: 2500, hasNext: next) }
        XCTAssertEqual(offer(0), .skip(.recap, to: 30))
        XCTAssertNil(offer(45))
        XCTAssertEqual(offer(60), .skip(.intro, to: 90))
        XCTAssertNil(offer(89))
        XCTAssertEqual(offer(2400), .next(early: true))
        XCTAssertNil(offer(2400, next: false))
        // Nothing known: only right before the end, and never early.
        XCTAssertNil(EpisodeMarks().offer(at: 2400, duration: 2500, hasNext: true))
        XCTAssertEqual(EpisodeMarks().offer(at: 2485, duration: 2500, hasNext: true), .next(early: false))
        // A scene after the credits isn't lost.
        let scene = EpisodeMarks(parts: [.init(kind: .credits, start: 2300, end: 2400)])
        XCTAssertEqual(scene.offer(at: 2310, duration: 2500, hasNext: true), .skip(.credits, to: 2400))
        XCTAssertNil(scene.offer(at: 2450, duration: 2500, hasNext: true))
        XCTAssertEqual(EpisodeMarks.read(Data(#"{"error":"media not found"}"#.utf8)), EpisodeMarks())

        let file = EpisodeMarks.chapters([("Prologue", 0), ("Opening", 100), ("Part A", 190), ("End Credits", 1300)])
        XCTAssertEqual(file.parts, [.init(kind: .intro, start: 100, end: 190), .init(kind: .credits, start: 1300, end: nil)])
        XCTAssertEqual(EpisodeMarks.chapters([("Intro", 0), ("Part A", 900)]), EpisodeMarks())
        XCTAssertEqual(file.adding(marks).parts.map(\.kind), [.intro, .credits, .recap])
        // A short that is one long "Intro" isn't striped from end to end.
        XCTAssertEqual(EpisodeMarks.chapters([("Intro", 0), ("End", 118)]).fitting(122), [])
        XCTAssertEqual(file.fitting(1400), file.parts)
        XCTAssertEqual(EpisodeMarks.address(tmdb: 7, season: 1, number: 2, seconds: 60)?.query, "tmdb_id=7&season=1&episode=2&duration_ms=60000")
    }

    func testLeavingSilentSound() {
        typealias S = TrackChoice.Sound
        let truehd = S(id: 1, name: "Track 1", language: "eng", codec: StreamFacts.codec(named: "trhd")), talk = S(id: 2, name: "Commentary", language: "eng", codec: "AAC")
        let dolby = S(id: 3, name: "Track 3", language: "eng", codec: "Dolby Digital"), french = S(id: 4, name: "Track 4", language: "fre", codec: "Dolby Digital")
        XCTAssertEqual(truehd.codec, "Dolby TrueHD")
        XCTAssertTrue(TrackChoice.isMute(truehd.codec))
        XCTAssertFalse(TrackChoice.isMute("DTS"))
        XCTAssertEqual(TrackChoice.audible(insteadOf: 1, in: [truehd, talk, french, dolby], silent: []), 3)
        XCTAssertNil(TrackChoice.audible(insteadOf: 1, in: [truehd, french], silent: []), "Not in another language")
        XCTAssertNil(TrackChoice.audible(insteadOf: 1, in: [truehd, dolby], silent: [3]))
        XCTAssertNil(TrackChoice.audible(insteadOf: 9, in: [truehd, dolby], silent: []))
    }

    func testTrackLabels() {
        let english = Locale(identifier: "en_US")
        func label(_ title: String?, _ language: String?, _ extras: [String] = []) -> String { TrackChoice.label(title, language: language, extras: extras, number: 2, locale: english) }
        XCTAssertEqual(label(nil, "eng"), "English")
        XCTAssertEqual(label(nil, "ger", ["Forced"]), "German · Forced")
        XCTAssertEqual(label("English (SDH)", "en-US", ["SDH"]), "English (SDH)")
        XCTAssertEqual(label("Director", "fre", ["DTS 5.1", "Commentary"]), "French · Director · DTS 5.1 · Commentary")
        XCTAssertEqual(label(nil, "und"), "Track 2")
        XCTAssertEqual(label(nil, nil), "Track 2")
        // They are found by the languages in Settings, and the plain ones come first.
        let all: [(id: Int32, name: String)] = [(id: 3, name: label(nil, "eng", ["Forced"])), (id: 4, name: label(nil, "ger")), (id: 5, name: label(nil, "eng", ["SDH"])), (id: 6, name: label(nil, "eng"))]
        XCTAssertEqual(TrackChoice.subtitles(all, .english), 6)
        XCTAssertEqual(TrackChoice.subtitles(all, .german), 4)
        XCTAssertNil(TrackChoice.subtitles(all, .italian))
    }

    func testForcedTexts() {
        typealias T = TrackChoice.Text
        let plain = T(id: 1, language: "eng", isForced: false, isDefault: true), few = T(id: 2, language: "eng", isForced: true, isDefault: false)
        let french = T(id: 3, language: "fre", isForced: true, isDefault: true), nameless = T(id: 4, language: nil, isForced: true, isDefault: true)
        XCTAssertEqual(TrackChoice.forced([plain, french, few], sound: "eng"), 2)
        XCTAssertNil(TrackChoice.forced([plain, french], sound: "eng"), "Not those for another sound")
        XCTAssertEqual(TrackChoice.forced([plain, nameless], sound: "eng"), 4)
        XCTAssertNil(TrackChoice.forced([plain], sound: nil))
    }

    func testTrackChoice() throws {
        let sounds: [(id: Int32, name: String)] = [(1, "Track 1 - [Japanese]"), (2, "Commentary - [English]"), (3, "Surround - [English]")]
        XCTAssertEqual(TrackChoice.sound(sounds, now: 1, .english), 3)
        XCTAssertNil(TrackChoice.sound(sounds, now: 3, .english))
        XCTAssertNil(TrackChoice.sound(sounds, now: 1, .french))
        XCTAssertNil(TrackChoice.sound(sounds, now: 1, .automatic))
        let texts: [(id: Int32, name: String)] = [(-1, "Off"), (4, "Forced - [English]"), (5, "Track 2 - [Español]"), (6, "eng")]
        XCTAssertEqual(TrackChoice.subtitles(texts, .english), 6)
        XCTAssertEqual(TrackChoice.subtitles(texts, .spanish), 5)
        XCTAssertNil(TrackChoice.subtitles(texts, .german))
        XCTAssertEqual(TrackChoice.subtitles(texts, .automatic), 5)
        XCTAssertFalse(PlayerSettings.Language.german.fits("Commentary by de Palma"))
        let old: Preferences = try decode("{}")
        XCTAssertEqual(old.skipIntros, .button)
        var changed = Preferences()
        changed.skipIntros = .automatic
        XCTAssertEqual(try JSONDecoder().decode(Preferences.self, from: JSONEncoder().encode(changed)).skipIntros, .automatic)
    }

    // MARK: Sync

    private func json(_ text: String) throws -> Json { try decode(text) }

    func testSyncJoins() throws {
        let base = try json(#"{"style":{"accent":"White","rainbow":false},"list":["a","b","c"],"favourites":[{"kind":"live","streamID":1,"title":"One"},{"kind":"live","streamID":2,"title":"Two"}]}"#)
        // One device changes the colour and drops a channel. The other adds one, renames one and switches the rainbow on.
        let mine = try json(#"{"style":{"accent":"Red","rainbow":false},"list":["a","b","c"],"favourites":[{"kind":"live","streamID":1,"title":"One"}]}"#)
        let theirs = try json(#"{"style":{"accent":"White","rainbow":true},"list":["c","a","b"],"favourites":[{"kind":"live","streamID":1,"title":"One HD"},{"kind":"live","streamID":2,"title":"Two"},{"kind":"live","streamID":3,"title":"Three"}]}"#)
        let both = try json(#"{"style":{"accent":"Red","rainbow":true},"list":["c","a","b"],"favourites":[{"kind":"live","streamID":1,"title":"One HD"},{"kind":"live","streamID":3,"title":"Three"}]}"#)
        XCTAssertEqual(Json.join(base, mine, theirs, mine: true), both)
        XCTAssertEqual(Json.join(base, theirs, mine, mine: true), both)
        XCTAssertEqual(Json.join(base, base, theirs, mine: true), theirs)
        XCTAssertEqual(Json.join(base, mine, base, mine: true), mine)
        // Both picked a colour.
        let blue = try json(#"{"accent":"Blue"}"#), red = try json(#"{"accent":"Red"}"#), white = try json(#"{"accent":"White"}"#)
        XCTAssertEqual(Json.join(white, red, blue, mine: true), red)
        XCTAssertEqual(Json.join(white, red, blue, mine: false), blue)
        // A device that joins: its own channels come along, and it takes over the look.
        XCTAssertEqual(Json.join(nil, try json(#"{"accent":"Red","list":["x"],"only":1}"#), try json(#"{"accent":"Blue","list":["a"]}"#), mine: false),
                       try json(#"{"accent":"Blue","list":["a","x"],"only":1}"#))
        // The newest of both stays in front.
        let recent = try json(#"["a","b"]"#)
        XCTAssertEqual(Json.join(recent, try json(#"["c","a","b"]"#), try json(#"["d","a","b"]"#), mine: true), try json(#"["d","c","a","b"]"#))
    }

    func testSyncKeepsNumbers() throws {
        let whole = try json(#"{"id":9007199254740991,"zero":0,"part":1.5,"yes":true,"no":null,"words":"ä"}"#)
        let again = try JSONDecoder().decode(Json.self, from: JSONEncoder().encode(whole))
        XCTAssertEqual(again, whole)
        struct Row: Decodable { let id: Int; let zero: Int; let yes: Bool }
        let row = try XCTUnwrap(whole.read(Row.self))
        XCTAssertEqual(row.zero, 0)
        XCTAssertTrue(row.yes)
    }

    func testSyncStyle() throws {
        var here = Preferences(), there = Preferences()
        here.accent = "Red"
        here.hdr = true
        here.engine = .vlc
        here.filmEngine = .vlc
        here.player.textSize = .large
        here.player.soundDelay = 200
        there.matchRate = true
        there.player.soundDelay = -100
        let style = try XCTUnwrap(SyncState.style(here)), now = SyncState.apply(style, to: there)
        XCTAssertEqual(now.accent, "Red")
        XCTAssertEqual(now.player.textSize, .large)
        XCTAssertFalse(now.hdr)
        XCTAssertTrue(now.matchRate)
        XCTAssertEqual(now.engine, .aether)
        XCTAssertEqual(now.filmEngine, .aether)
        XCTAssertEqual(now.player.soundDelay, -100)
        XCTAssertEqual(SyncState.style(now), style)
        XCTAssertNil(style["extraGuide"])
    }

    func testSyncShelf() throws {
        let one = Playable(kind: .live, streamID: 1, title: "One", fileExtension: "ts", link: "http://tv.example/me/secret/1.ts")
        var library = Library()
        library.toggleFavourite(one)
        library.setHidden(true, .live, groups: ["5", "3", "9", "7"])
        let taped = Recording(channel: one, title: "Game", start: Date(), end: Date()).playable
        library.progress(taped, seconds: 600, duration: 6000)
        let shelf = try XCTUnwrap(SyncState.shelf(library))
        XCTAssertFalse(String(decoding: try JSONEncoder().encode(shelf), as: UTF8.self).contains("secret"))
        XCTAssertEqual(shelf, SyncState.shelf(library))
        var back = try XCTUnwrap(shelf.read(Library.self))
        XCTAssertNil(back.favourites[0].link)
        back.keepOwn(from: library)
        XCTAssertEqual(back, library)
        XCTAssertEqual(SyncState.shelf(back), shelf)
    }

    func testSyncPeople() {
        var here = Household()
        here.edit("main") { $0.name = "Kaden"; $0.photo = Data([1, 2]); $0.step = 0.1; $0.stamp = 4 }
        here.setPin("1234")
        var there = Household()
        let sent: [Profile] = SyncState.people(here).read() ?? []
        there.take(sent)
        XCTAssertEqual(there.active.name, "Kaden")
        XCTAssertNil(there.pin)
        XCTAssertNil(there.active.step)
        XCTAssertEqual(there.active.stamp, 1)
        // What comes back changes nothing.
        let before = here
        here.take(SyncState.people(there).read() ?? [])
        XCTAssertEqual(here, before)
        here.take([])
        XCTAssertEqual(here, before)
    }

    func testSyncCode() {
        let code = SyncCode.make()
        XCTAssertEqual(code.count, 24)
        XCTAssertEqual(SyncCode.read(code), code)
        XCTAssertEqual(SyncCode.read(" " + code.lowercased().replacingOccurrences(of: "-", with: " ")), code)
        XCTAssertNotEqual(SyncCode.make(), code)
        XCTAssertNil(SyncCode.read("http://example.com:80"))
        XCTAssertNil(SyncCode.read("demo"))
        XCTAssertNil(SyncCode.read("K7RM-2QXP-9DHT-WB4N-6EG0"))
    }

    // MARK: Past shows and recordings

    func testArchive() throws {
        let rows: LossyList<LiveRow> = try decode(#"[{"stream_id":7,"name":"One","tv_archive":1,"tv_archive_duration":"3"},{"stream_id":8,"name":"Two","tv_archive":0,"tv_archive_duration":5}]"#)
        let one = rows.items[0].playable
        XCTAssertEqual(rows.items.map(\.playable.archive), [3, nil])
        let now = Date(timeIntervalSince1970: 1_798_508_400), start = now.addingTimeInterval(-7200)
        XCTAssertTrue(CatchUp.reaches(one, start, now: now))
        XCTAssertFalse(CatchUp.reaches(one, now.addingTimeInterval(-4 * 86_400), now: now))
        XCTAssertFalse(CatchUp.reaches(one, now.addingTimeInterval(60), now: now))
        XCTAssertFalse(CatchUp.reaches(rows.items[1].playable, start, now: now))
        let show = CatchUp.show(Programme(title: "News", summary: nil, start: start, end: start.addingTimeInterval(1800)), on: one)
        XCTAssertFalse(show.isLive)
        XCTAssertNotEqual(show.id, one.id)
        XCTAssertEqual(try decode(String(decoding: JSONEncoder().encode(show), as: UTF8.self)) as Playable, show)
        // 1798501200 is 2026-12-28 23:40 in London.
        let account = Account(server: "http://tv.example:80", username: "u", password: "p/1")
        XCTAssertEqual(CatchUp.xtream(account, id: 7, from: Date(timeIntervalSince1970: 1_798_501_200), minutes: 30, zone: TimeZone(secondsFromGMT: 3600)!, ending: "ts")?.absoluteString,
                       "http://tv.example:80/timeshift/u/p%2F1/30/2026-12-29:00-40/7.ts")
    }

    func testServerClock() {
        // 1798501200 is 23:40 UTC.
        XCTAssertEqual(AccountInfo.zone(named: "Europe/Paris", at: 1_798_501_200, saying: "2026-12-29 00:40:03")?.identifier, "Europe/Paris")
        XCTAssertEqual(AccountInfo.zone(named: "Europe/Paris", at: 1_798_501_200, saying: "2026-12-28 23:40:00")?.secondsFromGMT(), 0)
        XCTAssertEqual(AccountInfo.zone(named: nil, at: 1_798_501_200, saying: "2026-12-28 18:40:00")?.secondsFromGMT(), -18_000)
        XCTAssertEqual(AccountInfo.zone(named: "Europe/Paris", at: nil, saying: nil)?.identifier, "Europe/Paris")
        XCTAssertNil(AccountInfo.zone(named: "Nowhere/Land", at: nil, saying: "soon"))
    }

    func testListArchive() {
        let list = M3UList(Data("""
        #EXTM3U catchup="append" catchup-days="5" catchup-source="?from=${start}&to=${end}"
        #EXTINF:-1 tvg-id="a",A
        http://tv.example/a.ts
        #EXTINF:-1 tvg-id="b" catchup="default" catchup-days="2" catchup-source="http://tv.example/b/{utc}/{duration:60}/{utc:Y-m-d_H}.ts",B
        http://tv.example/b.ts
        #EXTINF:-1 tvg-id="c" catchup="shift",C
        http://tv.example/c.ts?key=1
        #EXTINF:-1 tvg-id="d" catchup="flussonic",D
        http://tv.example/d/index.m3u8?token=x
        #EXTINF:-1 tvg-id="e" catchup="xc",E
        http://tv.example:8080/live/me/secret/12.ts
        #EXTINF:-1 tvg-id="f" catchup="0",F
        http://tv.example/f.ts
        """.utf8)).channels
        XCTAssertEqual(list.map(\.archive), [5, 2, 5, 5, 5, nil])
        let start = Date(timeIntervalSince1970: 1_798_501_200), end = start.addingTimeInterval(1800), now = start.addingTimeInterval(7200)
        let links = list.map { CatchUp.link($0, from: start, until: end, now: now, zone: TimeZone(secondsFromGMT: 0)!)?.absoluteString }
        XCTAssertEqual(links, ["http://tv.example/a.ts?from=1798501200&to=1798503000", "http://tv.example/b/1798501200/30/2026-12-28_23.ts",
                               "http://tv.example/c.ts?key=1&utc=1798501200&lutc=1798508400", "http://tv.example/d/archive-1798501200-1800.m3u8?token=x",
                               "http://tv.example:8080/timeshift/me/secret/30/2026-12-28:23-40/12.ts", nil])
    }

    func testRecording() throws {
        let channel = Playable(kind: .live, streamID: 3, title: "Three", fileExtension: "ts")
        let start = Date(timeIntervalSince1970: 1_798_501_200)
        var one = Recording(id: "x", channel: channel, title: "Game", start: start, end: start.addingTimeInterval(3600), lead: 1, tail: 10)
        XCTAssertFalse(one.isDue(start.addingTimeInterval(-61)))
        XCTAssertTrue(one.isDue(start.addingTimeInterval(-60)))
        XCTAssertTrue(one.isDue(start.addingTimeInterval(4199)))
        XCTAssertTrue(one.isOver(start.addingTimeInterval(4200)))
        XCTAssertFalse(one.isExpired(days: 1, start.addingTimeInterval(9 * 86_400)))
        one.state = .done
        one.ended = start.addingTimeInterval(4200)
        XCTAssertFalse(one.isDue(start))
        XCTAssertTrue(one.isExpired(days: 1, start.addingTimeInterval(2 * 86_400)))
        XCTAssertFalse(one.isExpired(days: 0, start.addingTimeInterval(99 * 86_400)))
        XCTAssertTrue(one.playable.isRecording && !one.playable.isStream && !one.playable.isLive)
        XCTAssertTrue(channel.isStream)
        XCTAssertEqual(try decode(String(decoding: JSONEncoder().encode(one), as: UTF8.self)) as Recording, one)
    }

    func testSettingsSearch() {
        func names(_ query: String) -> [String] { SettingsIndex.find(query).map(\.title) }
        XCTAssertEqual(names("user").first, "User-Agent")
        XCTAssertTrue(names("blocked").contains("User-Agent"))
        XCTAssertEqual(names("discord"), ["Community"])
        XCTAssertTrue(names("GIF").contains("Profiles"))
        XCTAssertEqual(names("whos watching"), ["Always ask who's watching"])
        XCTAssertEqual(names("who\u{2019}s watching"), names("who's watching"))
        XCTAssertTrue(names("launch sound").first == "Launch animation")
        XCTAssertEqual(names("  "), [])
        XCTAssertEqual(names("zebra"), [])
        XCTAssertTrue(names("outline").contains("Accent fill or outline"))
        XCTAssertTrue(names("left menu").contains("Left menu"))
        XCTAssertEqual(names("simkl"), ["Trakt and Simkl"])
        XCTAssertEqual(Set(SettingsIndex.all.map(\.id)).count, SettingsIndex.all.count)
    }

    // MARK: Trakt and Simkl

    func testTitleNames() {
        let names: [(String, String, Int?)] = [
            ("Inception", "Inception", nil), ("EN - Inception (2010) 4K", "Inception", 2010), ("|EN| Inception [2010]", "Inception", 2010),
            ("4K-EN - Dune (2021)", "Dune", 2021), ("[FR] Le Samouraï (1967)", "Le Samouraï", 1967), ("US | The Office (US)", "The Office", nil),
            ("Blade Runner 2049", "Blade Runner 2049", nil), ("Blade Runner 2049 (2017)", "Blade Runner 2049", 2017), ("1917 - 2019", "1917", 2019),
            ("IT: Welcome to Derry", "IT: Welcome to Derry", nil), ("[REC] (2007)", "[REC]", 2007), ("2012 (2009) (1080p)", "2012", 2009),
            ("(2012)", "(2012)", nil), ("X-Men (2000)", "X-Men", 2000), ("Heat 1080p", "Heat", nil), ("4K", "4K", nil), ("CSI: Miami", "CSI: Miami", nil),
            ("Spider-Man: No Way Home (2021) [MULTI] HDR", "Spider-Man: No Way Home", 2021), ("EN - 4K - Up (2009)", "Up", 2009),
        ]
        for (raw, title, year) in names {
            let name = Watched.name(raw)
            XCTAssertEqual(name.title, title, raw)
            XCTAssertEqual(name.year, year, raw)
        }
        XCTAssertEqual(Watched.plain("Law & Order"), Watched.plain("Law and Order"))
        XCTAssertEqual(Watched.plain("Schitt\u{2019}s Creek"), "schitts creek")
        XCTAssertEqual(TrackService.searchable("Mission: Impossible (Part 1)"), "Mission Impossible Part 1")
    }

    func testWatched() throws {
        let film = Playable(kind: .movie, streamID: 1, title: "EN - Heat (1995)", fileExtension: "mkv")
        let heat = try XCTUnwrap(Watched(film, tmdb: 949, year: 2000))
        XCTAssertEqual([heat.year, heat.tmdb], [1995, 949])
        let detail: SeriesDetail = try decode(#"{"info":{"tmdb":"1396","releaseDate":"2008-01-20"},"episodes":{"2":[{"id":9,"episode_num":5,"season":2,"title":"Breakage"}]}}"#)
        XCTAssertEqual([detail.tmdb.map(String.init), detail.released], ["1396", "2008-01-20"])
        let show = Series(id: 3, title: "Breaking Bad", art: nil)
        let episode = detail.seasons[0].episodes[0].playable(of: show, tmdb: detail.tmdb, year: 2008)
        let watched = try XCTUnwrap(Watched(episode))
        XCTAssertEqual(watched.kind, .episode(season: 2, number: 5))
        XCTAssertEqual([watched.year, watched.tmdb], [2008, 1396])
        XCTAssertNil(Watched(Playable(kind: .live, streamID: 1, title: "ABC", fileExtension: "ts")))
        XCTAssertNil(Watched(Playable(kind: .episode, streamID: 1, title: "X", subtitle: "Part 1", fileExtension: "ts")))
        let none: MovieDetail = try decode(#"{"info":{"tmdb_id":"0"}}"#), some: MovieDetail = try decode(#"{"info":{"tmdb_id":949}}"#)
        XCTAssertEqual([none.tmdb, some.tmdb], [nil, 949])
        // Saved by an older version.
        let old: Playable = try decode(#"{"kind":"movie","streamID":7,"title":"A","fileExtension":"mp4"}"#)
        XCTAssertNil(old.tmdb)
    }

    func testTrackSession() {
        let t = Date(timeIntervalSince1970: 1_000_000)
        var s = TrackSession()
        func say(_ state: TrackSession.State, _ seconds: Int, _ at: Double, _ key: String = "a") -> String? {
            s.report(key, state, seconds: seconds, duration: 1000, now: t + at).map { "\($0.action.rawValue) \($0.progress)" }
        }
        // Looking in for a moment leaves no trace.
        XCTAssertNil(say(.playing, 0, 0))
        XCTAssertNil(say(.playing, 10, 10))
        XCTAssertNil(say(.stopped, 10, 10))
        XCTAssertNil(say(.playing, 0, 100, "b"))
        XCTAssertEqual(say(.playing, 21, 121, "b"), "start 2.1")
        XCTAssertNil(say(.playing, 22, 122, "b"))
        XCTAssertEqual(say(.paused, 300, 400, "b"), "pause 30.0")
        XCTAssertNil(say(.paused, 300, 410, "b"))
        XCTAssertNil(say(.stopped, 300, 420, "b"), "The pause has left the place there")
        XCTAssertEqual(say(.playing, 300, 500, "b"), "start 30.0")
        XCTAssertEqual(say(.paused, 900, 1100, "b"), "pause 90.0")
        XCTAssertEqual(say(.stopped, 900, 1101, "b"), "stop 90.0", "Only a stop counts as watched")
        XCTAssertNil(say(.stopped, 900, 1102, "b"))
        XCTAssertNil(s.report("c", .playing, seconds: 5, duration: 0, now: t))
    }

    func testTrackQueue() {
        func job(_ action: TrackEvent.Action, _ id: Int, _ progress: Double) -> TrackQueue.Job {
            TrackQueue.Job(event: TrackEvent(action: action, progress: progress), item: Playable(kind: .movie, streamID: id, title: "", fileExtension: ""), profile: "main")
        }
        var q = TrackQueue()
        for one in [job(.start, 1, 1), job(.pause, 1, 2), job(.stop, 1, 90), job(.start, 1, 90), job(.start, 2, 1)] { q.add(one) }
        XCTAssertEqual(q.jobs, [job(.stop, 1, 90), job(.start, 1, 90), job(.start, 2, 1)])
        XCTAssertEqual(q.next(), job(.stop, 1, 90))
    }

    func testTrackConnecting() throws {
        let now = Date(timeIntervalSince1970: 1_000_000)
        func data(_ text: String) -> Data { Data(text.utf8) }
        let trakt = try TrackService.code(data(#"{"device_code":"d","user_code":"5055CC52","verification_url":"https://auth.trakt.tv/activate","expires_in":600,"interval":5}"#))
        XCTAssertEqual([trakt.user, trakt.link], ["5055CC52", "https://auth.trakt.tv/activate"])
        let simkl = try TrackService.code(data(#"{"device_code":"d","user_code":"BDWP-HQPK","verification_uri":"https://simkl.com/pin","verification_uri_complete":"https://simkl.com/pin?user_code=BDWP-HQPK","expires_in":900,"interval":5}"#))
        XCTAssertEqual(simkl.link, "https://simkl.com/pin?user_code=BDWP-HQPK")
        XCTAssertThrowsError(try TrackService.code(data("[]")))

        XCTAssertEqual([400, 410, 418, 429, 403].map { TrackService.trakt.reply(Data(), $0) }, [.waiting, .expired, .denied, .slower, .broken(403)])
        XCTAssertEqual(["authorization_pending", "slow_down", "expired_token", "invalid_client"].map { TrackService.simkl.reply(data(#"{"error":"\#($0)"}"#), 400) },
                       [.waiting, .slower, .expired, .broken(400)])
        let keys = TrackKeys(access: "a", refresh: "r", expires: now + 604_800)
        XCTAssertEqual(TrackService.trakt.reply(data(#"{"access_token":"a","refresh_token":"r","expires_in":604800,"scope":"public"}"#), 200, now: now), .granted(keys))
        XCTAssertEqual(TrackService.simkl.reply(data(#"{"access_token":"a","refresh_token":"r","scope":"media:read"}"#), 200, now: now), .readOnly)
        XCTAssertEqual(TrackService.keys(data(#"{"access_token":"b"}"#), old: keys, now: now)?.refresh, "r")
        XCTAssertFalse(keys.isOld(at: now))
        XCTAssertTrue(keys.isOld(at: now + 6.5 * 86_400))

        // Neither gets a secret: there is none that an app could keep.
        for service in TrackService.allCases {
            for request in [service.askForCode(client: "id", version: "4"), service.askForKeys(trakt, client: "id", version: "4"),
                            service.renew(keys, client: "id", version: "4"), service.revoke(keys, client: "id", version: "4")] {
                XCTAssertEqual(request.httpMethod, "POST")
                XCTAssertEqual(request.value(forHTTPHeaderField: "User-Agent"), "Thor/4")
                let body = String(decoding: request.httpBody ?? Data(), as: UTF8.self)
                XCTAssertTrue(body.contains("client_id") && !body.contains("secret"), body)
            }
        }
        XCTAssertEqual(TrackService.simkl.askForCode(client: "id", version: "4").httpBody, data("client_id=id&scope=media%3Aread%20media%3Awrite"))
    }

    func testTrackTelling() throws {
        let keys = TrackKeys(access: "key", refresh: "r", expires: Date()), stop = TrackEvent(action: .stop, progress: 92.5)
        func body(_ request: URLRequest?) -> String { String(decoding: request?.httpBody ?? Data(), as: UTF8.self) }
        let film = try XCTUnwrap(Watched(Playable(kind: .movie, streamID: 1, title: "Heat (1995)", fileExtension: ""), tmdb: 949))
        let episode = try XCTUnwrap(Watched(Playable(kind: .episode, streamID: 1, title: "Dark", subtitle: "S1 E2 · Lies", fileExtension: "", tmdb: 70523)))
        let vague = try XCTUnwrap(Watched(Playable(kind: .movie, streamID: 1, title: "Crash", fileExtension: "")))

        let one = TrackService.trakt.tell(stop, film, keys: keys, client: "id", version: "4")
        XCTAssertEqual(one?.url?.absoluteString, "https://api.trakt.tv/scrobble/stop")
        XCTAssertEqual(one?.value(forHTTPHeaderField: "Authorization"), "Bearer key")
        XCTAssertEqual(one?.value(forHTTPHeaderField: "trakt-api-key"), "id")
        XCTAssertEqual(body(one), #"{"movie":{"ids":{"tmdb":949},"title":"Heat","year":1995},"progress":92.5}"#)
        XCTAssertNil(TrackService.trakt.tell(stop, episode, keys: keys, client: "id", version: "4"))
        XCTAssertEqual(body(TrackService.trakt.tell(stop, episode, trakt: 7, keys: keys, client: "id", version: "4")),
                       #"{"episode":{"ids":{"trakt":7}},"progress":92.5}"#)

        let two = TrackService.simkl.tell(stop, episode, keys: keys, client: "id", version: "4")
        XCTAssertEqual(two?.url?.absoluteString, "https://api.simkl.com/scrobble/stop?client_id=id&app-name=thor&app-version=4")
        XCTAssertEqual(body(two), #"{"episode":{"number":2,"season":1},"progress":92.5,"show":{"ids":{"tmdb":70523},"title":"Dark"}}"#)
        // There are many films called Crash.
        XCTAssertNil(TrackService.simkl.tell(stop, vague, keys: keys, client: "id", version: "4"))
        XCTAssertNil(TrackService.trakt.tell(stop, vague, keys: keys, client: "id", version: "4"))

        XCTAssertEqual([201, 409, 401, 404, 422, 0, 503].map { TrackService.outcome($0, Data()) }, [.done, .done, .locked, .unknown, .refused(422), .later(15), .later(15)])
        XCTAssertEqual(TrackService.outcome(429, Data(), wait: "3"), .later(3))
        XCTAssertEqual(TrackService.outcome(400, Data(#"{"error":"RATE_LIMIT"}"#.utf8)), .later(20))
    }

    func testTraktSearch() throws {
        let found = Data(#"[{"type":"movie","score":9,"movie":{"title":"Crash","year":2005,"ids":{"trakt":1}}},{"type":"movie","movie":{"title":"Crash","year":1996,"ids":{"trakt":2}}},{"type":"movie","movie":{"title":"Crash Landing","year":1996,"ids":{"trakt":3}}},{"odd":true}]"#.utf8)
        func pick(_ title: String) throws -> Int? {
            TrackService.pick(found, for: try XCTUnwrap(Watched(Playable(kind: .movie, streamID: 1, title: title, fileExtension: ""))))
        }
        XCTAssertEqual(try pick("Crash (2004)"), 1)
        XCTAssertEqual(try pick("CRASH (1996)"), 2)
        XCTAssertNil(try pick("Crash"), "Two of them, and no telling which")
        XCTAssertNil(try pick("Crash (2015)"))
        XCTAssertEqual(try pick("Crash Landing"), 3)
        XCTAssertEqual(TrackService.looked(up: Data(#"[{"type":"show","show":{"title":"Dark","ids":{"trakt":5}}}]"#.utf8)), 5)
        XCTAssertNil(TrackService.looked(up: Data("[]".utf8)))
        XCTAssertEqual(TrackService.episode(Data(#"{"season":1,"number":2,"title":"Lies","ids":{"trakt":8,"tvdb":1}}"#.utf8)), 8)
        let request = TrackService.find("search/movie", [("query", "Fast & Furious")], keys: TrackKeys(access: "a", refresh: "r", expires: Date()), client: "id", version: "4")
        XCTAssertEqual(request.url?.absoluteString, "https://api.trakt.tv/search/movie?query=Fast%20%26%20Furious")
    }

    func testTrialReminder() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        for early in [0, 15] {
            let trial = Reminder(testing: nil, at: now, early: early)
            XCTAssertEqual(trial.gameID, "")
            var lib = Library()
            lib.toggle(trial)
            XCTAssertNil(lib.takeDue(at: now, early: early), "Time to go to another screen first")
            XCTAssertEqual(lib.takeDue(at: now + 11, early: early), trial)
            XCTAssertTrue(lib.reminders.isEmpty)
        }
        let abc = Playable(kind: .live, streamID: 7, title: "ABC", fileExtension: "ts")
        let real = Reminder(Programme(title: "x", summary: nil, start: now, end: now + 60), on: abc)
        XCTAssertEqual(real.gameID, real.id)
    }

    func testMeasuredQuality() {
        func channel(_ n: Int, _ title: String) -> Playable {
            Playable(kind: .live, streamID: n, title: title, fileExtension: "ts", group: "Ultra")
        }
        let fake = channel(1, "ABC 4K"), real = channel(2, "ABC FHD")
        var measured = Measured()
        measured.note(fake, lines: 1080)
        XCTAssertEqual(ChannelFold.fold([fake, real], measured: measured).map(\.shown), [real], "One that wasn't 4K comes after a real FHD")

        let next = channel(3, "ESPN 4K"), sharp = channel(4, "ESPN FHD")
        measured.note(channel(5, "FOX 4K"), lines: 720)
        XCTAssertEqual(measured.label(next), "4K", "Two don't speak for a category")
        measured.note(channel(6, "TNT 4K"), lines: 1080)
        XCTAssertNil(measured.label(next))
        XCTAssertEqual(ChannelFold.fold([next, sharp], measured: measured).map(\.shown), [sharp])
        measured.note(next, lines: 2160)
        XCTAssertEqual(measured.label(next), "4K", "Seen for itself")
        XCTAssertEqual(ChannelFold.fold([next, sharp], measured: measured).map(\.shown), [next])
        measured.toggle(next)
        XCTAssertEqual(measured.label(next), "HD")
        XCTAssertEqual(ChannelFold.fold([next, sharp], measured: measured).map(\.shown), [sharp])
    }

    func testChannelFold() {
        var next = 0
        func channel(_ title: String, _ guide: String? = nil) -> Playable {
            next += 1
            return Playable(kind: .live, streamID: next, title: title, fileExtension: "ts", guideID: guide)
        }
        func names(_ titles: [String]) -> [[String]] { ChannelFold.fold(titles.map { channel($0) }).map { $0.versions.map(\.title) } }

        XCTAssertEqual(names(["US: ABC HD", "FOX", "ABC FHD", "US| ABC 4K", "ABC ᴿᴬᵂ", "[US] ABC SD"]),
                       [["US| ABC 4K", "ABC FHD", "US: ABC HD", "ABC ᴿᴬᵂ", "[US] ABC SD"], ["FOX"]])
        // Different channels, however alike.
        for pair in [["ABC", "ABC Atlanta"], ["US: ABC (WSB) Atlanta HD", "US: ABC (WCPO) Cincinnati HD"], ["ESPN", "ESPN 2"], ["ESPN", "ESPNU"], ["HBO", "HBO West"],
                     ["UK: Sky News", "DE: Sky News"], ["ITV", "ITV +1"], ["FOX", "FOX News"], ["A&E", "AE"], ["NFL: Bengals", "NBA: Bengals"], ["Fox Sports 1", "Fox Sports 2"],
                     ["##### USA HD #####", "##### USA 4K #####"], ["HD", "4K"], ["MTV", "MTV Live"], ["CBS", "CBS Sports"]] {
            XCTAssertEqual(names(pair).count, 2, "\(pair)")
        }
        for pair in [["ESPN 2 HD", "ESPN2 FHD"], ["USA: TNT", "US: TNT HD"], ["VIP: TBS", "US: TBS 60FPS"], ["CNN (Backup)", "CNN"], ["US - ESPN", "ESPN HD"], ["Sky News UK", "UK: Sky News HD"]] {
            XCTAssertEqual(names(pair).count, 1, "\(pair)")
        }
        // Without a region it could be either.
        XCTAssertEqual(names(["UK: Discovery", "US: Discovery", "Discovery HD"]).count, 3)
        XCTAssertEqual(names(["USA Network HD", "USA Network"]).count, 1)
        XCTAssertEqual(names(["CNN Backup", "CNN HD", "CNN SD", "CNN"]), [["CNN HD", "CNN", "CNN Backup", "CNN SD"]])

        // The guide knows better than the name.
        XCTAssertEqual(ChannelFold.fold([channel("ABC HD", "WSB.us"), channel("ABC FHD", "WCPO.us")]).count, 2)
        XCTAssertEqual(ChannelFold.fold([channel("ESPN HD", "ESPN.HD.us"), channel("ESPN FHD", "espnhd.us"), channel("ESPN", "ESPN.us"), channel("ESPN 4K", "10179.schedulesdirect.org"), channel("ESPN RAW")]).count, 1)

        let hd = channel("ABC HD"), fox = channel("FOX"), sharp = channel("ABC FHD"), far = channel("US: ABC 4K")
        let list = [hd, fox, sharp]
        XCTAssertEqual(ChannelFold.fold(list).map(\.shown), [sharp, fox])
        XCTAssertEqual(ChannelFold.fold(list, sharpest: false).map(\.shown), [hd, fox])
        XCTAssertEqual(ChannelFold.fold(list, picks: [hd]).map(\.shown), [hd, fox])
        let away = ChannelFold.fold(list, picks: [far])
        XCTAssertEqual(away.map(\.shown), [far, fox], "Picked from another group")
        XCTAssertEqual(away[0].versions, [far, sharp, hd])
        XCTAssertEqual(ChannelFold.fold([fox], picks: [far]).map(\.shown), [fox], "A pick alone adds nothing")
        XCTAssertEqual(ChannelFold.fold(list, splits: [hd.id, sharp.id]).map(\.shown), list)
        XCTAssertEqual(Set(ChannelFold.fold(list).flatMap(\.versions)), Set(list), "Nothing is lost")

        var lib = Library()
        lib.pick(hd, among: [hd, sharp])
        lib.pick(sharp, among: [hd, sharp])
        XCTAssertEqual(lib.picks, [sharp])
        lib.split([hd, sharp])
        XCTAssertTrue(lib.picks.isEmpty)
        XCTAssertEqual(lib.splits, [hd.id, sharp.id])
        lib.unsplit([hd])
        lib.pick(hd, among: [hd])
        var main = Library()
        main.absorb(lib, from: "~aaaaaaaa")
        XCTAssertEqual(main.picks.first?.source, "~aaaaaaaa")
        main.promote("~aaaaaaaa")
        XCTAssertEqual(main.picks, lib.picks)
        XCTAssertEqual(main.splits, lib.splits)

        // A large playlist has to stay quick.
        let many = (0..<20_000).map { channel("US: Channel \($0 / 4) \(["HD", "FHD", "4K", ""][$0 % 4])", "ch\($0 / 4).us") }
        let begin = Date()
        XCTAssertEqual(ChannelFold.fold(many).count, 5_000)
        print("FOLD 20000 in", Date().timeIntervalSince(begin))
    }

    /// A broadcast of packets that hold only a clock, one every tenth of a second, with a picture to start from every second.
    private func broadcast(seconds: ClosedRange<Double>, from clock: Double = 0, pid: UInt8 = 0) -> Data {
        var all = Data()
        for step in Int((seconds.lowerBound * 10).rounded())..<Int((seconds.upperBound * 10).rounded()) {
            var ticks = Int64((clock + Double(step) / 10) * 90_000)
            ticks &= (1 << 33) - 1
            let key = step % 10 == 0
            var p: [UInt8] = [0x47, key ? 0x41 : 0x01, pid, 0x30, 7, key ? 0x50 : 0x10]
            p += [UInt8(ticks >> 25 & 255), UInt8(ticks >> 17 & 255), UInt8(ticks >> 9 & 255), UInt8(ticks >> 1 & 255), UInt8(ticks & 1) << 7, 0]
            if key { p += [0, 0, 1, 0xE0] }
            p += [UInt8](repeating: UInt8(step & 0x3F), count: 188 - p.count)
            all.append(contentsOf: p)
        }
        return all
    }

    func testClockMovesToAnotherPart() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let buffer = try LiveBuffer(folder: folder, limit: 1 << 20)
        defer { buffer.close() }
        // Two programmes in one stream: the first one's clock counts, whatever the other says.
        let one = broadcast(seconds: 0...20), two = broadcast(seconds: 0...20, from: 7000, pid: 9)
        for at in stride(from: 0, to: one.count, by: 188) { buffer.append(one.subdata(in: at..<at + 188) + two.subdata(in: at..<at + 188)) }
        XCTAssertEqual(buffer.status.end, 19.9, accuracy: 0.01)
        // The provider numbers everything anew. Time goes on, less the moment it takes to be sure.
        buffer.append(broadcast(seconds: 0...60, from: 300, pid: 5))
        XCTAssertGreaterThan(buffer.status.end, 65)
        XCTAssertLessThan(buffer.status.end, 80)
    }

    func testLongRecordingKeepsFewFilesOpen() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let buffer = try LiveBuffer(folder: folder, limit: 1 << 22, piece: 188 * 10 + 3)
        let all = broadcast(seconds: 0...100)
        for at in stride(from: 0, to: all.count, by: 700) { buffer.append(all.subdata(in: at..<min(all.count, at + 700))) }
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path).count, 100)
        XCTAssertLessThanOrEqual(buffer.openFiles, 6)
        // Someone far back and someone at the front, in turn.
        var back: Int64 = 0, whole = Data()
        while whole.count < all.count {
            var front = Int64(all.count - 188)
            XCTAssertEqual(buffer.read(from: &front, most: 60).map { all.suffix(188).starts(with: $0) }, true)
            whole += try XCTUnwrap(buffer.read(from: &back, most: 1500))
        }
        XCTAssertEqual(whole, all)
        XCTAssertLessThanOrEqual(buffer.openFiles, 6)
        buffer.append(broadcast(seconds: 0...10))
        XCTAssertEqual(buffer.status.bytes, Int64(all.count + 188 * 100))
        buffer.close()
    }

#if canImport(Glibc)
    /// A row that scrolled by doesn't keep the provider busy.
    func testRequestEndsWithItsTask() async throws {
        // Takes the call and never says anything.
        let door = socket(AF_INET, Int32(SOCK_STREAM.rawValue), 0)
        defer { _ = Glibc.close(door) }
        var address = sockaddr_in()
        address.sin_family = sa_family_t(AF_INET)
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        var size = socklen_t(MemoryLayout<sockaddr_in>.size)
        let bound = withUnsafeMutablePointer(to: &address) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(door, $0, size) + listen(door, 5) + getsockname(door, $0, &size) } }
        XCTAssertEqual(bound, 0)
        let account = try XCTUnwrap(Account.parse(server: "http://127.0.0.1:\(UInt16(bigEndian: address.sin_port))", username: "a", password: "b"))
        let client = XtreamClient(account: account, session: URLSession(configuration: .ephemeral), patience: 30)
        let began = Date(), task = Task { try await client.guide(channel: 1) }
        try await Task.sleep(nanoseconds: 300_000_000)
        task.cancel()
        do { _ = try await task.value; XCTFail("It can't have an answer") } catch { XCTAssertTrue(error is CancellationError, "\(error)") }
        XCTAssertLessThan(Date().timeIntervalSince(began), 5)
    }
#endif

    func testSeveralCategories() throws {
        let rows: LossyList<LiveRow> = try decode(#"[{"stream_id":1,"category_id":"3","category_ids":[3,9]},{"stream_id":2,"category_id":"3","category_ids":[3]}]"#)
        XCTAssertEqual(rows.items.map(\.playable.also), [["3", "9"], nil])
        XCTAssertEqual(rows.items[0].playable.from("~a").also, ["~a/3", "~a/9"])
    }

    func testLiveBuffer() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let buffer = try LiveBuffer(folder: folder, limit: 188 * 400, piece: 188 * 100 + 7)
        XCTAssertNil(buffer.status.isBroadcast)
        let first = broadcast(seconds: 0...20)
        for at in stride(from: 0, to: first.count, by: 131) { buffer.append(first.subdata(in: at..<min(first.count, at + 131))) }
        XCTAssertEqual(buffer.status.isBroadcast, true)
        XCTAssertEqual(buffer.status.end, 19.9, accuracy: 0.01)
        XCTAssertEqual(buffer.status.start, 0, accuracy: 0.11)
        // Starts at a picture that stands on its own, just before the moment asked for.
        let mark = try XCTUnwrap(buffer.mark(at: 7.6))
        XCTAssertEqual(mark, LiveBuffer.Mark(time: 7, offset: 188 * 70))
        var at = mark.offset
        XCTAssertEqual(buffer.read(from: &at, most: 188)?.prefix(2), Data([0x47, 0x41]))
        XCTAssertEqual(at, mark.offset + 188)
        // Reading on gives back exactly what came in, across files.
        var whole = Data(), from: Int64 = 0
        while from < Int64(first.count), let part = buffer.read(from: &from, most: 1000) { whole += part }
        XCTAssertEqual(whole, first)

        // The clock starts over, and later the broadcast is cut: neither upsets the time.
        buffer.append(broadcast(seconds: 20...30))
        XCTAssertEqual(buffer.status.end, 29.9, accuracy: 0.01)
        buffer.append(broadcast(seconds: 0...10, from: 5000))
        XCTAssertEqual(buffer.status.end, 39.8, accuracy: 0.02)
        let turn = Double(1 << 33) / 90_000
        buffer.append(broadcast(seconds: 0...10, from: turn - 5))
        XCTAssertEqual(buffer.status.end, 49.7, accuracy: 0.05)

        // Only the last stretch is kept, and someone further back goes on from the oldest there is.
        XCTAssertGreaterThan(buffer.status.start, 5)
        XCTAssertGreaterThan(buffer.status.end - buffer.status.start, 25)
        XCTAssertLessThanOrEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path).count, 5)
        var old: Int64 = 0
        XCTAssertEqual(buffer.read(from: &old, most: 188)?.prefix(2), Data([0x47, 0x41]))
        XCTAssertGreaterThan(old, 188)

        // Waits for what is still to come, and stops waiting when it is closed.
        nonisolated(unsafe) var edge = buffer.status.bytes
        let more = expectation(description: "more"), over = expectation(description: "over")
        Thread {
            XCTAssertEqual(buffer.read(from: &edge, most: 10)?.count, 10)
            more.fulfill()
            edge = buffer.status.bytes
            XCTAssertNil(buffer.read(from: &edge, most: 10))
            over.fulfill()
        }.start()
        Thread.sleep(forTimeInterval: 0.1)
        buffer.append(Data(count: 188))
        wait(for: [more], timeout: 5)
        Thread.sleep(forTimeInterval: 0.1)
        buffer.close()
        wait(for: [over], timeout: 5)
        XCTAssertFalse(FileManager.default.fileExists(atPath: folder.path))

        let page = try LiveBuffer(folder: folder, limit: 1 << 20)
        page.append(Data(String(repeating: "#EXTM3U\n#EXTINF:6,\nseg.ts\n", count: 400).utf8))
        XCTAssertEqual(page.status.isBroadcast, false)
        page.close()
    }

    func testRecorder() throws {
        let home = FileManager.default.temporaryDirectory
        let source = try LiveBuffer(folder: home.appendingPathComponent(UUID().uuidString), limit: 1 << 20)
        let first = broadcast(seconds: 0...20), second = broadcast(seconds: 20...30)
        source.append(first)
        // A recording handed out stands in for the provider here.
        let door = try XCTUnwrap(LocalStream(source, from: 0))
        let folder = home.appendingPathComponent(UUID().uuidString)
        let recorder = try XCTUnwrap(LiveRecorder(door.url, folder: folder, limit: 128 << 20))
        func wait(_ what: () -> Bool) { for _ in 0..<250 where !what() { Thread.sleep(forTimeInterval: 0.02) } }
        wait { recorder.buffer.status.bytes == Int64(first.count) }
        XCTAssertEqual(recorder.state, .recording)
        XCTAssertEqual(recorder.buffer.status.end, 19.9, accuracy: 0.01)
        source.append(second)
        wait { recorder.buffer.status.bytes == Int64(first.count + second.count) }
        var at: Int64 = 0
        var whole = Data()
        while at < recorder.buffer.status.bytes, let part = recorder.buffer.read(from: &at, most: 9999) { whole += part }
        XCTAssertEqual(whole, first + second)

        // A connection that went quiet is made anew, and what was kept stays.
        Thread.sleep(forTimeInterval: 0.3)
        XCTAssertGreaterThan(recorder.silence, 0.25)
        recorder.refresh()
        wait { recorder.buffer.status.bytes == Int64((first.count + second.count) * 2) }
        XCTAssertEqual(recorder.buffer.status.bytes, Int64((first.count + second.count) * 2))
        XCTAssertEqual(recorder.state, .recording)

        // The wrong address gets nothing.
        let wrong = try XCTUnwrap(LiveRecorder(door.url.deletingLastPathComponent().appendingPathComponent("x.ts"), folder: home.appendingPathComponent(UUID().uuidString), limit: 128 << 20))
        wait { wrong.state != .opening }
        XCTAssertEqual(wrong.state, .failed)
        wrong.stop()
        recorder.stop()
        door.stop()
        source.close()
        XCTAssertFalse(FileManager.default.fileExists(atPath: folder.path))
        XCTAssertNil(LiveRecorder(door.url, limit: 1 << 20))
    }

    private func match(_ league: String, _ away: Int, _ home: Int, id: String = "1", state: Game.State = .live, networks: [String] = []) -> Game {
        func side(_ name: String, _ short: String, _ score: Int) -> Side {
            Side(team: Team(league: league, teamID: short, name: name, short: short), score: "\(score)", record: nil, winner: false, periods: [])
        }
        return Game(league: League.at(league)!, eventID: id, title: "", start: Date(), state: state, status: "", away: side("Cincinnati Bengals", "Bengals", away),
                    home: side("Indianapolis Colts", "Colts", home), networks: networks, venue: nil, note: nil)
    }

    func testBigPlays() {
        var log = BigPlays()
        log.take(match("football/nfl", 7, 10), now: 100) // Tuned in late: nothing to go back to.
        log.take(match("football/nfl", 7, 10), now: 200)
        XCTAssertTrue(log.all.isEmpty)
        log.take(match("football/nfl", 13, 10), now: 300)
        XCTAssertEqual(log.all.map(\.title), ["Bengals touchdown"])
        XCTAssertEqual(log.all[0].at, 265)
        log.take(match("football/nfl", 14, 10), now: 360) // The kick belongs to it.
        XCTAssertEqual(log.all.map(\.score), ["Bengals 14, Colts 10"])
        log.take(match("football/nfl", 14, 13), now: 900)
        XCTAssertEqual(log.all.last?.title, "Colts field goal")
        log.take(match("football/nfl", 14, 19), now: 1500)
        log.take(match("football/nfl", 14, 13), now: 1560) // Overturned.
        XCTAssertEqual(log.all.map(\.title), ["Bengals touchdown", "Colts field goal"])
        log.take(match("football/nfl", 16, 13), now: 2500)
        XCTAssertEqual(log.all.last?.title, "Bengals safety")

        // Nothing is given away before it has been watched.
        XCTAssertEqual(log.shown(watched: 300, oldest: 0).count, 0)
        XCTAssertEqual(log.shown(watched: 311, oldest: 0).count, 1)
        XCTAssertEqual(log.shown(watched: 9999, oldest: 300).count, 2)

        // The next game on the same channel starts afresh.
        log.take(match("football/nfl", 21, 0, id: "2"), now: 4000)
        XCTAssertEqual(log.all.count, 3)

        var court = BigPlays()
        for (i, score) in [(2, 0), (4, 0), (4, 5), (6, 5), (6, 20), (21, 20), (21, 21), (23, 21), (23, 24)].enumerated() {
            court.take(match("basketball/nba", score.0, score.1), now: Double(i) * 60)
        }
        XCTAssertEqual(court.all.map(\.title), ["Colts take the lead", "Bengals take the lead", "Colts take the lead", "Bengals take the lead", "Colts take the lead"])
        var diamond = BigPlays()
        diamond.take(match("baseball/mlb", 0, 0), now: 0)
        diamond.take(match("baseball/mlb", 3, 0), now: 60)
        diamond.take(match("baseball/mlb", 3, 1), now: 120)
        XCTAssertEqual(diamond.all.map(\.title), ["Bengals 3 runs", "Colts run"])
    }

    func testGameOnScreen() {
        func channel(_ title: String) -> Playable { Playable(kind: .live, streamID: 1, title: title, fileExtension: "ts") }
        func show(_ title: String, _ summary: String? = nil) -> Programme { Programme(title: title, summary: summary, start: Date(), end: Date().addingTimeInterval(9000)) }
        let game = match("football/nfl", 0, 0, networks: ["CBS"])
        let other = match("basketball/nba", 0, 0, id: "2", state: .final, networks: ["CBS"])
        func found(_ c: String, _ p: Programme?, _ games: [Game]? = nil) -> String? { GameFinder.game(on: channel(c), showing: p, of: games ?? [game, other])?.id }
        XCTAssertEqual(found("Whatever", show("NFL Football", "Bengals at Colts, from Indianapolis")), game.id)
        XCTAssertEqual(found("NFL 03: Bengals vs Colts", nil), game.id)
        XCTAssertEqual(found("US: CBS 2 New York", show("NFL Football")), game.id)
        XCTAssertEqual(found("US: CBS 2 New York", nil), game.id)
        // Something else is on, another network, or no telling which of two.
        XCTAssertNil(found("US: CBS 2 New York", show("60 Minutes")))
        XCTAssertNil(found("US: FOX 5 New York", show("NFL Football")))
        XCTAssertNil(found("US: CBS 2 New York", show("NFL Football"), [game, match("football/nfl", 0, 0, id: "3", networks: ["CBS"])]))
    }

    func testListCache() {
        let cache = ListCache(folder: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        XCTAssertNil(cache.read("a", as: [Playable].self))
        XCTAssertEqual(cache.size, 0)
        let list = [Playable(kind: .live, streamID: 7, title: "ABC é", fileExtension: "ts", guideID: "abc.us", group: "1")]
        cache.write(list, "http://tv.example.com|me|1", at: day("2026-12-26T21:30:00Z"))
        let back = cache.read("http://tv.example.com|me|1", as: [Playable].self)
        XCTAssertEqual(back?.list, list)
        XCTAssertEqual(back?.saved, day("2026-12-26T21:30:00Z"))
        // Another name, or another kind of list, is something else. No address ends up in a file name.
        XCTAssertNil(cache.read("http://tv.example.com|me|2", as: [Playable].self))
        XCTAssertNil(cache.read("http://tv.example.com|me|1", as: [[String]].self))
        XCTAssertFalse(try! FileManager.default.contentsOfDirectory(atPath: cache.folder.path).joined().contains("example"))
        XCTAssertGreaterThan(cache.size, 50)
        cache.clear()
        XCTAssertNil(cache.read("http://tv.example.com|me|1", as: [Playable].self))
    }

    func testAccents() {
        XCTAssertEqual(Accent.all.count, 36)
        XCTAssertEqual(Set(Accent.all.map(\.name)).count, 36)
        for accent in Accent.all {
            // Words on it can be read, and it stands out from the graphite around it.
            XCTAssertGreaterThan(accent.contrast, 4.5, accent.name)
            XCTAssertGreaterThan((accent.light + 0.05) / 0.08, 3, accent.name)
        }
        XCTAssertEqual(Accent.named("Something old").name, "White")
        XCTAssertEqual(Preferences().accent, "White")
        XCTAssertTrue(Preferences().introSound)
        XCTAssertEqual((try? decode(#"{"launchLook":"wheel"}"#) as Preferences)?.launchLook, .behind)
        XCTAssertEqual((try? decode(#"{"launchLook":"letter"}"#) as Preferences)?.launchLook, .letter)
        // Switching Animations off leaves the launch animation alone.
        var calm = Preferences()
        calm.animations = false
        XCTAssertTrue(calm.introduces(still: false))
        XCTAssertFalse(calm.introduces(still: true))
        calm.intro = false
        XCTAssertFalse(calm.introduces(still: false))
        XCTAssertFalse(Preferences().accentOutline)
        XCTAssertEqual(Preferences().nameLook, .white)
        XCTAssertEqual((try? decode(#"{"shieldLook":"round"}"#) as Preferences)?.shieldLook, .edge)
        var chosen = Preferences()
        chosen.titleLook = .tiles; chosen.menuStyle = .pill; chosen.shieldLook = .behind
        chosen.oneLook()
        XCTAssertEqual(chosen.titleLook, .shelves)
        XCTAssertEqual(chosen.menuStyle, .drop)
        XCTAssertEqual(chosen.shieldLook, .edge)
        chosen.menuStyle = .strip
        chosen.oneLook()
        XCTAssertEqual(chosen.menuStyle, .strip)
        XCTAssertEqual((try? decode(#"{"nameLook":"plaid"}"#) as Preferences)?.nameLook, .white)
    }

    func testLivePlace() {
        var place = LivePlace()
        place.start(at: 0, live: true)
        // At live the player runs a little behind what arrives, and that counts as live.
        for i in 1...20 { place.follow(Double(i) / 2, start: 0, end: Double(i) / 2 + 3) }
        XCTAssertEqual(place.position, 10, accuracy: 0.001)
        XCTAssertEqual(place.edge, place.position, accuracy: 0.001)
        // Paused: live moves on without the viewer.
        place.atLive = false
        for i in 1...10 { place.follow(nil, start: 0, end: 13 + Double(i)) }
        XCTAssertEqual(place.edge - place.position, 10, accuracy: 0.001)
        // A jump in the clock is no time watched, and what is gone is gone.
        place.follow(5000, start: 0, end: 23)
        place.follow(5001, start: 2, end: 24)
        XCTAssertEqual(place.position, 11, accuracy: 0.001)
        XCTAssertEqual(place.oldest, 2)
        // Going back doesn't change how far was watched.
        place.start(at: 4, live: false)
        place.follow(0.5, start: 2, end: 24.5)
        XCTAssertEqual(place.position, 4.5, accuracy: 0.001)
        XCTAssertEqual(place.watched, 11, accuracy: 0.001)
        place.follow(.nan, start: 2, end: 25)
        XCTAssertEqual(place.position, 4.5, accuracy: 0.001)
    }

    func testPlaceFromAPlayer() {
        var place = LivePlace()
        place.put(100, oldest: 40, edge: 100, atLive: true)
        XCTAssertEqual([place.position, place.oldest, place.edge, place.watched], [100, 40, 100, 100])
        // Gone back: live moves on, and what was watched stays watched.
        place.put(60, oldest: 41, edge: 130, atLive: false)
        XCTAssertEqual([place.position, place.oldest, place.edge, place.watched], [60, 41, 130, 100])
        XCTAssertFalse(place.atLive)
        // The viewer is never outside of what there is.
        place.put(30, oldest: 41, edge: 20, atLive: false)
        XCTAssertEqual([place.oldest, place.edge], [30, 30])
    }

    func testEngine() throws {
        XCTAssertEqual(Preferences().engine, .aether)
        XCTAssertTrue(PlayEngine.aether.usesAether && !PlayEngine.vlc.usesAether)
        var chosen = Preferences()
        chosen.engine = .vlc
        XCTAssertEqual(try JSONDecoder().decode(Preferences.self, from: JSONEncoder().encode(chosen)).engine, .vlc)
        XCTAssertEqual(Preferences().filmEngine, .aether)
        chosen.filmEngine = .vlc
        XCTAssertEqual(try JSONDecoder().decode(Preferences.self, from: JSONEncoder().encode(chosen)).filmEngine, .vlc)
        XCTAssertEqual(try JSONDecoder().decode(Preferences.self, from: Data(#"{"titleEngine":"vlc"}"#.utf8)).filmEngine, .aether)
        // Settings from before there was a choice, and from a version with more to choose from.
        XCTAssertEqual(try JSONDecoder().decode(Preferences.self, from: Data("{}".utf8)).engine, .aether)
        XCTAssertEqual(try JSONDecoder().decode(Preferences.self, from: Data(#"{"engine":"automatic"}"#.utf8)).engine, .aether)
        XCTAssertEqual(["h264", "hevc", "mpeg2video", "ac3", "eac3", "mp2"].map(StreamFacts.codec(named:)),
                       ["H.264", "HEVC", "MPEG-2", "Dolby Digital", "Dolby Digital Plus", "MPEG audio"])
    }

    func testNewVersion() {
        XCTAssertTrue(NewVersion.isNewer("3.3.10", than: "3.3.9"))
        XCTAssertFalse(NewVersion.isNewer("3.3.9", than: "3.3.9"))
        XCTAssertTrue(NewVersion.isNewer("4.0", than: "3.9.9"))
        let list = Data(#"[{"tag_name":"v3.3.31","body":"- Second\r\n- Third\r\n\r\nBuilt by Kaden Ward.","prerelease":false,"draft":false},{"tag_name":"failed-32","body":"x","prerelease":true,"draft":false},{"tag_name":"v3.3.33","body":"- First\n","prerelease":false,"draft":false},{"tag_name":"v3.3.30","body":null,"prerelease":false,"draft":false}]"#.utf8)
        XCTAssertEqual(NewVersion.parse(list, running: "3.3.30"), NewVersion(name: "3.3.33", notes: ["First", "Second", "Third"]))
        XCTAssertEqual(NewVersion.parse(list, running: "3.3.31")?.notes, ["First"])
        XCTAssertNil(NewVersion.parse(list, running: "3.3.33"))
        XCTAssertNil(NewVersion.parse(Data("{}".utf8), running: "1"))
        let dev = Data(#"[{"tag_name":"v4.0.80","body":"- Newest","prerelease":true,"draft":false},{"tag_name":"v4.0.79","body":"- Newer","prerelease":true,"draft":false},{"tag_name":"v4.0.73","body":"- Old","prerelease":false,"draft":false}]"#.utf8)
        XCTAssertNil(NewVersion.parse(dev, running: "4.0.73"))
        XCTAssertEqual(NewVersion.parse(dev, running: "4.0.79"), NewVersion(name: "4.0.80", notes: ["Newest"]))
        XCTAssertEqual(NewVersion.notes(dev, for: "4.0.79"), ["Newer"])
        XCTAssertEqual(NewVersion.notes(list, for: "3.3.31"), ["Second", "Third"])
    }

    func testScrub() {
        // Left is back, a slow finger is exact and a flick goes far.
        XCTAssertEqual(Scrub.seconds(moved: -1900, speed: 0), -90, accuracy: 0.001)
        XCTAssertLessThan(Scrub.seconds(moved: 100, speed: 300), 6)
        XCTAssertGreaterThan(Scrub.seconds(moved: 1900, speed: 9000), 600)
        XCTAssertLessThanOrEqual(Scrub.seconds(moved: 1900, speed: 1e9), 900)
        // In a film a flick goes by its length, and a short clip never goes slower than a slow finger.
        XCTAssertEqual(Scrub.seconds(moved: -1900, speed: 300, of: 7200), -60, accuracy: 0.001)
        XCTAssertEqual(Scrub.seconds(moved: 1900, speed: 1e9, of: 7200), 2400, accuracy: 0.001)
        XCTAssertLessThan(Scrub.seconds(moved: 1900, speed: 2000, of: 7200), Scrub.seconds(moved: 1900, speed: 4000, of: 7200))
        XCTAssertEqual(Scrub.seconds(moved: 1900, speed: 1e9, of: 60), 60, accuracy: 0.001)
        XCTAssertEqual([Scrub.delta(760), Scrub.delta(-30), Scrub.delta(0)], ["+12:40", "−00:30", "+00:00"])
    }

    func testBackup() throws {
        let account = Account(server: "http://tv.example:80", username: "secretuser", password: "secretpass")
        var home = Household()
        home.add(name: "Robin", kids: true, id: "robin")
        home.edit("robin") { $0.photo = Data([1, 2, 3]) }
        home.setPin("1234")
        var prefs = Preferences()
        prefs.movies = true
        prefs.extraGuide = "http://tv.example/xmltv.php?username=secretuser&password=secretpass"
        var lib = Library()
        lib.toggleFavourite(Playable(kind: .live, streamID: 7, title: "ESPN HD", art: nil, fileExtension: "", rating: nil))
        var backup = Backup(household: home, preferences: prefs)
        backup.shelves = [Backup.shelf(account, "robin", lib)]
        let file = try backup.file(), text = String(decoding: file, as: UTF8.self)
        for secret in ["secretuser", "secretpass", "tv.example", "1234"] { XCTAssertFalse(text.contains(secret), secret) }

        let back = try XCTUnwrap(Backup.read(file))
        XCTAssertTrue(back.preferences.movies)
        XCTAssertEqual(back.shelves[0].library, lib)
        XCTAssertEqual(Backup.owner(of: back.shelves[0], among: [account]), account)
        let moved = Account(server: "http://new.example", username: "secretuser", password: "x")
        XCTAssertEqual(Backup.owner(of: back.shelves[0], among: [moved]), moved)
        XCTAssertNil(Backup.owner(of: back.shelves[0], among: [Account(server: "http://tv.example:80", username: "other", password: "x")]))

        var now = Household()
        now.setPin("9876")
        let restored = Household(restoring: back.household, over: now)
        XCTAssertEqual(restored.profiles.map(\.id), ["main", "robin"])
        XCTAssertEqual(restored.profiles[1].photo, Data([1, 2, 3]))
        XCTAssertEqual(restored.pin, "9876")

        // Not ours, or tampered with.
        XCTAssertNil(Backup.read(Data("{}".utf8)))
        XCTAssertNil(Backup.read(Data(text.replacingOccurrences(of: "\"Thor\"", with: "\"Loki\"").utf8)))
        let odd: Household = try decode(#"{"profiles":[{"id":"../x","name":"A"},{"id":"k","name":"K","kids":true},{"id":"k","name":"Twin"}],"activeID":"gone"}"#)
        let safe = Household(restoring: odd, over: now)
        XCTAssertEqual(safe.profiles.map(\.id), ["k"])
        XCTAssertFalse(safe.profiles[0].kids)
        XCTAssertEqual(safe.activeID, "k")
    }

    func testSmallPrint() {
        XCTAssertEqual(SmallPrint.parts("US News"), [.init(text: "US News", look: .normal)])
        XCTAssertEqual(SmallPrint.parts("SPORT ᴿᴬᵂ ⁶⁰ᶠᵖˢ"), [.init(text: "SPORT ", look: .normal), .init(text: "RAW", look: .raised), .init(text: " ", look: .normal), .init(text: "60fps", look: .raised)])
        XCTAssertEqual(SmallPrint.parts("ᴠɪᴘ ◉"), [.init(text: "VIP", look: .small), .init(text: " ◉", look: .normal)])
        XCTAssertTrue(SmallPrint.isRare("◉"))
        for one in "Aéñ–Жⱽᴿ𝗦Ｈ" { XCTAssertFalse(SmallPrint.isRare(one)) }
        XCTAssertEqual(SmallPrint.parts("𝗦𝗣𝗢𝗥𝗧 ＨＤ"), [.init(text: "SPORT HD", look: .normal)])
        XCTAssertEqual(SmallPrint.parts("AR| قنوات 🇦🇪"), [.init(text: "AR| قنوات 🇦🇪", look: .normal)])
    }
}

final class KeptTitleTests: XCTestCase {
    func testMoviesAndShowsComeBackFromDisk() throws {
        var show = Series(id: 4, title: "Fargo", art: "a.jpg", plot: "Snow", rating: "8.9", group: "2", source: "x")
        show.genre = "Crime"
        show.year = 2014
        show.added = 99
        let movie = Playable(kind: .movie, streamID: 7, title: "Heat", fileExtension: "mkv")
        let back = try JSONDecoder().decode([KeptTitle].self, from: JSONEncoder().encode([KeptTitle(show), KeptTitle(movie)]))
        XCTAssertEqual(back[0].series, show)
        XCTAssertNil(back[0].movie)
        XCTAssertEqual(back[1].movie, movie)
        XCTAssertNil(back[1].series)
    }
}
