# Tasks

## 1. Native search field on the Search tab

- [x] 1.1 In `SearchScreen` (`FernsyTV/Screens/JellyfinSearchScreens.swift`) add `.searchable(text: $query, prompt: Text("Channels, shows, movies, series"))` to the results container and remove the query line, the letter row (`keys`, `type(_:)`) and the `TVTextEntry` hint line; update the type's doc comment. Verify: the FernsyTV scheme builds, and with `IPTV_TAB=search` against the demo server the "Fernsy Local Apple TV" simulator shows the system keyboard row with the results below (screenshot).
- [x] 1.2 Keep `IPTV_SEARCH` working: with `IPTV_TAB=search IPTV_SEARCH=star` on the demo server the search field shows "star" and Stardust is among the results (screenshot).
- [x] 1.3 Make Down from the keyboard row reach the first result and Up return to the row (results stay a focus section; add `.defaultFocus` only if needed, design C). Verify with the UI test in 2.1.
- [x] 1.4 Remove the string "Dictate with the Siri button or type on your iPhone" from `FernsyTV/Localizable.xcstrings` if nothing else uses it (`grep`), and check that "Channels, shows, movies, series" has its German text. Verify: build has no missing-string warnings for these keys.
- [x] 1.5 Check umlauts in the simulator: click-and-hold on o in the keyboard row offers ö, and typing "kase" or "käse" finds the same results on the demo server (design risk on ä, ö, ü). Note the outcome in design.md if it differs.

## 2. UI tests and docs

- [x] 2.1 Rewrite `FernsyTVUITests/SearchUITests.swift` for the system field (design D): reach the Search tab, move Down into the keyboard row, `app.typeText`, read `app.searchFields.firstMatch`; replace the letter-row checks with "typing updates the results" and "Down from the keyboard row focuses the first result". Keep `testFilmsAreFound`, `testRunningShowPlaysItsChannel`, `testHiddenChannelsAreNotFound` (`IPTV_TESTHIDE=category:1`). Verify: the class passes on the demo server on "Fernsy Local Apple TV".
- [x] 2.2 Update `StartAndSearchFlowUITests.testSearchOpensAFilm`, `VODSwitchUITests.search(_:_:)` and the Search tab marker in `TabsUITests` (`app.searchFields.firstMatch` instead of `key.a`). Verify: these tests pass on the demo server.
- [x] 2.3 Update DEVELOPMENT.md (screen table row for `SearchScreen`: system search field instead of letter row) and any other mention of the letter row or `search.field`. Verify: `grep -rn "letter row\|search\.field" DEVELOPMENT.md FernsyTV FernsyTVUITests` finds only the categories search or nothing.

## 3. Regression

- [x] 3.1 Run the tvOS UI test classes that touch search or the tab bar (Search, StartAndSearchFlow, Tabs, VODSwitch, AllCategories-related tests in LiveTV) on the demo server on "Fernsy Local Apple TV". Verify: all pass, or failures also fail on `main`.
- [x] 3.2 `openspec validate --all --strict` is green.

## 4. On the real Apple TV

- [x] 4.1 Commit the implementation with `Release-Note-de` / `Release-Note-en` trailers (search on Apple TV takes dictation with the microphone button and typing on the iPhone directly).
- [ ] 4.2 The user checks once on the real Apple TV with a Release build (no simulator has a Siri Remote microphone): in Search, with the focus in the keyboard row, holding the microphone button and saying a title fills the search field and shows results, without tvOS' Siri opening.

## Workflow follow-up

- Archive with `/opsx:archive` on `change/tvos-native-search`, then merge into `main` and push once the user agrees.
