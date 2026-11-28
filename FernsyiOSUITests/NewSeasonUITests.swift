import XCTest

/// "Recently Added" on the Jellyfin tab (jellyfin-new-season-to-series 4.3), with the local test
/// Jellyfin (scripts/jellyfin-test-server.sh, skipped without it): "Season 2" of Later Show opens
/// the series page with Season 2's episodes, not a film page for the season.
final class NewSeasonUITests: XCTestCase {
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

    func testNewSeasonOpensItsSeries() throws {
        try XCTSkipUnless(jellyfinRunning(), "the local test Jellyfin is not running")
        prepareFixture()
        let app = XCUIApplication()
        app.launchEnvironment = ["FERNSY_NO_KEYCHAIN": "1", "IPTV_SERVER": "", "JF_SERVER": "http://127.0.0.1:8097",
                                 "JF_USER": "fixture", "JF_PASS": "fixture-pass"]
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        XCUIDevice.shared.orientation = .portrait

        // On iPad the tab bar and the sidebar both have the title: the first one.
        let tab = app.tabBars.buttons["Jellyfin"].firstMatch.waitForExistence(timeout: 30)
            ? app.tabBars.buttons["Jellyfin"].firstMatch : app.buttons.matching(NSPredicate(format: "label == 'Jellyfin'")).firstMatch
        XCTAssertTrue(tab.waitForExistence(timeout: 10), "no Jellyfin tab:\n\(app.debugDescription)")
        tab.tap()

        let card = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'jellyfin.latest.' AND label CONTAINS 'Later Show'")).firstMatch
        for _ in 0..<8 where !(card.exists && card.isHittable) { app.swipeUp() }
        XCTAssertTrue(card.waitForExistence(timeout: 30), "no Later Show in Recently Added:\n\(app.debugDescription)")
        shot("recently-added-season", app)
        card.tap()

        let episodes = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'episode.' AND label CONTAINS 'S02E01'")).firstMatch
        XCTAssertTrue(episodes.waitForExistence(timeout: 20), "the season card did not open Season 2 of its series:\n\(app.debugDescription)")
        XCTAssertFalse(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'episode.' AND label CONTAINS 'S01E01'")).firstMatch.exists,
                       "Season 1 is listed instead of Season 2")
        shot("new-season-series", app)
    }

    /// The state "latest" needs (other tests change watched states): Later Show's Season 1
    /// watched, its Season 2 and Fixture Show S01E03 unwatched, Fixture Show S01E01-02 watched.
    private func prepareFixture() {
        func call(_ path: String, _ method: String, _ token: String?, _ body: String?) -> [String: Any]? {
            var request = URLRequest(url: URL(string: "http://127.0.0.1:8097" + path)!)
            request.httpMethod = method
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            let client = #"MediaBrowser Client="uitest", Device="uitest", DeviceId="fernsy-uitest-new-season", Version="1""#
            request.setValue(token.map { client + #", Token="\#($0)""# } ?? client, forHTTPHeaderField: "Authorization")
            request.httpBody = body.map { Data($0.utf8) }
            let done = DispatchSemaphore(value: 0)
            var result: [String: Any]?
            URLSession.shared.dataTask(with: request) { data, _, _ in
                result = data.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
                done.signal()
            }.resume()
            _ = done.wait(timeout: .now() + 10)
            return result
        }
        guard let login = call("/Users/AuthenticateByName", "POST", nil, #"{"Username":"fixture","Pw":"fixture-pass"}"#),
              let token = login["AccessToken"] as? String, let user = (login["User"] as? [String: Any])?["Id"] as? String else {
            XCTFail("cannot sign in to the test Jellyfin"); return
        }
        let items = call("/Items?Recursive=true&IncludeItemTypes=Episode&userId=\(user)", "GET", token, nil)?["Items"] as? [[String: Any]] ?? []
        for item in items {
            guard let id = item["Id"] as? String, let series = item["SeriesName"] as? String,
                  let season = item["ParentIndexNumber"] as? Int, let number = item["IndexNumber"] as? Int else { continue }
            let played = series == "Later Show" ? season == 1 : number < 3
            _ = call("/UserItems/\(id)/UserData?userId=\(user)", "POST", token, #"{"PlaybackPositionTicks":0,"Played":\#(played)}"#)
        }
        _ = call("/Sessions/Logout", "POST", token, nil)
    }
}
