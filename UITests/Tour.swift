import XCTest

/// Walks through the app on the Apple TV simulator with the remote, for the README's pictures and to see that it holds up.
final class Tour: XCTestCase {
    private let app = XCUIApplication(bundleIdentifier: "com.kadenfreezie.odintv")
    private let remote = XCUIRemote.shared

    override func setUp() { continueAfterFailure = true }

    @MainActor private func open(_ page: String, wait: Double = 9) {
        app.launchArguments = ["-demo", "YES", "-page", page]
        app.launch()
        pause(wait)
    }

    private func pause(_ seconds: Double) { Thread.sleep(forTimeInterval: seconds) }

    @MainActor private func press(_ buttons: XCUIRemote.Button...) {
        for button in buttons { remote.press(button); pause(0.8) }
    }

    /// Where the highlight is, and a picture of the screen.
    @MainActor private func shoot(_ name: String) {
        let alive = app.state == .runningForeground
        let on = alive ? app.descendants(matching: .any).matching(NSPredicate(format: "hasFocus == true")).allElementsBoundByIndex.last?.label ?? "nothing" : "-"
        print("TOUR \(name): \(alive ? "running" : "NOT RUNNING"), highlight on \(on)")
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "/tmp/tour/\(name).png"))
        XCTAssertTrue(alive, "\(name): Thor closed by itself")
    }

    @MainActor func test1Home() {
        open("home", wait: 14)
        shoot("x-home-start")
        press(.right)
        shoot("home")
        press(.down, .left)
        shoot("x-home-left")
    }

    @MainActor func test2Guide() {
        open("live")
        press(.down)
        shoot("guide")
    }

    @MainActor func test3Sports() {
        open("sports")
        press(.right, .up)
        shoot("sports")
        press(.down, .down, .left)
        shoot("x-sports-left")
    }

    @MainActor func test4Columns() {
        open("leagues", wait: 3)
        shoot("x-columns-start")
        pause(6)
        shoot("x-columns-later")
        press(.right)
        shoot("x-columns-in")
        press(.down, .down)
        shoot("x-columns-down")
        press(.right, .down)
        shoot("leagues-columns")
        press(.select, .left)
        shoot("x-columns-back")
    }

    @MainActor func test5Tiles() {
        open("tiles")
        press(.right, .down, .down, .right)
        shoot("leagues-tiles")
        press(.select)
        pause(1)
        shoot("leagues-panel")
        XCTAssertTrue(app.buttons["Rugby World Cup, off"].hasFocus, "The panel has the highlight")
        press(.menu)
        shoot("x-tiles-back")
    }

    @MainActor func test6Profiles() {
        open("profiles")
        shoot("profiles")
    }

    /// The real start, without made-up content: the launch animation, once fresh and once coming back.
    @MainActor func test7Launch() {
        app.launchArguments = []
        app.launch()
        pause(1.2)
        shoot("x-launch")
        pause(8)
        remote.press(.home)
        pause(4)
        app.activate()
        _ = app.wait(for: .runningForeground, timeout: 5)
        pause(0.8)
        shoot("x-launch-again")
        pause(8)
        shoot("x-launch-after")
    }
}

/// More pages, only photographed to look for what is cut off, overlapping or out of line.
final class Checks: XCTestCase {
    private let app = XCUIApplication(bundleIdentifier: "com.kadenfreezie.odintv")

    override func setUp() { continueAfterFailure = true }

    @MainActor func testPages() {
        for page in ["search", "favorites", "recordings", "discover", "movies", "series", "detail", "game", "settings",
                     "about", "arrange", "multi", "phone", "player", "film", "options"] {
            app.launchArguments = ["-demo", "YES", "-page", page]
            app.launch()
            Thread.sleep(forTimeInterval: 10)
            print("TOUR \(page): \(app.state == .runningForeground ? "running" : "NOT RUNNING")")
            try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "/tmp/tour/check-\(page).png"))
            if ["settings", "movies", "detail"].contains(page) {
                for button in [XCUIRemote.Button.down, .down, .down] { XCUIRemote.shared.press(button); Thread.sleep(forTimeInterval: 0.8) }
                try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "/tmp/tour/check-\(page)-lower.png"))
            }
        }
    }
}
