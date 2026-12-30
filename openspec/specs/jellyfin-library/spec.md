# jellyfin-library Specification

## Purpose
Lets the user browse the films and series of their Jellyfin server in Fernsy: libraries,
genres, home rows, details, watched status and favorites.

## Requirements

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

### Requirement: Libraries and genres as categories
For Films and Series the category column SHALL list "All", "Favorites", each library of that
type and the genres occurring in it, with item counts and the existing filter field.

#### Scenario: Two film libraries
- **WHEN** the server has the film libraries "Movies" and "Kids"
- **THEN** the category column lists All, Favorites, Movies, Kids and the genres

### Requirement: Poster grids with sorting
Films and series SHALL be shown as poster grids with title, year and rating, sortable by
recently added, name, release date and rating through a visible segment. Searching by title happens in the search across
all sources.

#### Scenario: Sorting by release date
- **WHEN** the user sorts films by release date
- **THEN** the newest releases come first

### Requirement: Watched status on posters
Posters and episodes SHALL show the server's watched status: a check mark when played, a
progress bar when partly watched, and for series the number of unwatched episodes.

#### Scenario: Partly watched film
- **WHEN** a film was stopped at 40 % on another Jellyfin client
- **THEN** its poster shows a progress bar at 40 %

### Requirement: Mark as watched or unwatched
Context menus and detail views SHALL offer "Mark as Watched"/"Mark as Unwatched" for films,
series, seasons and episodes; the change is written to the server and shown immediately.

#### Scenario: Marking a season
- **WHEN** the user marks season 2 of a series as watched
- **THEN** all its episodes show a check mark and the server reports them as played

### Requirement: Jellyfin favorites
Films and series SHALL be markable as Jellyfin favorites (star), stored on the server; the
"Favorites" category lists them.

#### Scenario: Favorite set in the web client
- **WHEN** a film was made a favorite in Jellyfin's web client
- **THEN** it appears under Films › Favorites in Fernsy with a filled star

### Requirement: Film detail
The film detail view SHALL show backdrop, poster, title, year, runtime, rating, genres,
overview, director and cast, the available versions' video/audio/subtitle languages, the
watched state, the favorite star and a Play button.

#### Scenario: Opening a film
- **WHEN** the user opens a film
- **THEN** its details and artwork are shown

### Requirement: Series detail
The series detail view SHALL show the series information, its seasons and, for the selected
season, the episodes with number, title, runtime, overview, thumbnail and watched state.

#### Scenario: Choosing a season
- **WHEN** the user selects season 3
- **THEN** the episodes of season 3 are listed in order

### Requirement: Cached library, refreshed in the background
The film and series lists SHALL be shown from a local cache at launch and refreshed in the
background; watched status and favorites SHALL be refreshed when a Jellyfin section opens.
A server that is not reachable keeps the cached library usable with an amber notice
("Jellyfin nicht erreichbar", the saved library is shown, "Retry"), and the sidebar and the
Übersicht header say "Offline" at the same time.

#### Scenario: Server offline
- **WHEN** the Jellyfin server is not reachable at launch
- **THEN** the cached films and series are shown with a notice that the server is offline

### Requirement: Jellyfin overview on the Mac
Übersicht SHALL show the server's name and state, then the content of Jellyfin's Übersicht on
Apple TV, built by the same rules: the suggestion with "Abspielen", "Anderer Vorschlag" and
"Details", Weiterschauen, Nächste Folge, Zuletzt hinzugefügt, the discovery rows, genre and
decade tiles that open a sortable grid, and the library in numbers. Rows without entries SHALL be
left out and rows SHALL page with previous/next buttons. Without the server, it SHALL use the
cached library.

#### Scenario: Another suggestion
- **WHEN** the user clicks "Anderer Vorschlag"
- **THEN** another unwatched, well-rated film takes the suggestion's place

#### Scenario: Browsing a decade
- **WHEN** the user clicks the tile "1990er"
- **THEN** a grid shows the library's titles from the 1990s, sortable by rating, name and year

#### Scenario: Paging with a mouse
- **WHEN** the user clicks the next button of a row with a mouse that only scrolls vertically
- **THEN** the row moves on by one page

#### Scenario: Next episode on the Mac
- **WHEN** a series has a next episode on the server
- **THEN** "Nächste Folge" shows it below Weiterschauen, and clicking it plays the episode

### Requirement: Start's Jellyfin rows follow the server when the app comes back
When the app comes back to the front on iPhone, iPad or Apple TV, or is activated on the Mac,
with a Jellyfin account signed in, it SHALL load the server's items to continue and next episodes
again, and Start SHALL show them without the user leaving it. The Mac SHALL ask at most once a
minute, however often the app is activated.

#### Scenario: Continued in another Jellyfin client
- **WHEN** the iPhone app is in the background with Start open, the user watches a Jellyfin film
  to minute 30 in another client, and opens the iPhone app again
- **THEN** "Weiterschauen" and the large entry show the film with that progress, without a tab change

#### Scenario: Episode finished elsewhere
- **WHEN** the user finishes an episode on the Mac while the Apple TV app is left, and opens the Apple TV app again
- **THEN** "Nächste Folge" shows the episode after it

#### Scenario: Server not reachable
- **WHEN** the app comes back to the front and the Jellyfin server does not answer
- **THEN** Start keeps the rows it had

### Requirement: Seasons and episodes open their series
Wherever a Jellyfin season or episode opens a page instead of playing, Fernsy SHALL open the page
of its series, on the Mac, the Apple TV, iPhone and iPad. A season SHALL be selected on that page;
for an episode its season SHALL be selected and the episode shown in the list (on the Apple TV it
has the focus). This SHALL also work when the series is not yet in the cached library. No device
SHALL show a film page for a season or an episode.

#### Scenario: New season in Zuletzt hinzugefügt
- **WHEN** season 2 of a series was added on the server and the user opens its card in "Zuletzt hinzugefügt"
- **THEN** the series page opens with season 2 selected and its episodes listed

#### Scenario: New episode in Zuletzt hinzugefügt
- **WHEN** a single episode S2 F4 was added and the user opens its card in "Zuletzt hinzugefügt" on the Apple TV
- **THEN** the series page opens with season 2 selected and the focus on episode 4

#### Scenario: Series not cached yet
- **WHEN** a new season belongs to a series that the cached library does not contain yet
- **THEN** its card still opens the series page with that season selected

#### Scenario: Episode poster on the Mac
- **WHEN** the user clicks the poster of a Jellyfin episode in Weiterschauen on the Mac
- **THEN** the series page opens with the episode's season selected and the episode in view

### Requirement: Season and episode cards name their series
A card for a Jellyfin season or episode SHALL show the series name as its title and "Staffel N"
or "S N F M" (in English "Season N", "S N E M") as its second line.

#### Scenario: Season card
- **WHEN** season 2 of "Andor" appears in "Zuletzt hinzugefügt"
- **THEN** the card reads "Andor" with "Staffel 2" below
