# jellyfin-downloads Specification

## Purpose

Lets the user download films and episodes of their Jellyfin server to the Mac, iPhone and iPad
and watch them without a connection, with the server's watched state kept up to date
afterwards.

## Requirements

### Requirement: Downloading films and episodes
On the Mac, iPhone and iPad, a Jellyfin film or episode SHALL offer "Download" on its detail
page, in its episode row and in its context menu. An item that is downloaded SHALL show a mark
on its poster or row.

#### Scenario: Downloading a film
- **WHEN** the user chooses Download on a film's page and picks a quality
- **THEN** the download starts, its progress shows on the page and in Downloads, and when it ends the film shows as downloaded

#### Scenario: Context menu
- **WHEN** the user opens the context menu of an episode row on the series page
- **THEN** it offers Download

### Requirement: Season downloads
The series page SHALL offer to download a whole season. This SHALL queue the season's
episodes in episode order and skip episodes that are already downloaded or queued.

#### Scenario: Downloading a season
- **WHEN** the user downloads season 2 of a series with 8 episodes, episode 3 of which is already downloaded
- **THEN** the other 7 episodes are queued in episode order and download one after another

### Requirement: Download queue
Downloads SHALL run one at a time in the order they were started. A running or waiting
download SHALL show its progress, or "Waiting", wherever the item shows, and SHALL be
cancellable. Cancelling SHALL remove the partial file.

#### Scenario: Cancelling
- **WHEN** the user cancels a running download
- **THEN** it stops, its partial file is removed, and the next waiting download starts

#### Scenario: Connection lost
- **WHEN** the connection drops halfway through a download
- **THEN** the download waits and continues when the server is reachable again, without the user starting it again

### Requirement: Downloads in the background
On iPhone and iPad, a download SHALL continue while the app is in the background or closed. On
the Mac, a download SHALL continue while Fernsy runs, and an unfinished download SHALL go on at
the next launch.

#### Scenario: iPhone locked during a download
- **WHEN** the user locks the iPhone or closes Fernsy while an episode downloads
- **THEN** the download continues and the episode shows as downloaded when the app opens next

#### Scenario: Mac app quit during a download
- **WHEN** the user quits Fernsy on the Mac while a film downloads, and opens it again
- **THEN** the download goes on without the user starting it again

### Requirement: Download quality
Download SHALL offer the original file and smaller versions that the Jellyfin server converts
while downloading: 1080p and 720p. Each choice SHALL show its expected size. A smaller version
SHALL only be offered when it is smaller than the original. A season download SHALL use one
choice for all its episodes.

#### Scenario: Choices with sizes
- **WHEN** the user chooses Download on a 4K film with an original of 38 GB and a runtime of 2 h
- **THEN** the choices read Original (38 GB), 1080p (about 7 GB) and 720p (about 3 GB)

#### Scenario: Small original
- **WHEN** an episode's original is a 720p file of 400 MB
- **THEN** only Original is offered

### Requirement: Contents of a smaller version
A smaller version SHALL contain the audio track that the language settings choose and the
item's text subtitles. Bitmap subtitles (PGS, DVD) SHALL not be kept in it.

#### Scenario: Audio and subtitles
- **WHEN** a film has German and English audio and German text subtitles, the language settings prefer German, and the user downloads 720p
- **THEN** the download plays with German audio and offers the German subtitles

### Requirement: Originals the device cannot play
Where the device cannot play an item's original file itself (the cases in which streaming falls
back to a server transcode), the original choice SHALL say so and the smaller versions SHALL be
offered first.

#### Scenario: Original the device cannot play
- **WHEN** the user chooses Download on a Dolby Vision profile 5 film on a Mac without a Dolby Vision decoder
- **THEN** 1080p and 720p are offered first, and Original says that this Mac cannot play it offline

### Requirement: Space and permission checks
A download SHALL be refused, with a message naming the space needed, when the device has less
free space than its expected size plus 1 GB. When the Jellyfin server does not allow the
account to download, Download SHALL be shown disabled with the reason, and no download SHALL be
attempted.

#### Scenario: Not enough space
- **WHEN** the iPhone has 5 GB free and the user picks a 6 GB original
- **THEN** Fernsy says that about 7 GB are needed and starts nothing

#### Scenario: Downloads not allowed
- **WHEN** the server's admin has turned off downloads for the account
- **THEN** Download is disabled with a note that the Jellyfin server does not allow downloads for this account

### Requirement: Offline playback of downloads
A downloaded film or episode SHALL play from the device, online and offline, without needing
the Jellyfin server or a valid session. It SHALL support seeking, the resume position, audio
track choice in the original, its subtitles (the file's own and the stored text subtitles), and
Skip Intro and Skip Recap from the stored segments.

#### Scenario: Watching on a plane
- **WHEN** the iPad has no network and the user plays a downloaded film from Downloads
- **THEN** it plays from the start or the stored position, and seeking works

#### Scenario: Online playback of a download
- **WHEN** the server is reachable and the user plays a downloaded episode
- **THEN** it plays from the device and the server receives the usual playback reports

### Requirement: Next episode with downloads
When a downloaded episode plays offline, the next-episode card SHALL offer the next episode
only when it is downloaded too.

#### Scenario: Next episode offline
- **WHEN** a downloaded episode ends offline and the next episode is downloaded too
- **THEN** the next-episode card shows that episode and starts it

#### Scenario: Next episode not downloaded
- **WHEN** a downloaded episode ends offline and the next episode is not downloaded
- **THEN** no next-episode card offers it

### Requirement: Watched state after offline playback
Positions and watched marks from playing a download while the server cannot be reached SHALL be
kept on the device, shown in Fernsy at once, and sent to the Jellyfin server when it is
reachable again, without the user doing anything. Only the last offline state per item SHALL be
sent. When the server shows that the item was played later on another device, the server's
state SHALL win.

#### Scenario: Watched on a train
- **WHEN** the user watches a downloaded episode to its end offline and the Mac is later online again
- **THEN** the episode is marked as played on the Jellyfin server, and Next Up moves on

#### Scenario: Played elsewhere later
- **WHEN** the user stops a downloaded film at 40 min offline, then watches it to 1:10 h on the Apple TV, and the iPhone goes online
- **THEN** the server keeps 1:10 h and the iPhone shows 1:10 h

### Requirement: Downloads list
On the Mac, the sidebar's Jellyfin group SHALL offer Downloads while downloads exist; on iPhone
and iPad, the Jellyfin tab SHALL. Downloads SHALL list the downloaded films, the series with
their downloaded episodes by season, and the running and waiting downloads with progress and
cancel. Each item SHALL show its size, quality and watched state.

#### Scenario: Series grouped
- **WHEN** episodes 1–3 of season 1 and episode 1 of season 2 of a series are downloaded
- **THEN** Downloads shows the series once, with its downloaded episodes under Season 1 and Season 2

### Requirement: Downloads without a connection
Downloads SHALL show and play without a connection, with each item's title, poster or
thumbnail, runtime and overview stored on the device.

#### Scenario: Offline list
- **WHEN** the Mac has no network and the user opens Downloads
- **THEN** the downloaded films and episodes show with their posters and play

### Requirement: Removing downloads
The user SHALL be able to remove a single download, a season's downloads and all downloads.
Settings SHALL show the storage used by Jellyfin downloads with "Remove All Downloads". A
download SHALL stay when the item is removed from the server or the server cannot be reached.

#### Scenario: Removing a film
- **WHEN** the user removes a downloaded film
- **THEN** its files are deleted, the storage in Settings goes down, and the film shows without the downloaded mark

#### Scenario: Item removed on the server
- **WHEN** the server's admin deletes a film that the Mac has downloaded
- **THEN** the download stays in Downloads and plays

### Requirement: Downloads end with the sign-out
Signing out of Jellyfin SHALL say in its confirmation that the account's downloads will be
removed, and SHALL remove them.

#### Scenario: Signing out
- **WHEN** the user signs out of Jellyfin with three downloads on the iPhone
- **THEN** the confirmation says the downloads are removed, and after signing out they are gone

### Requirement: Downloads stay on the device
Downloads SHALL be stored where iOS and macOS do not clear them, and SHALL not be included in
device backups.

#### Scenario: Caches cleared
- **WHEN** iOS clears the app's caches while it is not running
- **THEN** the Jellyfin downloads are still there and play
