# Design

## Context

See proposal.md – Why. What exists now:

- **Jellyfin playback** (jellyfin-playback, `JellyfinPlayback` in FernsyPlayer):
  - It loads the item's details from the server (`store.loadDetail`) and takes the first media
    source.
  - It plays the original through `directStreamURL` (`Videos/{id}/stream?static=true`, token in
    the query) via `engine.load(url:external:)`.
  - It falls back to a progressive transcode (`PlaybackInfo` with a Fernsy device profile,
    container `mkv`) when `transcodeReason` is set or opening fails.
  - It reports start, progress and stop through `store.call`, loads text subtitles as SRT from
    the server, and loads media segments from the server.
  - The next episode comes from the server (`nextEpisode`).
- **Library cache.** `JellyfinStore` caches films and series per account
  (`Fernsy/<session.cacheKey>` in Application Support on the Mac, Caches on iOS). Details,
  seasons and episodes are not cached. Offline, the group header shows "Offline".
- **Cloud downloads** (offline-recording-downloads, iOS only). `CloudDownloads` keeps an index,
  stores files in Application Support outside backups with
  `completeUntilFirstUserAuthentication`, and downloads one at a time through
  `BackgroundDownloadTransfer`:
  - a background `URLSession` with identifier `de.mobilistics.fernsy.downloads`;
  - URL-only tasks;
  - resume data, and a staging move before the delegate returns;
  - the app delegate routes `handleEventsForBackgroundURLSession` to it.

  Space rule: free space must exceed the size plus 1 GB.
- **Player files.** `PlayerEngine.load(file:)` plays a recording on disk through
  `FileByteSource`, but without `ExternalPlayback` (no track or subtitle hooks).
  `load(url:external:)` uses HTTP.
- **Test server.** `scripts/jellyfin-test-server.sh` runs Jellyfin 10.10+ in Docker on
  127.0.0.1:8097 with small fixture files (user `fixture`) and chapters/segments.

User decisions (2026-12-30): the original plus smaller versions; episodes and whole seasons;
watched state sent later.

## Goals / Non-Goals

**Goals:**
- One download store and one playback path for the Mac and iOS, in FernsyCore and FernsyPlayer.
  The apps only add views.
- Offline playback with the same player features as streaming, except what needs the server.
- No server change and no new dependency.

**Non-Goals:**
- Encrypting Jellyfin downloads.
- Playing a download while it is still loading. Streaming covers that case.
- Downloads on the Apple TV (the tvOS target does not link the download store's UI).

## Decisions

### A. One store per account: `JellyfinDownloads` in FernsyCore

Layout under Application Support (the Mac's container, the iOS app's sandbox):

```
Fernsy/JellyfinDownloads/<session.cacheKey>/
  downloads.json                 index: per item id the state, quality, expected and
                                 final size, order, resume data, completedAt
  <itemId>/media.<ext>           the original (its own extension) or the smaller version (.ts)
  <itemId>/item.json             JFItem with the media source as stored (see C)
  <itemId>/series.json           episodes only: the series and season items (title, overview)
  <itemId>/poster.jpg, thumb.jpg images for the list
  <itemId>/subtitles/<index>.srt text subtitles from the server
  <itemId>/segments.json         media segments (may be empty)
```

- **Backups and protection.** The account directory is excluded from backups. Files use
  `completeUntilFirstUserAuthentication` on iOS, so background tasks can write while the device
  is locked.
- **Directory per account.** The `cacheKey` directory keeps a second account's downloads apart,
  and sign-out removes exactly one directory.
- **Sidecars first.** `item.json`, the images, subtitles and segments are fetched when a download
  starts, before the media file. A finished download therefore always has its sidecars.

Rejected:
- **Reusing `CloudDownloads` with a type switch:** the cloud store's rules do not fit Jellyfin.
  It removes downloads when the cloud deletes them, stores encrypted objects, and keys its index
  by cloud id. A shared base would mix two deletion rules. Only the transfer is shared (B).
- **Caches:** iOS clears them (ios-app "Storage").
- **A user-chosen folder on the Mac:** it needs a security-scoped bookmark and a sandbox review
  note, for little gain. It can be added later.

### B. The transfer: a second background session

- **Generalising the transfer.** `BackgroundDownloadTransfer` gets the session identifier as a
  parameter and starts tasks from a `URLRequest`, so Jellyfin downloads send the
  `Authorization` header instead of a token in the URL.
- **Jellyfin's own session.** Jellyfin uses a second instance with identifier
  `de.mobilistics.fernsy.jellyfin-downloads`. The iOS app delegate routes events by identifier.
- **The Mac.** The Mac uses the same class. On launch the store asks `running()` and restarts
  unfinished items from their resume data, or from the start for a smaller version.
- **A renewed token.** A 401 renews the session through `store.renewSession()` and starts the
  item again, with resume data for an original.

Rejected:
- **One shared session for cloud and Jellyfin, with routing by a task prefix:** both stores
  would have to be alive for every event, and a cloud-only device would wake the Jellyfin store.
  Two identifiers cost nothing.
- **A foreground `URLSession` on the Mac:** downloads would stop on sleep and quit without
  resume data. The background session keeps resume data.

### C. What is downloaded: the original and the smaller versions

- **Original.** `GET Items/{id}/Download`, Jellyfin's download endpoint. It honours the user
  policy `EnableContentDownloading`, supports ranges (resume data works), and sends
  `Content-Length`. `item.json` keeps the media source as the server describes it. External
  subtitle files are not in the media file, so all text subtitles, embedded and external, are
  stored as SRT, the same way streaming loads them.
- **Smaller versions.** They use `PlaybackInfo` with a download profile and the stream URL
  Jellyfin returns:
  - video H.264/HEVC with `MaxStreamingBitrate` and a `MaxHeight` condition:
    - 1080p: video 7 Mbit/s (8 Mbit/s put a 2-hour film at about 8 GB, more than a 1080p download should take);
    - 720p: video 3 Mbit/s;
  - audio copied when AAC, AC3 or E-AC3, otherwise AAC, up to 6 channels;
  - the audio index from `TrackChooser` with the device's language preferences;
  - subtitle index -1 (none in the stream);
  - container `ts`;
  - Dolby Vision excluded, as in the streaming profile, so the server tone-maps it.

  `item.json` gets a rewritten media source that describes the file: the video, the one audio
  track, and the text subtitles as external streams pointing at the stored SRT files. Track
  indices in playback then match the file.
- **Container.** The smaller version uses MPEG-TS because the file is written as a stream:
  - FFmpeg seeks in a finished TS file by timestamps (binary search), so seeking is quick;
  - a Matroska file written from a pipe has no cues, and seeking then scans clusters;
  - MP4 cannot be written as a progressive stream without fragmentation.

  Task 1.2 checks this before the UI is built.
- **Size estimates.**
  - The original uses `MediaSource.Size`.
  - A smaller version uses (video + audio bitrate) × runtime, plus 3%.
  - A smaller version is offered only when its estimate is below 80% of the original's size.
    Close to the original, the conversion is not worth the server's work.
  - The progress of a smaller version uses the estimate, because the response has no
    `Content-Length`. It holds at 99% until the transfer ends.
- **An original the device cannot play.** The existing decision (`transcodeReason`) moves into
  a function on the item and media source that the download menu and the player share.

Rejected:
- **`Videos/{id}/stream?static=true` for the original:** it bypasses the server's download
  permission, which the admin set on purpose.
- **Only the original:** user decision. It is also unplayable offline for Dolby Vision profile 5
  without a decoder.
- **HLS download of the smaller version:** the player cannot read HLS, and the download would be
  hundreds of segment requests.
- **Re-muxing the finished file on the device:** FFShim's MPEG-TS muxer (the one recordings use)
  could do it, but the server already writes TS, so there is nothing to re-mux.
- **A quality setting instead of a choice per download:** an iPhone on cellular and a Mac at home
  want different sizes. The menu shows sizes, which a setting could not.

### D. The queue

- **One at a time.** One transfer runs at a time, in index order, as in cloud downloads: the
  background session stays predictable and progress honest.
- **Seasons.** A season download appends its missing episodes in episode order with one quality.
- **Cancelling.** It removes the item's directory.
- **Errors.**
  - A lost connection keeps resume data for an original and waits for reachability, via the
    store's refresh and the path monitor.
  - A smaller version restarts from the start, because the transcode cannot resume.
  - Other HTTP errors mark the item failed, with Retry and Remove.
- **Space.** The check runs when queuing, as in cloud downloads: free space must exceed the
  estimate plus 1 GB. It runs again when the transfer starts, because others may have filled the
  disk meanwhile.

### E. Playback from a download

- **Starting.** `JellyfinPlayback.make` first asks the download store. When the item is
  downloaded, it uses the stored `item.json` and the media file. Nothing waits for the server.
- **The player.** `PlayerEngine` opens a file URL in `load(url:external:)` with `FileByteSource`
  (not growing). The `ExternalPlayback` hooks for track choice, subtitles and the open callback
  then work as with a direct play.
- **Subtitles** come from `subtitles/*.srt`, **segments** from `segments.json`.
- **Next episode.**
  - With a reachable server, it comes from the server as before.
  - Without one, it is the next downloaded episode of the series, by season and episode number.
    No card appears when that episode is not downloaded.
- **Reports.** They go through `store.call` as today, with `PlayMethod` DirectPlay and no play
  session. The resume position shown in Fernsy comes from the server's user data, overlaid with
  the pending offline state (F).

Rejected:
- **Streaming from a local HTTP server:** it adds a listener (a sandbox entitlement on iOS)
  for nothing; FFmpeg reads files directly.
- **A separate offline player path:** the skip buttons, the next-episode card and the track
  logic would be built twice.

### F. Watched state offline: last state per item, written as user data

- **What is kept.** When a report fails because the server is unreachable (a connection
  `URLError`, or the store offline), or when a download plays while the store is offline, the
  playback writes a pending entry: item id, position ticks, played, and the time of the event.
  Only the last entry per item is kept (`pending.json` beside the index).
- **Shown at once.** Pending entries are applied to the store's user data at once (the existing
  `apply(_:)` path), so posters, Weiterschauen and Resume show them.
- **Flush.** After the next successful refresh, for each entry:
  1. `GET` the item's user data.
  2. If the server's `LastPlayedDate` is later than the entry's time, drop the entry: the item
     was played elsewhere later, so the server wins.
  3. Otherwise `POST UserItems/{id}/UserData` with `PlaybackPositionTicks`, `Played` and
     `LastPlayedDate`. Servers before 10.9 get the legacy
     `Users/{userId}/Items/{id}/UserData` on 404.
  4. Drop the entry and refresh Next Up.

Rejected:
- **Replaying the start, progress and stop reports later:** the server would date the playback
  "now", show a session that never ran, and apply its played threshold to a stale position. User
  data sets exactly what happened.
- **Always writing the offline state (the last writer wins):** it would undo a later playback
  on the Apple TV (the "Played elsewhere later" scenario).

### G. The account's download permission

`GET Users/Me` gives `Policy.EnableContentDownloading`. It is read at sign-in and with every
library refresh, and stored with the session, so it is also known offline. When it is false,
Download is disabled with the reason. A 403 from `Items/{id}/Download` sets it false too.

### H. Views

- **Mac.**
  - The film page gets a "Download" menu button, with the quality choices and sizes, next to
    Play. It shows progress or "Downloaded" with Remove.
  - Each episode row gets a download control and the context menu entries; the season header
    gets "Download Season".
  - The sidebar gets `jellyfinDownloads` while the store has items.
  - The Downloads page lists films, then series with episodes by season, then a "Downloading"
    section.
  - Settings › Jellyfin Server shows the storage used and "Remove All Downloads".
  - The sign-out confirmation names the downloads.
- **iPhone and iPad.**
  - The same controls on the Jellyfin film and series pages.
  - "Downloads" as the first row of the Jellyfin tab while downloads exist. Offline, the tab
    shows the no-connection note above Downloads.
  - Settings and sign-out as on the Mac.
- **Downloaded mark.** A small arrow-down circle on posters and rows, the same on both.

### I. Debug switches for tests

These are Debug builds only, documented in DEVELOPMENT.md:
- `JF_TESTOFFLINE=1`: every Jellyfin request fails as not connected. It simulates a plane without
  turning the simulator's network off. It extends the existing `IPTV_TESTOFFLINE` (which leaves
  127.0.0.1 alone for the debug tools) to requests with Jellyfin's authorization header, so the
  test Jellyfin on 127.0.0.1 counts as unreachable too. (`JF_OFFLINE` already names an older
  self-test of the offline library, so the new switch takes the `TESTOFFLINE` name.)
- `JF_DOWNLOAD_ALLQUALITIES=1`: offers 1080p and 720p even for the small fixture files.
- `JF_FREESPACE=<bytes>`: the free space the space check sees.
- `JF_DOWNLOADS_DIR=<path>`: a separate downloads root for a test run.

`scripts/jellyfin-test-server.sh` gets a second user, `nodownload`, with
`EnableContentDownloading` off.

## As built

Findings of the spike (task 1.2), against the test Jellyfin 12.3 in Docker:
- **No throttling.** The 8-minute fixture film came as a 480p TS in 8 s, about 58 times real time,
  with the `Authorization` header alone. The server's `TranscodingUrl` carries an `ApiKey` too;
  the client drops it (B), because the header is enough.
- **Width, not height.** For a progressive transcode, Jellyfin scales by `MaxWidth` and ignores
  `MaxHeight`. A 720p source with only a height limit of 480 came out as 720p. The profile
  therefore limits the width as well: 1920 for 1080p, 1280 for 720p.
- **Server disk.** The server writes the transcode to its own transcode folder
  (`/cache/transcodes/<id>.ts`) while it sends it, and deletes it when the job ends. A 1080p
  download of a long film briefly needs that much space on the server.
- **Duration and tracks.** The TS file reports the full duration (480.02 s) and holds one video
  stream and the one audio stream asked for; subtitles are left out (`-map -0:s`).
- **TS seeking lands late.** MPEG-TS has no index. FFmpeg's seek by timestamp lands on the first
  keyframe after the target, up to one keyframe distance late (5 s: the server forces a keyframe
  every 5 s). Seeking 6 s earlier lands on the keyframe at or before the target, in under 0.1 s.
  The player therefore seeks MPEG-TS files with a 6 s lead and decodes on to the target (task
  3.1). The original (Matroska with cues) lands at or before the target directly.
- **Test method.** The vendored FFmpeg has no file protocol; Fernsy reads files through
  `FileByteSource` and its own IO callbacks. The spike test (`DownloadedFileTests`, FernsyPlayer)
  therefore opens both files through `FrameGrabber` with a `FileByteSource`, which uses the same
  callbacks and seek as the player. Playback through `PlayerEngine` itself is checked in task 3.1.

Findings of the playback checks (tasks 2.5, 3.1, 3.2) in Fernsy Dev against the test Jellyfin:
- **Downloads on the Mac.** The film (720p) and two episodes (originals) loaded through the
  background session in a sandboxed debug build, one after the other.
- **Seeking.** In the downloaded TS film, seeking to 4:00 shows the frame stamped 00:04:00.440
  (with the 6 s lead). Mac recordings and cloud recordings are MPEG-TS too and get the same lead.
  `PlayerEngine` itself was checked in the app, not in a unit test: it needs renderers.
- **Offline** (`JF_TESTOFFLINE=1`, the session from the keychain item `jellyfin.test`): episode 1
  played from its file, the credits came from the stored chapters at 100 s, and the next-episode
  card offered the downloaded episode 2; at the end of episode 2 no card offered episode 3,
  which is not downloaded. The fixture has no intro segment, so Skip Intro offline rests on the
  stored segments being read (logged "segments: 0" offline) and the unit test of the sidecars.
- **Watched state.** The film stopped offline at 6:43 reached the server as 403 s after the next
  online launch. Two faults found there and fixed: a progress report after the end kept "not
  played" over the end (now 90 % or the end count as played for every report), and a played
  item kept its old resume position on the server (now 0, as the server does itself).
- **The MCP `play` tool** read the item from the server first and failed offline; it now falls
  back to the stored item of a download.

Findings of the Mac views (tasks 2.4, 4.1–4.5) in Fernsy Dev:
- The film page shows Download (disabled with the server's reason for `nodownload`, whose
  sign-in logs "downloads allowed: false") and Downloaded with Remove; the series page shows a
  control per episode and Season Downloaded; posters carry the mark; Downloads lists films and
  series by season, in German too (`-AppleLanguages (de)`; `defaults write` into the debug
  container is refused by macOS).
- Not captured on the Mac: the open quality menu (it needs a click into the user's session) and
  a running download's progress (the fixture downloads end within 3 s). The iOS UI tests drive
  the same menus and states. The Mac's sign-out confirmation was checked in code; the removal
  itself by `IPTV_TESTSIGNOUT=jellyfin:14` ("the account's downloads are removed").
- `xcodebuild` does not extract new strings into the catalogs; they were added by hand.
- The Downloads scene (`IPTV_SCENE=jellyfinDownloads`) opens only when downloads exist at
  launch; without them the entry is not there and the app shows Start.

Regression (task 6.1): FernsyCore (291 tests) and FernsyPlayer (46) green; iOS on "iPhone 18 Pro
Max" `JellyfinDownloadsUITests` (6), `NextEpisodeCreditsUITests`, `NewSeasonUITests` and the
offline tests of `CloudRecordingsUITests` green; tvOS `NextEpisodeCreditsUITests` and
`JellyfinOverviewUITests` green. The cloud tests that need the Fernsy Cloud development server
skipped themselves (no `TEST_RUNNER_IPTV_CLOUD…` here), so task 2.1's cloud download UI test is
still open; the shared transfer class loaded for real in the iOS background test.

## Risks / Trade-offs

- **Jellyfin throttles or ends the transcode.** The test server did not (As built), but a server
  with throttling turned on, or a slow one without hardware encoding, converts at about real time.
  → The progress shows it honestly; the download takes as long as the server needs.
- **Seeking in the downloaded TS file.** → Lands late without the 6 s lead (As built), which the
  player adds for MPEG-TS files.
- **iOS ends a long background transcode download** (no Content-Length, many hours). → It
  restarts automatically (D). The menu notes that smaller versions take as long as the server
  needs to convert.
- **Big originals on small devices.** → The space check, sizes in the menu and smaller versions
  offered first where the original cannot play.
- **Token in a long-lived background task.** The header token lives in the system's session
  store until the task ends, the same token the app stores in the keychain. Sign-out cancels
  the tasks.
- **Stale sidecars.** The metadata of a download is a snapshot; the title or artwork can change
  on the server. → Online views use the server's data. The snapshot is only for the list
  offline.
- **Pending state lost when the app is deleted.** → Accepted. It is like an unsent report.

## Migration Plan

Nothing to migrate. New directories are created on first download. Removing the feature later
means deleting `JellyfinDownloads/`. The cloud transfer keeps its identifier, so running cloud
downloads are unaffected by B.
