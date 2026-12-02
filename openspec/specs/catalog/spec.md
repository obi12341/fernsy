# catalog Specification

## Purpose
Shows the provider's live channels, movies and series in a three-column library (section,
category, content) with search, favorites and an offline-first cache.

## Requirements

### Requirement: Library sections and categories
The sidebar SHALL list Start at the top, selected when the app opens. With an IPTV account it
SHALL list Live TV, Movies, Series, Favorites and Recordings, leaving out Movies or Series while
switched off; with a Jellyfin account also the Jellyfin group. The second column SHALL list the
section's categories with item counts, an "All" entry and a filter field. Recordings SHALL show
how many run ("1 läuft"); the sidebar footer the IPTV server, expiry date and last catalog update.

#### Scenario: Choosing a category
- **WHEN** the user selects a category in the Movies section
- **THEN** only the movies of that category are shown

#### Scenario: Only a Jellyfin account
- **WHEN** the user is signed in to Jellyfin but not to IPTV
- **THEN** the sidebar shows Start and the Jellyfin group

#### Scenario: Recording in progress
- **WHEN** a recording runs
- **THEN** the Recordings entry in the sidebar shows "1 läuft" in red next to its name

#### Scenario: Series switched off
- **WHEN** "Serien" is switched off in Settings › Accounts
- **THEN** the IPTV group lists Live TV, Movies, Favorites and Recordings

#### Scenario: Opening the app
- **WHEN** the user opens the library window
- **THEN** Start is selected

### Requirement: Adult categories hidden by default
Categories whose names mark them as adult content SHALL be hidden unless "Show adult
categories" is enabled in Settings. This only hides them; it is no parental lock. Settings ›
Youth protection SHALL list the categories detected as adult content with their names as
delivered.

#### Scenario: Default
- **WHEN** a provider offers a category named like "XXX" or "Adult"
- **THEN** it does not appear until the user enables the setting

#### Scenario: Checking what is hidden
- **WHEN** the user opens Settings › Youth protection
- **THEN** the detected adult categories of live TV, films and series are listed by name

### Requirement: Movies and series browsing
Movies and series SHALL be shown as poster grids with rating, favourite and resume progress
on the poster, sortable by newest, name or rating through a visible segment. The detail view
shows the backdrop under the toolbar without the category column, the runtime as hours and
minutes, "Resume" with position and remaining time, the plot and a details list (director,
cast, genre, format); series show seasons as a segment and their episodes.

#### Scenario: Opening a series
- **WHEN** the user opens a series and picks a season
- **THEN** that season's episodes are listed and can be played

#### Scenario: Film started earlier
- **WHEN** the user stopped a film at 1:12:40 of 2:04:00
- **THEN** its poster shows the progress and the detail offers "Fortsetzen · 1:12:40 · noch 51 Min."

### Requirement: Favorites
Channels, movies and series SHALL be markable as favorites with a star; the Favorites
section groups them by kind. Favorites are stored locally.

#### Scenario: Marking a favorite
- **WHEN** the user stars a channel
- **THEN** it appears under Favorites › Channels, also after a relaunch

### Requirement: Cached catalog, refreshed in the background
The last downloaded catalog SHALL be shown immediately from disk at launch and refreshed
in the background (live channels first); the refresh repeats every 6 hours and on request
(toolbar button, ⌘R).

#### Scenario: Launch with a cached catalog
- **WHEN** the app starts and a catalog of this account is cached
- **THEN** the library is usable before the network refresh completes

### Requirement: Watched episodes and the next episode
An IPTV episode played to its end (within its last 90 s) SHALL count as watched and show
"Gesehen" with a check mark. The series detail SHALL offer "Nächste Episode" naming season,
episode and title, chosen by the same rule as on Apple TV and iPhone/iPad: the episode with a
resume position, otherwise the one after the last watched episode (by season and episode number),
the first one when none is watched and the last one when all are; it also carries "Als Nächstes".

#### Scenario: Continuing a series
- **WHEN** episodes 1 and 2 of season 1 were watched to the end
- **THEN** the main action reads "Nächste Episode · S1 F3 · <title>" and episode 3 is labelled "Als Nächstes"

#### Scenario: A skipped episode
- **WHEN** episodes 1 and 3 of season 1 were watched to the end and episode 2 was not
- **THEN** "Nächste Episode" names S1 F4, as on the Apple TV

### Requirement: Adult channels in Zuletzt gesehen
Settings › Youth protection SHALL offer "Erwachsenen-Sender unter „Zuletzt gesehen“
anzeigen", off by default. While it is off, adult channels (marked as adult by the provider
or in a category detected as adult) SHALL NOT appear in "Zuletzt gesehen", in the list, the
guide or the entry's count. The history keeps them, so turning the setting on shows them
again. The setting is disabled while adult categories are not shown, because adult channels
are hidden everywhere then.

#### Scenario: Default
- **WHEN** adult categories are shown and the user has watched an adult channel and then "Nordlicht 1"
- **THEN** "Zuletzt gesehen" lists "Nordlicht 1" but not the adult channel

#### Scenario: Setting turned on
- **WHEN** the user turns on "Erwachsenen-Sender unter „Zuletzt gesehen“ anzeigen"
- **THEN** the adult channel appears in "Zuletzt gesehen" again, in the order it was watched

#### Scenario: Adult categories hidden
- **WHEN** "Erwachsenen-Kategorien anzeigen" is off
- **THEN** the new setting is disabled and adult channels do not appear in "Zuletzt gesehen"

### Requirement: IPTV films and series can be switched off
Settings › Accounts › IPTV SHALL offer the switches "Filme" and "Serien", both on by default.
A switched-off kind SHALL NOT appear in the sidebar, the search or Favorites, and SHALL NOT be
downloaded or kept in the cache. Its favorites, watched marks and resume positions SHALL be
kept. Switching a kind on again SHALL download it right away.

#### Scenario: Jellyfin user switches films off
- **WHEN** the user switches "Filme" off in Settings › Accounts
- **THEN** the Movies section disappears from the sidebar and the next catalog refresh does not download films

#### Scenario: Open section switched off
- **WHEN** the Series section is open and the user switches "Serien" off
- **THEN** the library shows Live TV

#### Scenario: Switched on again
- **WHEN** the user switches "Filme" on again
- **THEN** the films are downloaded, the Movies section returns and earlier film favorites and resume positions are shown again

### Requirement: Start on the Mac
Start SHALL show the rows of Start on Apple TV, built by the same rules: the large entry over its
backdrop, then Jetzt live, Weiterschauen, Nächste Folge, Heute Abend, Zuletzt hinzugefügt, the
largest categories and genres, Deine Aufnahmen and Bestbewertet, each only with entries. Rows
SHALL page with previous/next buttons. While the pointer is over the large entry, its backdrop
SHALL move as on Apple TV; otherwise it SHALL rest.

#### Scenario: Continue from Start
- **WHEN** the user clicks "Fortsetzen" on the large entry for a partly watched film
- **THEN** the film plays in the player window from where the user stopped

#### Scenario: Live from Start
- **WHEN** the user clicks a channel in "Jetzt live"
- **THEN** the channel plays in the player window

#### Scenario: A later show
- **WHEN** the user clicks a show in "Heute Abend" that starts later
- **THEN** the app offers to record it

#### Scenario: Pointer over the large entry
- **WHEN** the pointer rests over the large entry
- **THEN** its backdrop zooms and pans slowly and stops when the pointer leaves

#### Scenario: Same rows on both devices
- **WHEN** the Mac and the Apple TV use the same IPTV account and Jellyfin server
- **THEN** Start lists the same rows in the same order on both

### Requirement: Start on the Mac follows the clock
While Start is shown, Jetzt live SHALL show the show on now with its progress, moving on to the
next show within a minute of the change, and Heute Abend SHALL leave out shows that ended. The
guides of Start's channels SHALL be loaded again when they run short, as in the channel list.

#### Scenario: Start left open
- **WHEN** Start stays open while a channel's show ends at 20:15
- **THEN** by 20:16 its card in Jetzt live shows the next show without leaving Start

#### Scenario: Tonight moves on
- **WHEN** Start stays open past 21:30
- **THEN** the row turns into "Demnächst" with what starts in the next two hours

### Requirement: Started episodes in Weiterschauen without opening their series
On the Mac, iPhone, iPad and Apple TV, "Weiterschauen" and the large entry of Start SHALL list a
started provider episode whose series is known, whether or not the series' page was opened on
this device or since the app started. The app SHALL load the missing episode lists itself, for the
series of the 20 most recently played started episodes at most, without opening a stream.

#### Scenario: After a relaunch
- **WHEN** the user stopped an episode yesterday on the iPhone and opens the app today after iOS ended it
- **THEN** "Weiterschauen" lists the episode with its series, episode number and time left, and
  tapping it resumes there

#### Scenario: Series started on another device
- **WHEN** the user started a provider series on the Mac that was never opened on the Apple TV
- **THEN** the Apple TV's "Weiterschauen" lists the episode, and the large entry shows it when it
  is the newest item to continue

#### Scenario: Series no longer in the catalog
- **WHEN** the series of a started episode is gone from the provider's catalog, or series are
  switched off for the account
- **THEN** the episode is not listed, and nothing is requested for it

### Requirement: Episode lists kept on the device
The apps SHALL keep the episode lists they load on the device, per provider account, and SHALL
use them to list started episodes at launch before the provider answered, also without a
connection. A series' page SHALL still show the episode list as the provider has it now, and the
kept list SHALL follow it.

#### Scenario: Opened without a connection
- **WHEN** the iPad is offline, and an episode was listed in "Weiterschauen" at the last launch
- **THEN** "Weiterschauen" lists it again

#### Scenario: New episode at the provider
- **WHEN** the provider added an episode to a series whose list is kept, and the user opens the series' page
- **THEN** the page shows the new episode

### Requirement: Youth protection on Apple TV, iPhone and iPad
Settings on the Apple TV, iPhone and iPad SHALL offer "Jugendschutz" with the Mac's two settings,
"Erwachsenen-Kategorien anzeigen" and "Erwachsenen-Sender unter „Zuletzt gesehen“ anzeigen", both
off by default and the second disabled while the first is off, the list of categories detected as
adult content in Live TV, Movies and Series by name, and the note that this is not a parental lock.

#### Scenario: Default on a new iPad
- **WHEN** the provider has a category "XXX Adult" and the user never changed Jugendschutz
- **THEN** the category, its channels and its films do not appear, and Jugendschutz lists it under the detected categories

#### Scenario: Showing adult categories on the Apple TV
- **WHEN** the user turns on "Erwachsenen-Kategorien anzeigen" on the Apple TV
- **THEN** the adult categories appear in Live TV, "Alle Kategorien" and the film and series grids, without restarting the app

### Requirement: Youth protection stays on the device
The Jugendschutz settings of the Apple TV, iPhone and iPad SHALL apply on that device only and
SHALL NOT be synced through iCloud. While "Erwachsenen-Kategorien anzeigen" is on, adult
categories and their channels, films and series SHALL show wherever the device lists live TV or
the IPTV library, by the same rules as on the Mac.

#### Scenario: Not synced
- **WHEN** the setting is on on the Mac and iCloud sync is on
- **THEN** the iPhone still hides adult categories until the setting is turned on there
