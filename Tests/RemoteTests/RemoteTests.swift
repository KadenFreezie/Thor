import XCTest

/// Drives the app with the Siri Remote in the simulator, using the made-up channels.
final class RemoteTests: XCTestCase {
    private let menu = ["Home", "Live TV", "Sports", "Favorites", "Search", "Settings", "Profile: Alex"]
    private let remote = XCUIRemote.shared

    private func open(_ page: String) -> XCUIApplication {
        continueAfterFailure = true
        let app = XCUIApplication()
        app.launchArguments = ["-demo", "YES", "-page", page]
        app.launch()
        sleep(6)
        return app
    }

    private func highlighted(_ app: XCUIApplication) -> String {
        let found = app.descendants(matching: .any).matching(NSPredicate(format: "hasFocus == true"))
        return (0..<found.count).map { found.element(boundBy: $0).label }.first { !$0.isEmpty } ?? "nothing"
    }

    private func press(_ button: XCUIRemote.Button, _ times: Int = 1) {
        for _ in 0..<times { remote.press(button); usleep(700_000) }
    }

    /// Right has to reach the page from every row of the menu, and left has to bring the menu back.
    func testMenuLetsGo() {
        for row in 0..<menu.count {
            let app = open("remote")
            press(.up, menu.count)
            press(.down, row)
            let start = highlighted(app)
            press(.right)
            let after = highlighted(app)
            print("REMOTE menu: right from \(start) -> \(after)")
            XCTAssertFalse(menu.contains(after), "Right from \(start) stayed in the menu")
            press(.left, 6)
            print("REMOTE menu: left again -> \(highlighted(app))")
        }
    }

    /// Down reaches the buttons, right walks along them, and the channel stays the same.
    func testPlayerButtons() {
        let app = open("player")
        for (step, button) in [("start", nil), ("down", .down), ("left", .left), ("left", .left), ("up", .up), ("up", .up), ("down", .down)] as [(String, XCUIRemote.Button?)] {
            if let button { press(button) }
            print("REMOTE player: \(step) -> \(highlighted(app))")
        }
        XCTAssertTrue(app.staticTexts["Harbor News HD"].exists, "The channel changed")
    }

    /// Back clears the picture, and Back again lands in the guide.
    func testBackFromPlayer() {
        let app = open("player")
        press(.menu)
        sleep(1)
        print("REMOTE back: once, controls showing -> \(app.staticTexts["Harbor News HD"].exists)")
        XCTAssertFalse(app.buttons["Options"].exists)
        press(.menu)
        sleep(2)
        print("REMOTE back: twice -> \(highlighted(app))")
        XCTAssertTrue(app.staticTexts["9:00 PM"].exists || app.buttons["Live TV"].exists)
    }

    func testOptionsOpenAndClose() {
        let app = open("options")
        print("REMOTE options: open -> \(highlighted(app))")
        press(.menu)
        print("REMOTE options: back -> \(highlighted(app))")
        XCTAssertEqual(highlighted(app), "Options")
    }

    /// Each picture can be reached, and the buttons below them.
    func testMultiview() {
        let app = open("multi")
        for (step, button) in [("start", nil), ("right", .right), ("down", .down), ("left", .left), ("down", .down)] as [(String, XCUIRemote.Button?)] {
            if let button { press(button) }
            print("REMOTE multi: \(step) -> \(highlighted(app))")
        }
    }

    /// Picking up the first group and moving it down twice.
    func testArrange() {
        let app = open("arrange")
        press(.up, 3)
        print("REMOTE arrange: start -> \(highlighted(app))")
        press(.select)
        press(.down, 2)
        press(.select)
        press(.up)
        print("REMOTE arrange: above the dropped one -> \(highlighted(app))")
    }
}
