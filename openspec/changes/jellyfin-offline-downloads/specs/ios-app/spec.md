## MODIFIED Requirements

### Requirement: Storage on iPhone and iPad
The app SHALL keep the timeshift buffer and caches only where iOS may delete them, and SHALL
work when they are gone. Downloaded Fernsy Cloud recordings and Jellyfin downloads are not
caches: they SHALL be kept where iOS does not delete them.

#### Scenario: Caches cleared
- **WHEN** iOS removed the app's caches while it was not running
- **THEN** the app loads the channel list again and plays as usual

#### Scenario: Downloads kept
- **WHEN** iOS removed the app's caches while it was not running
- **THEN** the downloaded cloud recordings and Jellyfin downloads are still there and play

### Requirement: Opening without a connection
With a stored IPTV or Jellyfin account, the app SHALL open into its tabs without a connection or
with the server unreachable, also when the cached catalog is gone, showing its cached content and
a no-connection note instead of the welcome screen or a sign-in error. Downloaded recordings and
Jellyfin downloads SHALL play. When the connection returns, the catalog SHALL load without user
action. A server that rejects the stored account's sign-in SHALL behave as before.

#### Scenario: Offline with an empty cache
- **WHEN** iOS removed the app's caches, the iPad is offline, and the user opens Fernsy
- **THEN** the tabs show with a note that there is no connection, and Recordings lists the downloads

#### Scenario: Connection returns
- **WHEN** the app opened offline and the network comes back
- **THEN** the channel list loads without the user doing anything

#### Scenario: Password changed
- **WHEN** the provider rejects the stored account's password while the iPad is online and nothing is cached
- **THEN** the app shows the welcome screen as before, not the tabs with the no-connection note

#### Scenario: Jellyfin downloads offline
- **WHEN** the iPhone is offline with a stored Jellyfin account and downloaded episodes, and the user opens Fernsy
- **THEN** the Jellyfin tab shows with the no-connection note, and its Downloads list the episodes, which play
