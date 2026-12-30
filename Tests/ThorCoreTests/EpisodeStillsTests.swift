import XCTest
@testable import ThorCore

final class EpisodeStillsTests: XCTestCase {
    private func episode(_ id: Int, _ season: Int, _ title: String, _ day: String?) -> Episode {
        Episode(id: id, number: id, season: season, title: title, plot: nil, duration: nil, art: nil, fileExtension: "", released: day)
    }

    func testMatchesByNameThenDay() {
        let data = Data("""
        [{"name":"Enter Naruto!","airdate":"2002-10-03","image":{"original":"a"}},
         {"name":"My Name Is Konohamaru!","airdate":"2002-10-10","image":{"original":"b"}},
         {"name":"Episode 3","airdate":"2002-10-17","image":null}]
        """.utf8)
        let seasons = [Season(number: 1, episodes: [episode(1, 1, "Enter: Naruto", nil), episode(2, 1, "Another name", "2002-10-10"),
                                                    episode(3, 1, "Episode 3", "2002-10-17"), episode(4, 1, "Not there", "2003-01-01")])]
        XCTAssertEqual(EpisodeStills.match(seasons, data), [1: "a", 2: "b"])
        XCTAssertNil(EpisodeStills.find("12/../x"))
    }
}
