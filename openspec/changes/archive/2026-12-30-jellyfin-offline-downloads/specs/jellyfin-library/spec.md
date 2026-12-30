## MODIFIED Requirements

### Requirement: Jellyfin group in the sidebar
With a Jellyfin account the sidebar SHALL show a "Jellyfin" group with Übersicht, Films and
Series, and Downloads while downloads exist (jellyfin-downloads). Music, live TV and other
library types are not shown. The group's header SHALL show the server's state with a dot and
text: the server name while it is reachable, "Offline" while it is not. Downloads SHALL stay
usable while the server is offline.

#### Scenario: Server with film, series and music libraries
- **WHEN** the server has libraries of type films, series and music
- **THEN** the group offers Übersicht, Films and Series only

#### Scenario: Server unreachable
- **WHEN** the Jellyfin server cannot be reached
- **THEN** the group header shows an amber dot with "Offline"

#### Scenario: Downloads entry
- **WHEN** a film has been downloaded
- **THEN** the group offers Übersicht, Films, Series and Downloads, and Downloads disappears again when the last download is removed

#### Scenario: Offline with downloads
- **WHEN** the server cannot be reached and downloads exist
- **THEN** the group header shows "Offline" and Downloads opens and plays its items
