import XCTest
@testable import ThorCore

/// Titles of a Jellyfin server, which can be in several of its groups and have a place in each.
final class TitleShelfTests: XCTestCase {
    private func one(_ id: Int, _ title: String, series: Bool = false, added: Int = 0, _ spots: [String: Int]) -> TitleFacts {
        var facts = TitleFacts(id: "\(series ? "series" : "movie")-\(id)", title: title, year: 2020, genre: "Drama", rating: "7", added: added, isSeries: series, group: nil, groupName: nil, now: 2026)
        for (group, place) in spots { facts.spots[TitleFilter.mark(group, series: series)] = place }
        return facts
    }

    private var all: [TitleFacts] {
        [one(1, "Low Tide", added: 30, ["a": 2, "b": 0]), one(2, "Night Freight", added: 10, ["a": 0]), one(3, "Northbound", added: 20, ["a": 1]),
         one(4, "Signal Nine", series: true, ["a": 0])]
    }

    func testGroupsOfAServer() {
        let popular = TitleFilter.mark("a", series: false)
        XCTAssertEqual(TitleFilter(sort: .listed, group: popular).pick(all), [1, 2, 0])
        XCTAssertEqual(TitleFilter(sort: .added, group: popular).pick(all), [0, 2, 1])
        XCTAssertEqual(TitleFilter(group: TitleFilter.mark("b", series: false)).pick(all), [0])
        // A library with both has the same name for each, and they stay apart.
        XCTAssertEqual(TitleFilter(group: TitleFilter.mark("a", series: true)).pick(all), [3])
        XCTAssertEqual(TitleFilter(sort: .listed).pick(all), [0, 1, 2, 3])
    }

    func testShelvesByGroup() {
        let groups = [(id: TitleFilter.mark("a", series: false), name: "Popular"), (id: TitleFilter.mark("b", series: false), name: "New"),
                      (id: TitleFilter.mark("a", series: true), name: "popular"), (id: TitleFilter.mark("c", series: true), name: "Empty")]
        let shelves = TitleShelf.plan(all, kind: .all, groups: groups, byGroup: true)
        XCTAssertEqual(shelves.map(\.name), ["Popular · movies", "popular · TV shows", "New"])
        XCTAssertEqual(shelves.map(\.places), [[1, 2, 0], [3], [0]])
        // "View all" shows the same in the same order.
        XCTAssertEqual(shelves[0].filter.pick(all), [1, 2, 0])
        // Without it, a provider's page is as before.
        XCTAssertEqual(TitleShelf.plan(all, kind: .movies, groups: groups).map(\.name).first, "Recently added")
    }

    func testOrderOfTheMenu() {
        XCTAssertEqual(MenuPart.whole([.live, .live]), [.live, .search, .home, .sports, .favorites, .recordings, .discover, .movies])
        // Recordings is hidden and keeps its place.
        let shown: [MenuPart] = [.search, .home, .live, .sports, .favorites, .discover, .movies]
        XCTAssertEqual(MenuPart.moved(.movies, to: 1, among: shown, in: []), [.search, .movies, .home, .live, .sports, .recordings, .favorites, .discover])
        XCTAssertEqual(MenuPart.moved(.search, to: 99, among: shown, in: []).last, .search)
        XCTAssertEqual(MenuPart.moved(.recordings, to: 0, among: shown, in: []), MenuPart.allCases)
    }

    func testOrderOfSearchResults() {
        XCTAssertEqual(SearchPart.whole([]), [.live, .movies, .series])
        XCTAssertEqual(HomePart.whole([.games, .games]).count, HomePart.allCases.count)
        XCTAssertEqual(HomePart.moved(.favorites, to: 99, in: []).last, .favorites)
        XCTAssertEqual(HomePart.moved(.games, to: 0, in: []).prefix(2), [.games, .resume])
        XCTAssertEqual(SearchPart.whole([.series, .series]), [.series, .live, .movies])
        XCTAssertEqual(SearchPart.moved(.movies, to: 0, in: [.live, .movies, .series]), [.movies, .live, .series])
        XCTAssertEqual(SearchPart.moved(.live, to: 2, in: [.live, .movies, .series]), [.series, .movies, .live])
        XCTAssertEqual(SearchPart.moved(.live, to: 9, in: [.live, .movies, .series]), [.live, .movies, .series])
    }

    func testLinkToLists() {
        XCTAssertEqual(ListLink.clean(" lists.example/abc/manifest.json "), "https://lists.example/abc")
        XCTAssertEqual(ListLink.clean("other://lists.example/abc/manifest.json"), "https://lists.example/abc")
        XCTAssertEqual(ListLink.clean("http://nas.local:7000/"), "http://nas.local:7000")
        XCTAssertNil(ListLink.clean("hello"))
        let page = Data(#"{"name":"Mine","resources":["catalog","stream"],"catalogs":[{"type":"movie","id":"a/b","name":"Popular"},{"type":"series","id":"c","name":"Popular"},{"type":"movie","id":"s","name":"Find","extra":[{"name":"search","isRequired":true}]},{"type":"tv","id":"t","name":"Channels"},{"type":"movie","id":"g","name":"New","extra":[{"name":"genre","isRequired":false}]}]}"#.utf8)
        guard let link = ListLink.read(page, address: "https://lists.example/abc") else { return XCTFail("not read") }
        XCTAssertEqual(link.lists.map(\.id), ["a/b", "c", "g"])
        XCTAssertEqual(link.lists.map { $0.title(among: link.lists) }, ["Popular movies", "Popular TV shows", "New"])
        XCTAssertEqual(link.page(of: link.lists[0])?.absoluteString, "https://lists.example/abc/catalog/movie/a%2Fb.json")
        XCTAssertFalse(link.key(link.lists[0]).contains("example"))
        XCTAssertNil(ListLink.read(Data("<html>".utf8), address: "https://lists.example"))
        let titles = ListLink.titles(Data(#"{"metas":[{"id":"1","type":"movie","name":"Low Tide","releaseInfo":"2024"},{"id":"2","type":"anime.series","name":"Kite","year":2020},{"id":"1","type":"movie","name":"Low Tide"},{"id":"3"}]}"#.utf8), type: "movie")
        XCTAssertEqual(titles.map(\.name), ["Low Tide", "Kite"])
        XCTAssertEqual(titles.map(\.year), [2024, 2020])
        XCTAssertEqual(titles.map(\.isSeries), [false, true])
    }

    func testOwnAndSimklLists() {
        XCTAssertEqual(TraktList.own(Data(#"[{"name":"Rainy days","ids":{"trakt":5}}]"#.utf8))?.map(\.path), ["users/me/lists/5/items/movie,show"])
        let mixed = Data(#"[{"type":"movie","movie":{"title":"Low Tide","ids":{"trakt":7}}},{"type":"show","show":{"title":"Kite","ids":{"trakt":7}}}]"#.utf8)
        XCTAssertEqual(TraktList.titles(mixed, series: false).map(\.isSeries), [false, true])
        XCTAssertEqual(SimklList.stamp(Data(#"{"all":"2026-01-01T00:00:00Z"}"#.utf8)), "2026-01-01T00:00:00Z")
        XCTAssertEqual(SimklList.titles(Data("{}".utf8)), [])
        let planned = Data(#"{"movies":[{"added_to_watchlist_at":"2026-01-01","movie":{"title":"Low Tide","year":2024,"ids":{"simkl":1}}}],"anime":[{"added_to_watchlist_at":"2026-02-01","show":{"title":"Kite","ids":{"simkl":2}}}]}"#.utf8)
        XCTAssertEqual(SimklList.titles(planned)?.map(\.name), ["Kite", "Low Tide"])
        XCTAssertEqual(SimklList.titles(planned)?.map(\.isSeries), [true, false])
    }

    func testTraktLists() {
        let wrapped = Data(#"[{"watchers":3,"movie":{"title":"Low Tide","year":2024,"ids":{"trakt":7},"images":{"poster":["pictures.example/a.webp"]}}},{"watchers":1}]"#.utf8)
        XCTAssertEqual(TraktList.titles(wrapped, series: false), [ListedTitle(name: "Low Tide", year: 2024, isSeries: false, mark: "trakt:7", art: "https://pictures.example/a.webp")])
        XCTAssertEqual(TraktList.titles(Data(#"[{"title":"Kite","year":2020,"ids":{"trakt":8}}]"#.utf8), series: true).map(\.name), ["Kite"])
    }

    func testGenreRows() {
        XCTAssertEqual(GenreRow.allCases.map { $0.path(series: true) }, ["shows/popular", "shows/trending", "shows/popular"])
        let fresh = GenreRow.fresh.query(.science, now: 2026)
        XCTAssertEqual(fresh.first { $0.0 == "genres" }?.1, "science-fiction")
        XCTAssertEqual(fresh.first { $0.0 == "years" }?.1, "2025-2026")
        XCTAssertNil(GenreRow.popular.query(.drama, now: 2026).first { $0.0 == "years" })
    }

    func testAnimeStaysInItsPlaces() {
        let kite = TitleFacts(id: "1", title: "Kite", year: 2020, genre: "Animation", rating: "9", added: nil, isSeries: false, group: "movies|anime", groupName: "Anime", now: 2026)
        let shelves = TitleShelf.plan([kite], kind: .all, groups: [(id: "movies|anime", name: "Anime")], anime: ["1"])
        XCTAssertFalse(shelves.contains { $0.filter.genre == nil && $0.filter.group == nil })
        XCTAssertFalse(TitleFilter().keeps(kite, ["1"]))
        XCTAssertTrue(TitleFilter(genre: .animation).keeps(kite, ["1"]))
        XCTAssertTrue(TitleFilter(group: "movies|anime").keeps(kite, ["1"]))
    }

    func testAnime() {
        XCTAssertTrue(Anime.names("Anime most watched this week"))
        XCTAssertTrue(Anime.names("EN | ANIME"))
        XCTAssertFalse(Anime.names("Animation"))
        XCTAssertFalse(Anime.names("Films animés"))
        XCTAssertFalse(Anime.names(nil))
        XCTAssertTrue(Anime.fits(genres: ["Animation", "Drama"], countries: ["Japan"]))
        XCTAssertFalse(Anime.fits(genres: ["Animation"], countries: ["United States of America"]))
        XCTAssertFalse(Anime.fits(genres: ["Drama"], countries: ["Japan"]))
        let trending = Data(#"[{"show":{"title":"Kite","year":2020,"ids":{"trakt":8},"genres":["animation","anime"],"country":"jp"}},{"show":{"title":"Low Tide","ids":{"trakt":9},"genres":["drama"]}}]"#.utf8)
        XCTAssertEqual(TraktList.titles(trending, series: true).map(\.isAnime), [true, false])
        XCTAssertEqual(ListLink.titles(Data(#"{"metas":[{"id":"kitsu:1","type":"series","name":"Kite"},{"id":"tt1","type":"series","name":"Low Tide"}]}"#.utf8), type: "series").map(\.isAnime), [true, false])
    }

    func testFindingListedTitles() {
        let index = ListIndex([(name: "EN - Low Tide (2010) 4K", year: nil, isSeries: false), (name: "Low Tide", year: 2024, isSeries: false),
                               (name: "Low Tide", year: 2024, isSeries: true), (name: "Kite", year: nil, isSeries: true)])
        func place(_ name: String, _ year: Int?, _ series: Bool) -> Int? { index.place(of: ListedTitle(name: name, year: year, isSeries: series, mark: "", art: nil)) }
        XCTAssertEqual(place("Low Tide", 2010, false), 0)
        XCTAssertEqual(place("Low tide!", 2025, false), 1)
        XCTAssertEqual(place("Low Tide", 2024, true), 2)
        XCTAssertEqual(place("Kite", 2020, true), 3)
        XCTAssertNil(place("Low Tide", 1990, false))
        XCTAssertNil(place("Kite", 2020, false))
    }
}
