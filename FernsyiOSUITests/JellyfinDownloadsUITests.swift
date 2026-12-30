import XCTest

/// Jellyfin downloads on iPhone and iPad (jellyfin-offline-downloads 5.1–5.5) with the local test
/// Jellyfin (scripts/jellyfin-test-server.sh, skipped without it): downloading a film and a season,
/// playing offline, signing out, the server's permission, the space check and a download that
/// finishes in the background. Every launch starts without downloads (JF_DOWNLOADS_RESET);
/// JF_DOWNLOAD_ALLQUALITIES offers 720p for the small fixture files; JF_TESTOFFLINE=later lets the
/// debug tool set_offline take the test Jellyfin away after downloading.
final class JellyfinDownloadsUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    private func jellyfinRunning() -> Bool {
        var request = URLRequest(url: URL(string: "http://127.0.0.1:8097/System/Info/Public")!)
        request.timeoutInterval = 3
        let done = DispatchSemaphore(value: 0)
        var ok = false
        URLSession.shared.dataTask(with: request) { _, response, _ in
            ok = (response as? HTTPURLResponse)?.statusCode == 200
            done.signal()
        }.resume()
        _ = done.wait(timeout: .now() + 5)
        return ok
    }

    private func launch(user: String = "fixture", reset: Bool = true, _ extra: [String: String] = [:]) -> XCUIApplication {
        let app = XCUIApplication()
        var env = ["FERNSY_NO_KEYCHAIN": "1", "IPTV_SERVER": "", "JF_SERVER": "http://127.0.0.1:8097",
                   "JF_USER": user, "JF_PASS": "\(user)-pass", "IPTV_MCP": "1", "IPTV_MCPTOKEN": "test",
                   "JF_DOWNLOAD_ALLQUALITIES": "1", "JF_TESTOFFLINE": "later"]
        if reset { env["JF_DOWNLOADS_RESET"] = "1" }
        app.launchEnvironment = env.merging(extra) { $1 }
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        XCUIDevice.shared.orientation = .portrait
        return app
    }

    private func wait(_ timeout: TimeInterval, _ condition: () -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if condition() { return true }
            Thread.sleep(forTimeInterval: 0.5)
        }
        return condition()
    }

    private func shot(_ name: String, _ app: XCUIApplication) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    /// Calls a tool of the app's debug MCP server.
    @discardableResult
    private func mcp(_ tool: String, _ arguments: String = "{}") -> String {
        var request = URLRequest(url: URL(string: "http://127.0.0.1:52326/mcp")!)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer test", forHTTPHeaderField: "Authorization")
        request.httpBody = Data(#"{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"\#(tool)","arguments":\#(arguments)}}"#.utf8)
        let done = DispatchSemaphore(value: 0)
        var text = "no answer"
        URLSession.shared.dataTask(with: request) { data, _, _ in
            text = data.flatMap { String(data: $0, encoding: .utf8) } ?? "no data"
            done.signal()
        }.resume()
        _ = done.wait(timeout: .now() + 10)
        return text
    }

    private func tab(_ name: String, _ app: XCUIApplication) -> XCUIElement {
        // On iPad the tab bar and the sidebar both have the title: the first one.
        let bar = app.tabBars.buttons[name].firstMatch
        return bar.waitForExistence(timeout: 30) ? bar : app.buttons.matching(NSPredicate(format: "label == %@", name)).firstMatch
    }

    private func openJellyfin(_ app: XCUIApplication) {
        let jellyfin = tab("Jellyfin", app)
        XCTAssertTrue(jellyfin.waitForExistence(timeout: 30), "no Jellyfin tab:\n\(app.debugDescription)")
        jellyfin.tap()
    }

    /// The film or series page from the Jellyfin tab's Movies or Series view.
    private func open(_ title: String, segment: String, _ app: XCUIApplication) {
        openJellyfin(app)
        let picker = app.segmentedControls["jellyfin.view"].buttons[segment]
        XCTAssertTrue(picker.waitForExistence(timeout: 20), "no \(segment) view:\n\(app.debugDescription)")
        picker.tap()
        let card = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'jellyfin.item.' AND label CONTAINS %@", title)).firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 30), "no \(title):\n\(app.debugDescription)")
        card.tap()
    }

    private func choose(_ menu: XCUIElement, _ quality: String, _ app: XCUIApplication) {
        XCTAssertTrue(menu.waitForExistence(timeout: 20), "no download menu:\n\(app.debugDescription)")
        XCTAssertTrue(wait(20) { menu.isEnabled }, "the download menu stays disabled (no media yet?)")
        menu.tap()
        let choice = app.buttons["download.choice.\(quality)"]
        XCTAssertTrue(choice.waitForExistence(timeout: 10), "no \(quality) in the menu:\n\(app.debugDescription)")
        choice.tap()
    }

    private func downloadFilm(_ quality: String, _ app: XCUIApplication) -> XCUIElement {
        open("Fixture Film", segment: "Movies", app)
        let control = app.buttons["film.download"]
        choose(control, quality, app)
        return control
    }

    // MARK: 5.1

    func testFilmAndSeasonDownload() throws {
        try XCTSkipUnless(jellyfinRunning(), "the local test Jellyfin is not running")
        let app = launch()
        let film = downloadFilm("original", app)
        XCTAssertTrue(wait(90) { (film.value as? String) == "downloaded" }, "the film did not finish: \(film.value ?? "-")")
        shot("film-downloaded", app)
        app.navigationBars.buttons.firstMatch.tap()
        // The poster carries the downloaded mark.
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'jellyfin.item.' AND label CONTAINS 'Downloaded'")).firstMatch
            .waitForExistence(timeout: 5) || app.images["Downloaded"].exists, "no downloaded mark on the poster")

        open("Fixture Show", segment: "Series", app)
        choose(app.buttons["series.downloadSeason"], "original", app)
        let done = NSPredicate(format: "identifier BEGINSWITH 'download.' AND NOT (identifier BEGINSWITH 'download.choice') AND value == 'downloaded'")
        XCTAssertTrue(wait(120) { app.buttons.matching(done).count >= 3 }, "the season did not finish:\n\(app.debugDescription)")
        shot("season-downloaded", app)
    }

    // MARK: 5.2

    func testDownloadPlaysOffline() throws {
        try XCTSkipUnless(jellyfinRunning(), "the local test Jellyfin is not running")
        let app = launch()
        let film = downloadFilm("original", app)
        XCTAssertTrue(wait(90) { (film.value as? String) == "downloaded" }, "the film did not finish")
        XCTAssertTrue(mcp("set_offline", #"{"on":true}"#).contains("offline"), "set_offline failed")
        app.navigationBars.buttons.firstMatch.tap()
        let row = app.buttons["jellyfin.downloads"]
        for _ in 0..<4 where !row.exists { app.swipeDown() }
        XCTAssertTrue(row.waitForExistence(timeout: 10), "no Downloads row:\n\(app.debugDescription)")
        row.tap()
        let item = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'downloads.item.'")).firstMatch
        XCTAssertTrue(item.waitForExistence(timeout: 10), "the film is not listed:\n\(app.debugDescription)")
        shot("downloads-offline", app)
        item.tap()
        let state = app.descendants(matching: .any)["player.state"]
        XCTAssertTrue(wait(30) { state.exists && (state.value as? String) == "playing" }, "the download does not play offline:\n\(app.debugDescription)")
        shot("playing-offline", app)
    }

    // MARK: 5.3

    func testSignOutRemovesDownloads() throws {
        try XCTSkipUnless(jellyfinRunning(), "the local test Jellyfin is not running")
        var app = launch()
        let film = downloadFilm("original", app)
        XCTAssertTrue(wait(90) { (film.value as? String) == "downloaded" }, "the film did not finish")
        // Settings: the gear on Start on iPhone, its tab on iPad.
        if UIDevice.current.userInterfaceIdiom == .phone {
            tab("Start", app).tap()
            let gear = app.buttons["start.settings"]
            XCTAssertTrue(gear.waitForExistence(timeout: 15), "no Settings button on Start")
            gear.tap()
        } else {
            tab("Settings", app).tap()
        }
        let account = app.buttons["settings.jellyfin"]
        XCTAssertTrue(account.waitForExistence(timeout: 15), "no Jellyfin row in Settings:\n\(app.debugDescription)")
        account.tap()
        XCTAssertTrue(app.staticTexts["Storage Used"].waitForExistence(timeout: 10), "no download storage in Settings")
        app.buttons["settings.jellyfinSignOut"].tap()
        let note = app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'downloads on this device are removed'")).firstMatch
        XCTAssertTrue(note.waitForExistence(timeout: 10), "the confirmation does not name the downloads:\n\(app.debugDescription)")
        shot("sign-out-confirmation", app)
        // The dialog's button (a popover above the list on iOS 27): the topmost "Sign Out".
        app.buttons.matching(NSPredicate(format: "label == 'Sign Out'")).allElementsBoundByIndex
            .min { $0.frame.minY < $1.frame.minY }?.tap()
        Thread.sleep(forTimeInterval: 2)
        app.terminate()

        // Signed in again (same account): no downloads are left.
        app = launch(reset: false)
        openJellyfin(app)
        XCTAssertTrue(app.descendants(matching: .any)["jellyfin.state"].waitForExistence(timeout: 20))
        XCTAssertFalse(app.buttons["jellyfin.downloads"].exists, "downloads are still there after signing out")
    }

    // MARK: 5.4

    func testServerRefusesDownloads() throws {
        try XCTSkipUnless(jellyfinRunning(), "the local test Jellyfin is not running")
        let app = launch(user: "nodownload")
        open("Fixture Film", segment: "Movies", app)
        let refused = app.staticTexts["download.refused"]
        XCTAssertTrue(refused.waitForExistence(timeout: 20), "no reason shown:\n\(app.debugDescription)")
        XCTAssertFalse(app.buttons["film.download"].isEnabled, "Download is not disabled")
        shot("download-refused", app)
    }

    func testNotEnoughSpace() throws {
        try XCTSkipUnless(jellyfinRunning(), "the local test Jellyfin is not running")
        let app = launch(["JF_FREESPACE": "1000000"])
        _ = downloadFilm("original", app)
        XCTAssertTrue(app.alerts["Not Enough Space"].waitForExistence(timeout: 10), "no space message:\n\(app.debugDescription)")
        shot("not-enough-space", app)
        app.alerts.buttons["OK"].tap()
        XCTAssertEqual(app.buttons["film.download"].value as? String, "", "a download was queued anyway")
    }

    // MARK: 5.5

    func testDownloadFinishesInTheBackground() throws {
        try XCTSkipUnless(jellyfinRunning(), "the local test Jellyfin is not running")
        let app = launch()
        let film = downloadFilm("720p", app)
        XCTAssertTrue(wait(10) { ["downloading", "waiting"].contains(film.value as? String ?? "") }, "the download did not start")
        XCUIDevice.shared.press(.home)
        Thread.sleep(forTimeInterval: 40)
        app.activate()
        XCTAssertTrue(wait(60) { (film.value as? String) == "downloaded" }, "the background download did not finish: \(film.value ?? "-")")
        shot("background-downloaded", app)
    }
}
