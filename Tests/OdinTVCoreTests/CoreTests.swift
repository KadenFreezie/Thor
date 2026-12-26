import XCTest
@testable import OdinTVCore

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
        XCTAssertEqual(["US: News HD", "Sport 4K", "Movies FHD", "HDTV Shop", "Kids"].map(Quality.of), ["HD", "4K", "FHD", nil, nil])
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
        let p: Preferences = try decode(#"{"buffer":"long"}"#)
        XCTAssertEqual(p.buffer, .long)
        XCTAssertTrue(p.autoplayNext)
    }

    func testLibrary() {
        var lib = Library()
        let film = Playable(kind: .movie, streamID: 1, title: "F", fileExtension: "mkv")
        lib.progress(film, seconds: 30, duration: 1000); XCTAssertNil(lib.resumeSeconds(film))
        lib.progress(film, seconds: 500, duration: 1000); XCTAssertEqual(lib.resumeSeconds(film), 500)
        lib.progress(film, seconds: 990, duration: 1000); XCTAssertNil(lib.resumeSeconds(film))
        lib.toggleFavourite(film); XCTAssertTrue(lib.isFavourite(film))
        lib.toggleFavourite(film); XCTAssertFalse(lib.isFavourite(film))
        XCTAssertEqual(Clock.text(3725), "1:02:05")
        XCTAssertEqual((1...6).map(Reconnect.delay), [1, 2, 4, 8, 8, 8])
    }
}
