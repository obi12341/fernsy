import XCTest

/// "Zuletzt hinzugefügt" on Jellyfin's Übersicht (jellyfin-new-season-to-series 4.2), with the
/// local test Jellyfin (scripts/jellyfin-test-server.sh, skipped without it): its "latest" lists
/// "Season 2" of Later Show (Season 1 watched) and the single unwatched Fixture Show S01E03. The
/// season card opens the series with Season 2's episodes; the episode card opens its series with
/// the focus on that episode. Neither opens a film page.
final class NewSeasonUITests: FernsyUITestCase {
    private let remote = XCUIRemote.shared

    private func launchJellyfin() -> XCUIApplication {
        prepareFixture()
        let app = launchDemo(["IPTV_SERVER": "", "JF_SERVER": "http://127.0.0.1:8097", "JF_USER": "fixture", "JF_PASS": "fixture-pass"])
        showTab("Jellyfin", app)
        XCTAssertTrue(app.descendants(matching: .any)["jellyfin.state"].waitForExistence(timeout: 30), "no Jellyfin tab")
        return app
    }

    /// The Recently Added card whose label names `series`, focused.
    private func recentlyAdded(_ series: String, _ app: XCUIApplication) -> XCUIElement {
        let card = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'jellyfin.item.' AND label CONTAINS %@", series)).firstMatch
        // Übersicht builds its rows as they come near: down until Recently Added is there.
        for _ in 0..<8 where !card.waitForExistence(timeout: 2) { pressAndWaitForFocusMove(.down, app) }
        focus(card, in: app, moves: [.down, .right, .right, .right])
        return card
    }

    private func episode(_ name: String, _ app: XCUIApplication) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'episode.' AND label CONTAINS %@", name)).firstMatch
    }

    func testNewSeasonOpensItsSeries() throws {
        try XCTSkipUnless(jellyfinRunning(), "the local test Jellyfin is not running")
        let app = launchJellyfin()
        let card = recentlyAdded("Later Show", app)
        XCTAssertTrue(card.label.contains("Season 2"), "the season card does not say Season 2: \(card.label)")
        shot("recently-added-season", app)
        remote.press(.select)
        XCTAssertTrue(app.buttons["series.favorite"].waitForExistence(timeout: 15), "the season card did not open the series:\n\(app.debugDescription)")
        XCTAssertTrue(episode("S02E01", app).waitForExistence(timeout: 15), "Season 2's episodes are not listed:\n\(app.debugDescription)")
        XCTAssertFalse(episode("S01E01", app).exists, "Season 1 is listed instead of Season 2")
        shot("new-season-series", app)
    }

    func testNewEpisodeOpensItsSeriesFocused() throws {
        try XCTSkipUnless(jellyfinRunning(), "the local test Jellyfin is not running")
        let app = launchJellyfin()
        _ = recentlyAdded("Fixture Show", app)
        remote.press(.select)
        XCTAssertTrue(app.buttons["series.favorite"].waitForExistence(timeout: 15), "the episode card did not open the series:\n\(app.debugDescription)")
        let row = episode("S01E03", app)
        XCTAssertTrue(row.waitForExistence(timeout: 15), "S01E03 is not listed:\n\(app.debugDescription)")
        XCTAssertTrue(waitUntil(5) { row.hasFocus }, "S01E03 has no focus; focus is on \(focusKey(app))")
        shot("new-episode-series", app)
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
