# Tasks

All Jellyfin checks run against the local test Jellyfin (`scripts/jellyfin-test-server.sh`,
127.0.0.1:8097, user `fixture`), never the user's server. Mac checks use "Fernsy Dev" next to
the user's running Fernsy. iOS checks use the iPhone simulator.

## 1. Client and spikes

- [x] 1.1 `JellyfinClient`: add the original download request (`Items/{id}/Download` as a `URLRequest` with the `Authorization` header), the download transcode (`PlaybackInfo` with the download profile of design C: 1080p/720p bitrate and height limit, container `ts`, one audio index, no subtitles), `Users/Me` with `Policy.EnableContentDownloading`, and user-data writing (`UserItems/{id}/UserData`, legacy path on 404). Verify: FernsyCore unit tests for the request bodies and the policy decoding pass (`swift test` in `Packages/FernsyCore`).
- [x] 1.2 Spike, before any view: from a scratch test in FernsyCore (or a Debug-only tool) download one fixture film from the test Jellyfin as the original and as 720p TS. Then open both with `PlayerEngine` in a FernsyPlayer test: the duration is right, seeking to 50% lands within 2 s, and the audio track is the one chosen. Note the transfer speed against real time (design risk: throttling) and the outcome in design.md ("As built"). If TS seeking fails, switch to the fallback in design Risks before going on.
- [x] 1.3 Move `transcodeReason` into a shared function on the item and media source (design C) that `JellyfinPlayback` and the download menu use. Verify: the existing Jellyfin playback unit tests pass, and `JF_BREAKDIRECT=1` still falls back to a transcode on the test server (Mac, Fernsy Dev, log line "falling back to a transcode").
- [x] 1.4 `scripts/jellyfin-test-server.sh`: add the user `nodownload` with `EnableContentDownloading` off (design G). Verify: `curl` with that user's token on `Items/{id}/Download` answers 403, and `Users/Me` shows the policy false.

## 2. Download store

- [ ] 2.1 Generalise `BackgroundDownloadTransfer` (identifier as a parameter, tasks from a `URLRequest`, design B). The cloud store keeps `de.mobilistics.fernsy.downloads`; route the iOS app delegate by identifier. Verify: the existing `CloudDownloads` unit tests and the iOS `CloudRecordingsUITests` download test pass on the demo server (`IPTV_SERVER=https://fernsy-demo.mobilistics.workers.dev`).
  - Left open (2026-12-30, agreed with the user): the generalisation is done and the `CloudDownloads` unit tests pass, and the same transfer class downloaded for real in the iOS background test (`JellyfinDownloadsUITests`). The `CloudRecordingsUITests` download test needs the Fernsy Cloud dev server (`TEST_RUNNER_IPTV_CLOUD`, `CLOUDTOKEN`, `CLOUDKEY`, `FERNSY_CLOUD_FIXTURE_ID`), which is not available here, so it skipped itself.
- [x] 2.2 `JellyfinDownloads` in FernsyCore (design A, D): account directory, index, sidecars first (item, series, images, SRT subtitles, segments), the queue one at a time, season queuing, cancel and remove, resume data for originals, restart for smaller versions, 401 renew, space check with `JF_FREESPACE`, and `JF_DOWNLOADS_DIR`. Verify: unit tests with a fake transfer cover queue order, season skip of existing items, cancel removing the directory, space refusal, the failed state and the restart after relaunch.
- [x] 2.3 Size estimates and the offered choices (design C: 80% rule, Original first or last by playability, `JF_DOWNLOAD_ALLQUALITIES`). Verify: unit tests for the 4K example (38 GB → about 7 GB / 3 GB), a 400 MB 720p episode (Original only), and a Dolby Vision profile 5 item (smaller versions first).
- [x] 2.4 Permission (design G): read the policy at sign-in and refresh, keep it with the session, set it false on 403. Verify: a unit test for the 403 path, and signing in as `nodownload` on the test server in Fernsy Dev (Mac) logs the policy as false.
- [x] 2.5 Pending offline state (design F): `pending.json`, overlay on the store's user data, flush after a successful refresh with the "played later elsewhere" rule. Verify: unit tests for "last entry wins", "server played later drops the entry", and the legacy path on 404; plus a run on the test server: in Fernsy Dev with `JF_TESTOFFLINE=1` mark progress on a downloaded fixture film, relaunch without it, and `Users/Me/Items/{id}` (curl) shows the position.

## 3. Playback from downloads

- [x] 3.1 `PlayerEngine.load(url:external:)` opens file URLs with `FileByteSource` and keeps the `ExternalPlayback` hooks (design E), and seeks MPEG-TS files with a 6 s lead (design As built). Verify: a FernsyPlayer test opens a local fixture file with external subtitle and audio hooks called.
- [x] 3.2 `JellyfinPlayback` plays a download: stored item and media source, file URL, stored SRT subtitles and segments, reports through the store, pending state when offline, and the next downloaded episode offline. Verify: in Fernsy Dev (Mac) on the test server, with a downloaded fixture episode and `JF_TESTOFFLINE=1`: it plays, seeks, Skip Intro shows at the fixture's intro segment, and the next-episode card shows only when the next episode is downloaded (screenshots and Fernsy Dev's log).

## 4. Mac views

- [x] 4.1 Film page: the Download menu with choices and sizes, progress, Downloaded with Remove, disabled with the reason for `nodownload` (design H). Verify: screenshots of Fernsy Dev on the test server as `fixture` (all three states) and as `nodownload`.
- [x] 4.2 Series page: the download control per episode row, the context menu entries, and "Download Season" on the season header. Verify: downloading a fixture season queues its episodes in order (screenshot of Downloads while they run).
- [x] 4.3 Sidebar entry and the Downloads page (films, series by season, Downloading section, size, quality, watched state), offline with `JF_TESTOFFLINE=1`. Verify: screenshots online and with `JF_TESTOFFLINE=1`; the entry disappears after the last download is removed.
- [x] 4.4 Settings › Jellyfin Server: storage used and "Remove All Downloads"; the sign-out confirmation names the downloads and removes the account directory. Verify: in Fernsy Dev on the test server, sign out with downloads; the account directory under the Dev container is gone (`ls`).
- [x] 4.5 Downloaded marks on posters and rows; English and German strings in `Fernsy/Localizable.xcstrings` and the core catalog. Verify: the Mac scheme builds with no missing-string warnings, and screenshots in German (`-AppleLanguages (de)`).

## 5. iPhone and iPad views

- [x] 5.1 Film and series pages in `FernsyiOS/LibraryViews.swift`: the Download menu, episode controls, Download Season and context menus (design H). Verify: a new `FernsyiOSUITests/JellyfinDownloadsUITests.swift` on the test server downloads a fixture film and a season and sees the downloaded marks.
- [x] 5.2 The Downloads row in the Jellyfin tab and its page; offline note. Verify: a UI test with `JF_TESTOFFLINE=1` after downloading opens Downloads and plays a film (the player's position advances).
- [x] 5.3 Settings storage, "Remove All Downloads" and the sign-out confirmation on iOS. Verify: a UI test signs out with a download and finds the Downloads row gone after signing in again.
- [x] 5.4 Permission and space on iOS: `nodownload` shows Download disabled with the reason; `JF_FREESPACE=1000000` refuses with the space message. Verify: UI tests for both.
- [x] 5.5 Background: start a 720p fixture download, send the app to the background (`XCUIDevice.shared.press(.home)`), wait, and reopen. Verify: the UI test finds the item downloaded.
- [x] 5.6 Strings in the iOS catalog (English and German). Verify: the iOS scheme builds with no missing-string warnings.

## 6. Regression and docs

- [x] 6.1 Existing tests: FernsyCore and FernsyPlayer unit tests; iOS `NextEpisodeCreditsUITests`, `NewSeasonUITests`, `CloudRecordingsUITests`; tvOS `NextEpisodeCreditsUITests` and `JellyfinOverviewUITests` (the Apple TV shares `JellyfinPlayback`). Verify: all pass on the test Jellyfin and the demo server, or failures also fail on `main`.
- [x] 6.2 DEVELOPMENT.md: the downloads layout, the second background session, and the debug switches `JF_TESTOFFLINE`, `JF_DOWNLOAD_ALLQUALITIES`, `JF_FREESPACE`, `JF_DOWNLOADS_DIR`; the `nodownload` test user. Verify: `grep -n "JF_TESTOFFLINE\|nodownload" DEVELOPMENT.md` finds them.
- [x] 6.3 `openspec validate --all --strict` is green.
- [x] 6.4 Commit the implementation with `Release-Note-de` / `Release-Note-en` trailers (download Jellyfin films and episodes on the Mac, iPhone and iPad and watch them offline).

## 7. On real devices

- [ ] 7.1 The user checks once with their own Jellyfin on the iPhone (Release build): download an episode as 720p over Wi-Fi with the iPhone locked, then watch it in airplane mode, then turn airplane mode off and see the position on the Apple TV.

## Workflow follow-up

- Archive with `/opsx:archive` on `change/jellyfin-offline-downloads`, then merge into `main` and push once the user agrees.
