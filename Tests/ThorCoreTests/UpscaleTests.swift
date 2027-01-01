import XCTest
@testable import ThorCore

final class UpscaleTests: XCTestCase {
    typealias Upscale = PlayerSettings.Upscale

    private func settings(_ text: String) throws -> PlayerSettings { try JSONDecoder().decode(PlayerSettings.self, from: Data(text.utf8)) }

    func testLevels() {
        XCTAssertEqual(PlayerSettings().upscale, .off)
        // The engine counts the same way, see EnginePlayer.Upscale.
        XCTAssertEqual(Upscale.allCases.map(\.step), [0, 1, 2, 3])
        XCTAssertEqual(Upscale.allCases.map { Upscale(step: $0.step) }, Upscale.allCases)
        XCTAssertEqual(Upscale(step: 9), .off)
        XCTAssertEqual(Upscale.allCases.map(\.lower), [.off, .off, .light, .balanced])
        XCTAssertLessThan(Upscale.light, .strong)
        XCTAssertEqual(Upscale.strong.next, .off)
    }

    /// It used to be a switch.
    func testReadsWhatItWas() throws {
        XCTAssertEqual(try settings(#"{"upscale":true}"#).upscale, .light)
        XCTAssertEqual(try settings(#"{"upscale":false}"#).upscale, .off)
        XCTAssertEqual(try settings(#"{"upscale":"strong"}"#).upscale, .strong)
        XCTAssertEqual(try settings(#"{"upscale":"from the future"}"#).upscale, .off)
        XCTAssertEqual(try settings("{}").upscale, .off)
        var set = PlayerSettings()
        set.upscale = .balanced
        XCTAssertEqual(try JSONDecoder().decode(PlayerSettings.self, from: JSONEncoder().encode(set)).upscale, .balanced)
        // It must not send a channel to VLC, which can't do it.
        XCTAssertFalse(set.wantsVLC)
        set.resetPicture()
        XCTAssertEqual(set.upscale, .off)
    }

    func testWhatIsLeftAsItIs() {
        XCTAssertNil(Upscale.refusal(onAether: true, range: nil, width: 1280, lines: 720))
        XCTAssertNil(Upscale.refusal(onAether: true, range: nil, width: 1920, lines: 1080))
        XCTAssertNil(Upscale.refusal(onAether: true, range: nil, width: 0, lines: 0), "Nothing is known while it opens")
        XCTAssertNotNil(Upscale.refusal(onAether: true, range: nil, width: 3840, lines: 2160))
        XCTAssertNotNil(Upscale.refusal(onAether: true, range: nil, width: 2560, lines: 1080))
        XCTAssertTrue(Upscale.refusal(onAether: true, range: nil, width: 1280, lines: 720, atmos: true)?.contains("Atmos") == true)
        XCTAssertNotNil(Upscale.refusal(onAether: false, range: nil, width: 1280, lines: 720))
        for range in ["HDR10", "HLG", "Dolby Vision"] {
            XCTAssertTrue(Upscale.refusal(onAether: true, range: range, width: 1920, lines: 1080)?.contains(range) == true)
        }
    }

    func testOnlyLiveChannels() {
        func one(_ kind: Playable.Kind) -> Playable { Playable(kind: kind, streamID: 7, title: "x", fileExtension: "ts") }
        XCTAssertTrue(one(.live).takesUpscale)
        XCTAssertEqual(one(.live).upscale(.strong), .strong)
        XCTAssertEqual(one(.live).upscale(.off), .off)
        var past = one(.live)
        past.past = Past(start: Date(timeIntervalSince1970: 0), end: Date(timeIntervalSince1970: 3600))
        var recording = one(.live)
        recording.source = Recording.mark
        for other in [one(.movie), one(.episode), one(.series), past, recording] {
            XCTAssertFalse(other.takesUpscale)
            XCTAssertEqual(other.upscale(.strong), .off)
        }
    }

    func testWords() {
        func words(_ asked: Upscale, _ running: Int?, _ refusal: String? = nil, settled: Bool = true) -> String {
            Upscale.words(asked: asked, running: running, refusal: refusal, settled: settled)
        }
        XCTAssertEqual(words(.strong, 3, "No"), "No")
        // From off, a channel that was opened without it starts again, and the row says so before it is clicked.
        XCTAssertTrue(Upscale.words(asked: .off, running: nil, refusal: nil, settled: true, restarts: true).contains("again"))
        XCTAssertFalse(words(.off, nil).contains("again"))
        XCTAssertEqual(words(.strong, nil, settled: false), "Starts in a moment")
        XCTAssertEqual(words(.strong, nil), "Can't be done on this channel")
        XCTAssertTrue(words(.strong, 1).hasPrefix("Light"))
        XCTAssertTrue(words(.light, 0).hasPrefix("Only scaled up"))
        XCTAssertEqual(words(.balanced, 2), words(.strong, 3))
    }

    func testPace() {
        // 60 a second: more than 18 left out in five seconds, three times in a row.
        var pace = UpscalePace()
        XCTAssertFalse(pace.falls(at: 0, dropped: 0, frames: 60))
        XCTAssertFalse(pace.falls(at: 5, dropped: 30, frames: 60))
        XCTAssertFalse(pace.falls(at: 7, dropped: 90, frames: 60), "Not every look counts")
        XCTAssertFalse(pace.falls(at: 10, dropped: 90, frames: 60))
        XCTAssertTrue(pace.falls(at: 15, dropped: 120, frames: 60))
        XCTAssertFalse(pace.falls(at: 20, dropped: 150, frames: 60), "It counts anew after a step")

        // A hiccup now and then is the connection.
        pace = UpscalePace()
        XCTAssertFalse((0...20).contains { pace.falls(at: Double($0) * 5, dropped: $0 / 2 * 40, frames: 60) })
        // Just under the limit, for good.
        pace = UpscalePace()
        XCTAssertFalse((0...20).contains { pace.falls(at: Double($0) * 5, dropped: $0 * 18, frames: 60) })
        // The count begins anew with another channel, and isn't always there.
        pace = UpscalePace()
        XCTAssertFalse(pace.falls(at: 0, dropped: 500, frames: 60))
        XCTAssertFalse(pace.falls(at: 5, dropped: 600, frames: 60))
        XCTAssertFalse(pace.falls(at: 10, dropped: 3, frames: 60))
        XCTAssertFalse(pace.falls(at: 15, dropped: nil, frames: 60))
        XCTAssertFalse(pace.falls(at: 20, dropped: 900, frames: nil))
    }
}
