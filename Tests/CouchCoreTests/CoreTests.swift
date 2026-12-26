import XCTest
@testable import CouchCore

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
