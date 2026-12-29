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

    func testOrderOfSearchResults() {
        XCTAssertEqual(SearchPart.whole([]), [.live, .movies, .series])
        XCTAssertEqual(SearchPart.whole([.series, .series]), [.series, .live, .movies])
        XCTAssertEqual(SearchPart.moved(.movies, to: 0, in: [.live, .movies, .series]), [.movies, .live, .series])
        XCTAssertEqual(SearchPart.moved(.live, to: 2, in: [.live, .movies, .series]), [.series, .movies, .live])
        XCTAssertEqual(SearchPart.moved(.live, to: 9, in: [.live, .movies, .series]), [.live, .movies, .series])
    }
}
