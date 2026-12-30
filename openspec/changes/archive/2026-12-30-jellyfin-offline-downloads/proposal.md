# Proposal

## Why

Jellyfin films and series in Fernsy only stream from the server. On a train, a plane or
anywhere away from the home network, nothing from the Jellyfin library plays on the Mac, iPhone
or iPad. Fernsy Cloud recordings can already be downloaded on iPhone and iPad
(offline-recording-downloads). Jellyfin items, which are most of what people watch on the go,
cannot.

## What Changes

- **Download a film or an episode** on the Mac, iPhone and iPad from its detail page, its
  episode row or its context menu. Downloads run one at a time in a queue, show their progress
  and can be cancelled.
- **A whole season** can be downloaded in one step from the series page. It queues the
  season's episodes in order.
- **Choice of quality** when downloading (user decision 2026-12-30):
  - the original file, an exact copy;
  - a smaller version that the Jellyfin server converts while downloading (1080p or 720p).
    The smaller version also works for files the device cannot play itself, such as Dolby
    Vision profile 5 without a decoder.

  Each choice shows its expected size. A download is refused when the device lacks space.
- **Offline playback.** A downloaded item plays from the device, also without network or a
  reachable server, with:
  - seeking and resume;
  - its subtitles;
  - Skip Intro and the next-episode card when the next episode is downloaded too.

  Online, a downloaded item also plays from the device.
- **Watched state follows later** (user decision). Positions and watched marks from offline
  playback are kept on the device. They are sent to the Jellyfin server once it is reachable,
  unless the item was played elsewhere after that.
- **Where downloads show:**
  - the Mac's sidebar gets "Downloads" in the Jellyfin group while downloads exist;
  - on iPhone and iPad, the Jellyfin tab gets a Downloads list;
  - both list films and series with their downloaded episodes, also offline.
- **Removing downloads** works per item, per season or all at once. Settings shows the storage
  that downloads use. Signing out of Jellyfin removes that account's downloads after the
  confirmation.
- **Server permission.** A Jellyfin account that its server does not allow to download sees
  the download action disabled, with the reason.
- Out of scope:
  - the Apple TV, whose storage tvOS may clear;
  - downloading a whole series at once, and automatic downloads (for example the next unwatched
    episodes);
  - IPTV films and series, and live TV;
  - bitmap subtitles (PGS, DVD) and more than one audio track in the smaller version;
  - syncing which items are downloaded between devices;
  - a change to the Jellyfin server or to Fernsy Cloud downloads.

## Capabilities

### New Capabilities

- `jellyfin-downloads`: downloading Jellyfin films and episodes to the Mac, iPhone and iPad:
  quality choice, queue, offline playback, deferred watched state, listing, removal and storage.

### Modified Capabilities

- `jellyfin-library`: "Jellyfin group in the sidebar" also offers Downloads while downloads
  exist, and keeps it usable while the server is offline.
- `ios-app`:
  - "Storage on iPhone and iPad" also names Jellyfin downloads as kept, not caches;
  - "Opening without a connection" makes downloaded Jellyfin items reachable and playable.

## Impact

- **FernsyCore:**
  - new `JellyfinDownloads` store: an index, files in Application Support excluded from backup,
    and a background `URLSession`;
  - the stored item details, images, subtitles and segments for offline use;
  - the queue of offline watched state.
- **JellyfinClient:**
  - the original download (`Items/{id}/Download`);
  - a download transcode through `PlaybackInfo` with a bitrate and height limit;
  - the account's download permission;
  - writing user data (`UserItems/{id}/UserData`).
- **FernsyPlayer:** `JellyfinPlayback` plays a download from its file, including its subtitles
  and segments, and reports to the server only when it is reachable.
- **Mac app:** the detail and series views, context menus, the sidebar, Settings and sign-out.
- **iOS app:** the Jellyfin tab, detail views, Settings, sign-out, and the app delegate's
  background session events.
- **Strings:** new English and German strings in the Mac, iOS and core catalogs.
- **Tests:** unit tests in FernsyCore, and iOS UI tests against the local test Jellyfin
  (`scripts/jellyfin-test-server.sh`). The Mac is checked against the same server.
- **Unchanged:** the Apple TV, the Jellyfin server, and Fernsy Cloud recordings and downloads.
