import XCTest

/// Settings › Ausgeblendet and Jugendschutz on the Apple TV (tv-ios-hidden-and-youth-protection
/// 4.1, 4.2), on the demo server: a hidden category (Sports, 3) and channel (101) come back from
/// the page; a category treated as adult (IPTV_TESTADULTCATEGORIES) is listed as detected and
/// shows once "Show adult categories" is on, without a restart.
final class HiddenAndYouthUITests: FernsyUITestCase {
    private let remote = XCUIRemote.shared

    private func channel(_ id: Int, _ app: XCUIApplication) -> XCUIElement { app.buttons["channel.\(id)"] }

    /// Settings, then the row `id` focused and opened.
    private func openSettingsRow(_ id: String, _ app: XCUIApplication) {
        showTab("Settings", app)
        focus(app.buttons[id], in: app, moves: [.down], limit: 14)
        remote.press(.select)
    }

    func testHiddenItemsComeBack() {
        let app = launchDemo(["IPTV_TESTHIDE": "category:3,channel:101"])
        showTab("Live TV", app)
        XCTAssertTrue(channel(102, app).waitForExistence(timeout: 30), "no channel list:\n\(app.debugDescription)")
        XCTAssertFalse(channel(101, app).exists, "the hidden channel is listed")
        XCTAssertFalse(channel(105, app).exists, "a channel of the hidden category is listed")

        openSettingsRow("settings.hidden", app)
        let category = app.buttons["hidden.category.3"], single = app.buttons["hidden.channel.101"]
        XCTAssertTrue(category.waitForExistence(timeout: 10), "the hidden category is not listed:\n\(app.debugDescription)")
        XCTAssertTrue(single.exists, "the hidden channel is not listed")
        shot("hidden-items", app)
        focus(category, in: app, moves: [.down])
        remote.press(.select)
        XCTAssertTrue(waitUntil(5) { !category.exists }, "the category is still listed after showing it")

        focus(app.buttons["hidden.showAll"], in: app, moves: [.up])
        remote.press(.select)
        XCTAssertTrue(app.buttons["hidden.empty"].waitForExistence(timeout: 5), "Show All left entries:\n\(app.debugDescription)")
        shot("hidden-empty", app)

        remote.press(.menu)
        showTab("Live TV", app)
        XCTAssertTrue(channel(101, app).waitForExistence(timeout: 10), "the channel did not come back")
        XCTAssertTrue(channel(105, app).exists, "the category's channels did not come back")
    }

    func testYouthProtectionShowsAdultCategories() {
        // Live "Sports" (3) and the film category "New" (10), whose films come first by date added.
        let app = launchDemo(["IPTV_TESTADULTCATEGORIES": "3,10"])
        showTab("Live TV", app)
        XCTAssertTrue(channel(102, app).waitForExistence(timeout: 30), "no channel list:\n\(app.debugDescription)")
        XCTAssertFalse(channel(105, app).exists, "a channel of the adult category is listed by default")
        showTab("Movies", app)
        XCTAssertTrue(app.buttons["movie.506"].waitForExistence(timeout: 30), "no film grid:\n\(app.debugDescription)")
        XCTAssertFalse(app.buttons["movie.500"].exists, "a film of the adult category is listed by default")

        openSettingsRow("settings.youth", app)
        XCTAssertTrue(app.buttons["youth.detected.3"].waitForExistence(timeout: 10), "the adult live category is not listed:\n\(app.debugDescription)")
        XCTAssertTrue(app.buttons["youth.detected.10"].exists, "the adult film category is not listed")
        let show = app.buttons["youth.showAdult"]
        focus(show, in: app, moves: [.down, .up])
        remote.press(.select)
        XCTAssertTrue(waitUntil(5) { show.label.contains("checkmark") || show.descendants(matching: .image).count > 0 },
                      "the setting did not turn on:\n\(app.debugDescription)")
        shot("youth-on", app)

        remote.press(.menu)
        showTab("Live TV", app)
        XCTAssertTrue(channel(105, app).waitForExistence(timeout: 10), "the adult category's channels did not appear without a restart")
        showTab("Movies", app)
        XCTAssertTrue(app.buttons["movie.500"].waitForExistence(timeout: 10), "the adult category's films did not appear without a restart")
    }
}
