import XCTest

/// Works the remote slowly while the screen is recorded, for the feature video. Run by the Pictures job with "film" on.
final class Film: XCTestCase {
    private let app = XCUIApplication(bundleIdentifier: "com.kadenfreezie.odintv")
    private let remote = XCUIRemote.shared

    private func pause(_ seconds: Double) { Thread.sleep(forTimeInterval: seconds) }

    @MainActor private func press(_ buttons: XCUIRemote.Button..., every: Double = 0.7) {
        for button in buttons { remote.press(button); pause(every) }
    }

    @MainActor func testGuide() {
        app.launchArguments = ["-demo", "YES", "-page", "live"]
        app.launch()
        pause(20)  // a fresh simulator is slow to settle
        print("FILM start \(Date().timeIntervalSince1970)")
        pause(1.5)
        press(.down)
        pause(1)
        press(.down, .down, .down, .down)
        pause(1)
        press(.right, .right)
        pause(1)
        press(.down, .down)
        press(.left, .left)
        pause(2)
        print("FILM end \(Date().timeIntervalSince1970)")
        XCTAssertEqual(app.state, .runningForeground, "Thor closed by itself")
    }
}
