import XCTest
@testable import ThorCore

// Made-up add-ons, with the odd shapes real ones send.
final class AddonTests: XCTestCase {
    private func data(_ text: String) -> Data { Data(text.utf8) }

    func testManifestBothResourceForms() throws {
        let manifest = try XCTUnwrap(AddonManifest.read(data("""
        {"id": "x.meta", "name": "Made Up", "version": "1.0.0", "types": ["movie", "series"], "idPrefixes": ["tt"],
         "resources": ["catalog", {"name": "meta", "types": ["movie"]}, {"name": "stream", "types": ["anime"], "idPrefixes": ["kitsu:"]}, 7],
         "catalogs": [{"type": "movie", "id": "top", "name": "Popular", "extra": [{"name": "search"}, {"name": "skip"}, {"name": "genre", "options": ["Action"]}]},
                      {"type": "movie", "id": "top"}, {"id": "no type"}],
         "behaviorHints": {"configurable": true, "configurationRequired": "true", "something": {}}}
        """)))
        XCTAssertEqual(manifest.resources.map(\.name), ["catalog", "meta", "stream"])
        XCTAssertTrue(manifest.answers("catalog", type: "series", id: "tt1"))
        // A resource written out has numbers of its own, and none means every number.
        XCTAssertTrue(manifest.answers("meta", type: "movie", id: "kitsu:1"))
        XCTAssertFalse(manifest.answers("meta", type: "series", id: "tt1"))
        XCTAssertTrue(manifest.answers("stream", type: "anime", id: "kitsu:1"))
        XCTAssertFalse(manifest.answers("stream", type: "anime", id: "tt1"))
        XCTAssertEqual(manifest.catalogs.count, 1)
        XCTAssertTrue(manifest.catalogs[0].searches && manifest.catalogs[0].pages && manifest.catalogs[0].isRow)
        XCTAssertTrue(manifest.configurable && manifest.needsSetup)
        XCTAssertEqual(manifest.offers, ["1 list", "search", "details", "streams"])
    }

    func testCatalogsThatWantSomething() throws {
        let manifest = try XCTUnwrap(AddonManifest.read(data("""
        {"id": "x.lists", "name": "Lists", "types": "movie", "resources": ["catalog"], "catalogs": [
          {"type": "movie", "id": "a", "extra": [{"name": "search", "isRequired": true}]},
          {"type": "movie", "id": "b", "extra": [{"name": "genre", "isRequired": true, "options": ["2025", "2026"]}]},
          {"type": "movie", "id": "c", "extra": [{"name": "lastVideosIds", "isRequired": true}]},
          {"type": "movie", "id": "d", "extraSupported": ["search", "skip"], "genres": ["Drama"]},
          {"type": "tv", "id": "e", "extraRequired": ["date"]}]}
        """)))
        XCTAssertEqual(manifest.catalogs.map(\.isRow), [false, true, false, true, true])
        XCTAssertEqual(manifest.catalogs[1].picks.map(\.name), ["genre"])
        XCTAssertEqual(manifest.catalogs[2].unanswered, ["lastVideosIds"])
        XCTAssertEqual(manifest.catalogs[3].genres, ["Drama"])
        XCTAssertTrue(manifest.catalogs[4].dated)
    }

    func testNotAnAddon() {
        XCTAssertNil(AddonManifest.read(data("<html></html>")))
        XCTAssertNil(AddonManifest.read(data("[]")))
        XCTAssertNil(AddonManifest.read(data(#"{"id": "a", "name": "A web app"}"#)))
    }

    func testAddresses() {
        XCTAssertEqual(AddonAddress.clean("stremio://example.com/abc/manifest.json"), "https://example.com/abc")
        XCTAssertEqual(AddonAddress.clean(" https://example.com/configure "), "https://example.com")
        XCTAssertEqual(AddonAddress.clean("http://192.168.1.2:7000/manifest.json"), "http://192.168.1.2:7000")
        XCTAssertNil(AddonAddress.clean("hello"))
        XCTAssertEqual(AddonAddress.page("https://example.com/k", "stream", type: "series", id: "tt1:2:3")?.absoluteString,
                       "https://example.com/k/stream/series/tt1:2:3.json")
        XCTAssertEqual(AddonAddress.page("https://example.com", "catalog", type: "movie", id: "top", extra: [("search", "a & b/c"), ("skip", "100")])?.absoluteString,
                       "https://example.com/catalog/movie/top/search=a%20%26%20b%2Fc&skip=100.json")
    }

    func testTitles() throws {
        let list = AddonPage.titles(data("""
        {"metas": [{"id": "tt1", "name": "One", "poster": "https://example.com/1.jpg", "releaseInfo": "2010-2013", "imdbRating": 7.5},
                   {"id": "tt1", "name": "One again"}, {"name": "No number"}, null,
                   {"id": "kitsu:2", "type": "anime", "name": "Two", "posterShape": "square"}]}
        """), type: "movie")
        XCTAssertEqual(list.map(\.name), ["One", "Two"])
        XCTAssertEqual(list[0].year, 2010)
        XCTAssertEqual(list[0].imdb, "tt1")
        XCTAssertNil(list[1].imdb)
        XCTAssertEqual(list[1].type, "anime")

        let show = try XCTUnwrap(AddonPage.title(data("""
        {"meta": {"id": "kitsu:3", "type": "series", "name": "Show", "imdb_id": "tt3", "background": "b",
          "links": [{"name": "Drama", "category": "Genres", "url": "stremio:///"}, {"name": "A. Actor", "category": "actor", "url": "x"}],
          "trailers": [{"source": "abc", "type": "Trailer"}], "behaviorHints": {"defaultVideoId": "v"},
          "videos": [{"id": "tt3:1:1", "name": "Pilot", "season": "1", "number": 1}, {"title": "no id"}]}}
        """), type: "series"))
        XCTAssertEqual(show.genres, ["Drama"])
        XCTAssertEqual(show.cast, ["A. Actor"])
        XCTAssertEqual(show.imdb, "tt3")
        XCTAssertEqual(show.trailer, "abc")
        XCTAssertEqual(show.videos.map(\.title), ["Pilot"])
        XCTAssertEqual(show.videos[0].episode, 1)
        XCTAssertEqual(show.mainVideo, "v")
    }

    func testEveryStreamKind() {
        let streams = AddonStream.read(data("""
        {"streams": [
          {"url": "https://example.com/a.m3u8", "name": "1080p", "title": "old words", "infoHash": "x",
           "behaviorHints": {"proxyHeaders": {"request": {"User-Agent": "Z", "Origin": "o"}}, "bingeGroup": "g", "videoSize": 5, "filename": "a.mkv"},
           "subtitles": [{"id": "1", "url": "https://example.com/a.srt", "lang": "eng"}]},
          {"ytId": "abc"}, {"infoHash": "abc"}, {"url": "magnet:?xt=urn:btih:abc"},
          {"nzbUrl": "https://example.com/a.nzb", "servers": ["nntps://u:p@example.com:563/4"]},
          {"rarUrls": [{"url": "https://example.com/a.rar"}]},
          {"externalUrl": "https://example.com/page"}, {"externalUrl": "otherapp://x"},
          {"externalUrl": "stremio:///detail/series/tt1/tt1:1:2"}, {"externalUrl": "stremio:///search?search=two%20words"},
          {"name": "nothing"}, "junk"]}
        """))
        XCTAssertEqual(streams.map(\.play), [
            .web(URL(string: "https://example.com/a.m3u8")!), .youtube("abc"), .torrent, .torrent,
            .usenet(nzb: "https://example.com/a.nzb", servers: ["nntps://u:p@example.com:563/4"]), .archive,
            .page(URL(string: "https://example.com/page")!), .app(URL(string: "otherapp://x")!),
            .title(type: "series", id: "tt1", video: "tt1:1:2"), .search("two words"), .unknown,
        ])
        XCTAssertEqual(streams[0].headers, ["user-agent": "Z", "origin": "o"])
        XCTAssertEqual(streams[0].about, "old words")
        XCTAssertEqual(streams[0].family, "g")
        XCTAssertEqual(streams[0].bytes, 5)
        XCTAssertEqual(streams[0].texts.map(\.language), ["eng"])
        XCTAssertEqual(AddonStream.offered(streams).torrents, 2)
        XCTAssertEqual(AddonStream.nothing(from: "X", [streams[2]]), "X only found torrents. Set up a debrid service in it to play them.")
        XCTAssertEqual(AddonStream.nothing(from: "X", []), "X has nothing for this.")
        XCTAssertNil(AddonStream.nothing(from: "X", streams))
    }

    func testDirectoryAndTheList() {
        let found = AddonPage.addons(data("""
        {"addons": [{"transportUrl": "https://example.com/x/manifest.json", "manifest": {"id": "a", "name": "A", "resources": ["stream"]}},
                    {"manifest": {}}]}
        """))
        XCTAssertEqual(found.map(\.address), ["https://example.com/x"])

        var all: [InstalledAddon] = []
        all.add(InstalledAddon(address: "https://example.com/a", page: data("{}")))
        all.add(InstalledAddon(address: "https://example.com/b", page: data("{}")))
        all.add(InstalledAddon(address: "https://example.com/a", page: data("[]")))
        XCTAssertEqual(all.map(\.address), ["https://example.com/a", "https://example.com/b"])
        XCTAssertEqual(all[0].page, data("[]"))
        all.move(all[1].id, by: -1)
        XCTAssertEqual(all.map(\.address), ["https://example.com/b", "https://example.com/a"])
        XCTAssertFalse(all[0].id.contains("example"))
    }
}
