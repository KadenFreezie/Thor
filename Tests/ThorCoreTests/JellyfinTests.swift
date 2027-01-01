import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import ThorCore

final class JellyfinTests: XCTestCase {
    private func json(_ text: String) -> Data { Data(text.utf8) }
    private func item(_ text: String) throws -> JellyfinItem { try JSONDecoder().decode(JellyfinItem.self, from: json(text)) }
    private func client(_ server: String = "https://media.example.com/jellyfin/u/me") -> JellyfinClient {
        JellyfinClient(JellyfinLogin(server: server, serverID: "s", serverName: "Home", userID: "u1", userName: "Alex", token: "k+1", catalogs: false), device: "d", version: "4")
    }

    func testAddresses() {
        XCTAssertEqual(JellyfinServer.addresses(" https://media.example.com/ "), ["https://media.example.com"])
        XCTAssertEqual(JellyfinServer.addresses("https://media.example.com/web/index.html#!/home"), ["https://media.example.com"])
        XCTAssertEqual(JellyfinServer.addresses("https://media.example.com/jellyfin/u/me"), ["https://media.example.com/jellyfin/u/me"])
        XCTAssertEqual(JellyfinServer.addresses("media.example.com"), ["https://media.example.com", "http://media.example.com", "http://media.example.com:8096"])
        XCTAssertEqual(JellyfinServer.addresses("nas.local:8096"), ["http://nas.local:8096", "https://nas.local:8096"])
        XCTAssertEqual(JellyfinServer.addresses("127.0.0.1"), ["http://127.0.0.1", "https://127.0.0.1", "http://127.0.0.1:8096"])
        XCTAssertEqual(JellyfinServer.addresses("  "), [])
    }

    func testServer() {
        let plain = JellyfinServer.read(json(#"{"ServerName":"Home","Version":"10.10.3","Id":"abc"}"#), address: "http://nas.local")
        XCTAssertEqual(plain, JellyfinServer(address: "http://nas.local", id: "abc", name: "Home", version: "10.10.3", catalogs: false))
        XCTAssertEqual(JellyfinServer.read(json(#"{"ServerName":"Home","Version":"10.10.3","Id":"abc","aiostreams":{}}"#), address: "a")?.catalogs, true)
        XCTAssertNil(JellyfinServer.read(json("<html></html>"), address: "a"))
        XCTAssertEqual(JellyfinPerson.list(json(#"[{"Id":"1","Name":"Alex","HasPassword":false},{"Name":"nobody"}]"#)), [JellyfinPerson(id: "1", name: "Alex", hasPassword: false)])
    }

    func testRequests() throws {
        let made = try XCTUnwrap(client().request("/Items", [("SearchTerm", "tom + jerry & co"), ("Genres", nil)]))
        XCTAssertEqual(made.url?.absoluteString, "https://media.example.com/jellyfin/u/me/Items?SearchTerm=tom%20%2B%20jerry%20%26%20co")
        XCTAssertEqual(made.value(forHTTPHeaderField: "Authorization"), #"MediaBrowser Client="Thor", Device="Apple TV", DeviceId="d", Version="4", Token="k+1""#)
        XCTAssertFalse(JellyfinError.unreachable.localizedDescription.contains("media.example.com"))
    }

    func testMovie() throws {
        let movie = try item(#"""
        {"Id":"AB-12","Type":"Movie","Name":"The Long Orbit","Overview":"One.<br>Two <i>three</i>.","ProductionYear":2021,"DateCreated":"2024-02-29T01:02:03.0000000Z","Genres":["Drama","War"],
         "CommunityRating":7.84,"OfficialRating":"PG-13","RunTimeTicks":66000000000,"ProviderIds":{"Tmdb":"603"},"ImageTags":{"Primary":"p1","Logo":"l1"},"BackdropImageTags":["b1"],
         "Taglines":["Far."],"People":[{"Name":"Anna Low","Id":"9","Role":"Kim","Type":"Actor","PrimaryImageTag":"f"},{"Name":"Ben Marsh","Id":"8","Type":"Director"}],
         "UserData":{"PlaybackPositionTicks":12000000000,"Played":false,"IsFavorite":true},
         "MediaSources":[{"Id":"x","MediaStreams":[{"Type":"Video","Width":3840,"Height":1600,"VideoRangeType":"HDR10"},{"Type":"Audio","Channels":6}]}]}
        """#)
        XCTAssertEqual(movie.overview, "One.\nTwo three.")
        XCTAssertEqual(movie.added, 1_709_168_523)
        XCTAssertEqual(movie.badges, ["4K", "HDR", "5.1"])
        XCTAssertEqual(movie.position, 1200)
        XCTAssertTrue(movie.favorite)
        let playable = try XCTUnwrap(movie.playable("~j1", group: "~j1/7"))
        XCTAssertEqual(playable.remote, "AB-12")
        XCTAssertEqual(playable.art, "jellyfin:AB-12/Primary?tag=p1")
        XCTAssertEqual(playable.rating, "7.8")
        XCTAssertFalse(playable.isStream)
        XCTAssertEqual(playable.id, "movie-\(JellyfinItem.number("ab12"))@~j1")
        XCTAssertLessThan(playable.streamID, 1 << 53)
        // Nothing of it is lost in a list on disk.
        XCTAssertEqual(try JSONDecoder().decode(Playable.self, from: JSONEncoder().encode(playable)), playable)
        let extra = movie.extra
        XCTAssertEqual(extra.minutes, 110)
        XCTAssertEqual(extra.directors, ["Ben Marsh"])
        XCTAssertEqual(extra.cast, [CastMember(name: "Anna Low", role: "Kim", photo: "jellyfin:9/Primary?tag=f")])
        XCTAssertNil(movie.series("~j1"))
    }

    func testEpisodes() throws {
        let page = try JSONDecoder().decode(JellyfinPage.self, from: json(#"""
        {"Items":[
          {"Id":"e2","Type":"Episode","Name":"Two","IndexNumber":2,"ParentIndexNumber":1,"SeriesId":"s1","SeriesName":"Low Tide","SeriesPrimaryImageTag":"sp","UserData":{"Played":true}},
          {"Id":"e1","Type":"Episode","Name":"One","IndexNumber":1,"ParentIndexNumber":1,"SeriesId":"s1","SeriesName":"Low Tide"},
          {"Id":"e3","Type":"Episode","Name":"Soon","IndexNumber":3,"ParentIndexNumber":1,"SeriesId":"s1","LocationType":"Virtual"},
          {"Name":"broken"}],"TotalRecordCount":9}
        """#))
        XCTAssertEqual(page.total, 9)
        let seasons = JellyfinItem.seasons(page.items)
        XCTAssertEqual(seasons.map(\.number), [1])
        XCTAssertEqual(seasons.first?.episodes.map(\.title), ["One", "Two"])
        XCTAssertEqual(seasons.first?.episodes.map(\.played), [false, true])
        let direct = try XCTUnwrap(page.items[0].playable("~j1"))
        XCTAssertEqual(direct.subtitle, "S1 E2 · Two")
        // The same episode has the same ID from its show's page and from the list to continue.
        var show = Series(id: JellyfinItem.number("s1"), title: "Low Tide", art: nil, source: "~j1")
        show.remote = "s1"
        let listed = try XCTUnwrap(seasons.first?.episodes[1].playable(of: show))
        XCTAssertEqual(listed.id, direct.id)
        XCTAssertEqual(listed.series, direct.series)
        XCTAssertEqual(listed.show, "s1")
        XCTAssertEqual(try JSONDecoder().decode(JellyfinPage.self, from: json(#"[{"Id":"a","Type":"Movie"}]"#)).items.count, 1)
    }

    func testPoints() throws {
        let half = try item(#"{"Id":"e1","Type":"Episode","Name":"One","IndexNumber":1,"SeriesId":"s1","SeriesName":"A","RunTimeTicks":18000000000,"UserData":{"PlaybackPositionTicks":6000000000}}"#)
        let next = try item(#"{"Id":"e2","Type":"Episode","Name":"Two","IndexNumber":2,"SeriesId":"s1","SeriesName":"A"}"#)
        let other = try item(#"{"Id":"f1","Type":"Episode","Name":"Pilot","IndexNumber":1,"SeriesId":"s2","SeriesName":"B"}"#)
        let points = JellyfinItem.points(resume: [half], next: [next, other], "~j1")
        XCTAssertEqual(points.map(\.item.title), ["A", "B"])
        XCTAssertEqual(points.map(\.seconds), [600, 0])
        XCTAssertEqual(points[0].duration, 1800)
    }

    func testSeen() throws {
        let page = try JSONDecoder().decode(JellyfinPage.self, from: json(#"""
        {"Items":[
          {"Id":"m1","Type":"Movie","Name":"The Long Orbit","UserData":{"Played":true}},
          {"Id":"m2","Type":"Movie","Name":"Half","UserData":{"Played":false,"PlaybackPositionTicks":6000000000}},
          {"Id":"e1","Type":"Episode","Name":"One","SeriesId":"s1","UserData":{"Played":true}},
          {"Id":"e2","Type":"Episode","Name":"Two","SeriesId":"s1","UserData":{"Played":true}},
          {"Id":"e3","Type":"Episode","Name":"Of no show","UserData":{"Played":true}}]}
        """#))
        XCTAssertEqual(JellyfinItem.seen(page.items, "~j1"), ["movie-\(JellyfinItem.number("m1"))@~j1", "series-\(JellyfinItem.number("s1"))@~j1"])
    }

    func testArt() {
        JellyfinArt.use(nil)
        XCTAssertNil(JellyfinArt.address("jellyfin:a/Primary?tag=x", width: 400))
        XCTAssertEqual(JellyfinArt.address("https://example.com/a.jpg", width: 400), "https://example.com/a.jpg")
        JellyfinArt.use("https://media.example.com/me")
        XCTAssertEqual(JellyfinArt.address("jellyfin:a/Primary?tag=x", width: 400), "https://media.example.com/me/Items/a/Images/Primary?maxWidth=400&quality=90&tag=x")
        JellyfinArt.use(nil)
    }

    func testSources() throws {
        let answer = JellyfinSource.read(json(#"""
        {"PlaySessionId":"p1","MediaSources":[
          {"Id":"v1","Name":"Remux\nBig","Size":12400000000,"RequiredHttpHeaders":{"User-Agent":"X"},"MediaStreams":[
            {"Type":"Video","Width":1920,"Height":1080,"VideoRangeType":"DOVIWithHDR10"},
            {"Type":"Subtitle","Language":"ger","DisplayTitle":"German","DeliveryMethod":"External","DeliveryUrl":"/Videos/i/v1/Subtitles/3/0/Stream.srt"},
            {"Type":"Subtitle","Language":"eng","DisplayTitle":"English","DeliveryMethod":"External","DeliveryUrl":"/jellyfin/u/me/Videos/i/v1/Subtitles/4/0/Stream.srt?ApiKey=q"},
            {"Type":"Subtitle","Language":"eng","DisplayTitle":"Inside","DeliveryMethod":"Embed"}]},
          {"Id":"v2","TranscodingUrl":"/videos/i/master.m3u8?api_key=1"}]}
        """#))
        XCTAssertEqual(answer.session, "p1")
        XCTAssertEqual(answer.sources.map(\.name), ["Remux · Big", "Version 2"])
        let first = answer.sources[0], server = client()
        XCTAssertEqual(first.facts, "1080p · Dolby Vision · 12.4 GB")
        XCTAssertEqual(first.headers["user-agent"], "X")
        XCTAssertEqual(first.texts(.english).map(\.name), ["English", "German"])
        XCTAssertEqual(first.texts(.automatic, most: 1).map(\.name), ["German"])
        XCTAssertEqual(server.address(of: first, item: "i", session: "p1")?.absoluteString,
                       "https://media.example.com/jellyfin/u/me/Videos/i/stream?static=true&mediaSourceId=v1&playSessionId=p1&deviceId=d&ApiKey=k%2B1")
        XCTAssertEqual(server.address(of: first.texts[1])?.absoluteString, "https://media.example.com/jellyfin/u/me/Videos/i/v1/Subtitles/4/0/Stream.srt?ApiKey=q")
        XCTAssertEqual(server.address(of: first.texts[0])?.path, "/jellyfin/u/me/Videos/i/v1/Subtitles/3/0/Stream.srt")
        XCTAssertNil(server.address(of: first, item: "i", session: nil, converted: true))
        XCTAssertEqual(server.address(of: answer.sources[1], item: "i", session: nil, converted: true)?.absoluteString, "https://media.example.com/jellyfin/u/me/videos/i/master.m3u8?api_key=1")
        XCTAssertTrue(JellyfinSource.read(json(#"{"ErrorCode":"NoCompatibleStream","MediaSources":[{"Id":"stand-in"}]}"#)).sources.isEmpty)
    }

    func testCatalogSources() throws {
        let answer = JellyfinSource.read(json(#"""
        {"PlaySessionId":"p","MediaSources":[
          {"Id":"title","Type":"Default","Name":"label","MediaStreams":[{"Type":"Video","Width":3840,"Height":2160}],
           "aiostreams":{"id":"own1","name":"Fast\n2160p","description":"BluRay  \n\n 12 GB","addon":"One","bingeGroup":"g"}},
          {"Id":"own2","Type":"Default","aiostreams":{"id":"own2","name":"Slow","addon":""}},
          {"Id":"n","Type":"Placeholder","Name":"x","aiostreams":{"name":"Two","description":"Timed\nout"}}]}
        """#))
        // The first one has the title's ID in the list, and its own beside it.
        XCTAssertEqual(answer.sources.map(\.id), ["own1", "own2"])
        XCTAssertEqual(answer.sources[0].name, "Fast · 2160p")
        XCTAssertEqual(answer.sources[0].about, "BluRay\n12 GB")
        XCTAssertEqual(answer.sources.map(\.finder), ["One", nil])
        XCTAssertEqual(answer.sources.map(\.sharpness), ["4K", nil])
        // What only says something is never played.
        XCTAssertEqual(answer.notes, ["Two: Timed · out"])
    }

    func testCatalogQuestions() {
        let plain = client().question(from: 0, convert: false)
        XCTAssertNil(plain["AllVersions"])
        XCTAssertNil(plain["MediaSourceId"])
        let list = client().question(from: 0, convert: false, .list(again: false))
        XCTAssertEqual(list["AllVersions"] as? Bool, true)
        XCTAssertEqual(list["SkipSubtitles"] as? Bool, true)
        XCTAssertNil(list["Refresh"])
        XCTAssertEqual(client().question(from: 0, convert: false, .list(again: true))["Refresh"] as? Bool, true)
        let one = client().question(from: 0, convert: false, .one("own1"))
        XCTAssertEqual(one["MediaSourceId"] as? String, "own1")
        XCTAssertNil(one["SkipSubtitles"])
    }

    func testMarks() {
        let marks = EpisodeMarks.jellyfin(json(#"{"Items":[{"Type":"Intro","StartTicks":300000000,"EndTicks":900000000},{"Type":"Outro","StartTicks":24000000000,"EndTicks":0},{"Type":"Commercial","StartTicks":0}]}"#))
        XCTAssertEqual(marks.parts, [EpisodeMarks.Part(kind: .intro, start: 30, end: 90), EpisodeMarks.Part(kind: .credits, start: 2400, end: nil)])
    }

    func testBeat() {
        var beat = JellyfinBeat()
        let start = Date(timeIntervalSince1970: 0)
        XCTAssertNil(beat.next("a", .stopped, now: start))
        XCTAssertEqual(beat.next("a", .playing, now: start), .start)
        XCTAssertNil(beat.next("a", .playing, now: start + 5))
        XCTAssertEqual(beat.next("a", .playing, now: start + 11), .progress)
        XCTAssertEqual(beat.next("a", .paused, now: start + 12), .progress)
        XCTAssertNil(beat.next("a", .paused, now: start + 40))
        XCTAssertEqual(beat.next("a", .playing, now: start + 41), .progress)
        XCTAssertEqual(beat.next("a", .stopped, now: start + 42), .stop)
        XCTAssertNil(beat.next("a", .stopped, now: start + 43))
    }
}

final class ServerLiveTests: XCTestCase {
    func testGroupsAndChannels() {
        let groups = ServerLive.groups(["Sports", "News"])
        XCTAssertEqual(groups.map(\.name), ["Server · All channels", "Server · Sports", "Server · News"])
        XCTAssertNil(ServerLive.genre(of: groups[0].id))
        XCTAssertEqual(ServerLive.genre(of: groups[1].id), "Sports")
        XCTAssertTrue(ServerLive.owns(groups[2].id))
        XCTAssertFalse(ServerLive.owns("~1a2b3c4d/12"))
        XCTAssertEqual(ServerLive.id("server:abc"), "abc")
        XCTAssertNil(ServerLive.id("https://example.com/server:abc"))
    }

    func testProgrammes() {
        let list = ServerLive.programmes(Data("""
        {"Items": [{"Name": "Later", "StartDate": "2027-01-01T11:00:00.000Z", "EndDate": "2027-01-01T12:00:00.000Z"},
                   {"Name": "Now", "Overview": "x", "StartDate": "2027-01-01T10:00:00.0000000Z", "EndDate": "2027-01-01T11:00:00Z"},
                   {"Name": "No end", "StartDate": "2027-01-01T10:00:00Z"}]}
        """.utf8))
        XCTAssertEqual(list.map(\.title), ["Now", "Later"])
        XCTAssertEqual(list[0].end, list[1].start)
    }
}
