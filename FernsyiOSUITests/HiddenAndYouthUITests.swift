import XCTest

/// Settings › Ausgeblendet and Jugendschutz on iPhone and iPad (tv-ios-hidden-and-youth-protection
/// 4.3), on the demo server: a hidden category (Sports, 3) comes back from the page; a category
/// treated as adult (IPTV_TESTADULTCATEGORIES) is listed as detected and shows once the setting
/// is on.
final class HiddenAndYouthUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    private func launch(_ extra: [String: String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment = ["FERNSY_NO_KEYCHAIN": "1", "IPTV_SERVER": "https://fernsy-demo.mobilistics.workers.dev",
                                 "IPTV_USER": "demo", "IPTV_PASS": "demo"].merging(extra) { $1 }
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        XCUIDevice.shared.orientation = .portrait
        return app
    }

    private func wait(_ timeout: TimeInterval, _ condition: () -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if condition() { return true }
            Thread.sleep(forTimeInterval: 0.3)
        }
        return condition()
    }

    private func shot(_ name: String, _ app: XCUIApplication) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    /// A tab by title (tab bar on iPhone, tab bar or sidebar on iPad).
    private func tab(_ name: String, _ app: XCUIApplication) -> XCUIElement {
        let bar = app.tabBars.buttons[name].firstMatch
        return bar.waitForExistence(timeout: 30) ? bar : app.buttons.matching(NSPredicate(format: "label == %@", name)).firstMatch
    }

    /// Settings: its tab on iPad, the gear on Start on iPhone.
    private func openSettings(_ app: XCUIApplication) {
        if UIDevice.current.userInterfaceIdiom == .phone {
            tab("Start", app).tap()
            let gear = app.buttons["start.settings"]
            XCTAssertTrue(gear.waitForExistence(timeout: 15), "no Settings button on Start")
            gear.tap()
        } else {
            // The iPad's floating tab bar pages when the tabs do not fit: Settings may sit under
            // the next page, partly covered by Search.
            let next = app.buttons["Next Page"]
            if next.exists && next.isHittable { next.tap(); Thread.sleep(forTimeInterval: 1) }
            tab("Settings", app).tap()
        }
    }

    private func liveChannel(_ id: Int, _ app: XCUIApplication) -> XCUIElement { app.buttons["channel.\(id)"] }

    func testHiddenCategoryComesBack() {
        let app = launch(["IPTV_TESTHIDE": "category:3"])
        tab("Live TV", app).tap()
        XCTAssertTrue(liveChannel(102, app).waitForExistence(timeout: 30), "no channel list:\n\(app.debugDescription)")
        XCTAssertFalse(liveChannel(105, app).exists, "a channel of the hidden category is listed")

        openSettings(app)
        let row = app.buttons["settings.hidden"]
        XCTAssertTrue(row.waitForExistence(timeout: 10), "no Hidden row:\n\(app.debugDescription)")
        row.tap()
        let category = app.buttons["hidden.category.3"]
        XCTAssertTrue(category.waitForExistence(timeout: 10), "the hidden category is not listed:\n\(app.debugDescription)")
        shot("hidden-items", app)
        category.tap()
        XCTAssertTrue(app.staticTexts["hidden.empty"].waitForExistence(timeout: 5) || wait(5) { !category.exists },
                      "the category is still listed after showing it")

        tab("Live TV", app).tap()
        XCTAssertTrue(liveChannel(105, app).waitForExistence(timeout: 10), "the category's channels did not come back")
    }

    func testYouthProtectionShowsAdultCategories() {
        let app = launch(["IPTV_TESTADULTCATEGORIES": "3"])
        tab("Live TV", app).tap()
        XCTAssertTrue(liveChannel(102, app).waitForExistence(timeout: 30), "no channel list:\n\(app.debugDescription)")
        XCTAssertFalse(liveChannel(105, app).exists, "a channel of the adult category is listed by default")

        openSettings(app)
        let row = app.buttons["settings.youth"]
        XCTAssertTrue(row.waitForExistence(timeout: 10), "no Youth Protection row:\n\(app.debugDescription)")
        row.tap()
        XCTAssertTrue(app.descendants(matching: .any)["youth.detected.3"].waitForExistence(timeout: 10),
                      "the adult category is not listed:\n\(app.debugDescription)")
        let toggle = app.switches["youth.showAdult"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 5), "no setting")
        // The switch itself, not the row's label: a tap on the row's middle does not flip it on iPad.
        toggle.switches.firstMatch.exists ? toggle.switches.firstMatch.tap() : toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
        XCTAssertTrue(wait(5) { (toggle.value as? String) == "1" }, "the setting did not turn on")
        shot("youth-on", app)

        tab("Live TV", app).tap()
        XCTAssertTrue(liveChannel(105, app).waitForExistence(timeout: 10), "the adult category's channels did not appear without a restart")
    }
}
