import XCTest

/// Photographs the iPhone and iPad app's pages on Apple's simulator, with the free films and made-up games of the "demo" login.
/// Only for the Pictures job, to look for what is cut off, overlapping or out of line.
final class PhoneShots: XCTestCase {
    private let app = XCUIApplication(bundleIdentifier: "com.kadenfreezie.odintv")

    override func setUp() { continueAfterFailure = true }

    private func pause(_ seconds: Double) { Thread.sleep(forTimeInterval: seconds) }

    @MainActor private func shoot(_ name: String) {
        print("TOUR \(name): \(app.state == .runningForeground ? "running" : "NOT RUNNING")")
        let device = ProcessInfo.processInfo.environment["SIMULATOR_DEVICE_NAME"] ?? ""
        let kind = device.contains("iPad") ? "ipad" : "iphone"
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "/tmp/shots/\(kind)-\(name).png"))
    }

    /// Taps the first button of that name, when there is one.
    @discardableResult
    @MainActor private func tap(_ name: String, wait: Double = 2) -> Bool {
        let button = app.buttons[name].firstMatch
        guard button.waitForExistence(timeout: 5), button.isHittable else {
            print("TOUR no button \(name)")
            return false
        }
        button.tap()
        pause(wait)
        return true
    }

    @MainActor private func start() {
        XCUIDevice.shared.orientation = .portrait
        app.launchArguments = ["-phoneToured", "YES"]
        app.launch()
        pause(7)
        let server = app.textFields["Server or M3U link"]
        guard server.exists else { return }
        shoot("sign-in")
        server.tap()
        server.typeText("demo\n")
        pause(15)
    }

    @MainActor func test1Pages() {
        start()
        shoot("home")
        app.swipeUp()
        pause(1)
        shoot("home-lower")
        tap("Live TV", wait: 4)
        shoot("live")
        if tap("Guide", wait: 4) {
            shoot("guide")
            tap("List")
        } else if tap("List") {
            shoot("live-list")
        }
        tap("Sports", wait: 6)
        shoot("sports")
        app.swipeUp()
        pause(1)
        shoot("sports-lower")
        if tap("Movies & TV", wait: 5) { shoot("titles") }
        tap("Search", wait: 3)
        shoot("search")
    }

    @MainActor func test2Settings() {
        start()
        tap("Home")
        guard tap("Settings") else { return }
        shoot("settings")
        for place in ["Home", "Player", "Picture", "Guide", "Connection", "Sports", "Movies", "Playlist", "Appearance", "Profiles", "About"] {
            // The tiles' names start with these; the Home tab behind the sheet can't be hit.
            let tiles = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", place)).allElementsBoundByIndex
            guard let tile = tiles.last(where: { $0.isHittable }) else { print("TOUR no tile \(place)"); continue }
            tile.tap()
            pause(1.5)
            shoot("settings-\(place.lowercased())")
            app.navigationBars.buttons.element(boundBy: 0).tap()
            pause(1)
        }
    }

    @MainActor func test3Player() {
        start()
        tap("Live TV", wait: 4)
        let row = app.cells.firstMatch
        guard row.waitForExistence(timeout: 8) else { print("TOUR no channel"); return }
        row.tap()
        pause(10)
        shoot("player")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3)).tap()
        pause(0.8)
        shoot("player-buttons")
        XCUIDevice.shared.orientation = .landscapeLeft
        pause(2)
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3)).tap()
        pause(0.8)
        shoot("player-wide")
        XCUIDevice.shared.orientation = .portrait
    }

    @MainActor func test4Wide() {
        start()
        XCUIDevice.shared.orientation = .landscapeLeft
        pause(2)
        for (tab, name) in [("Home", "home"), ("Live TV", "live"), ("Sports", "sports")] {
            tap(tab, wait: 4)
            shoot("wide-\(name)")
        }
        XCUIDevice.shared.orientation = .portrait
    }
}
