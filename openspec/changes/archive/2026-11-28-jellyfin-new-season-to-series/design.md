# Design

## Context

See proposal.md – Why. Jellyfin's `Items/Latest` (used per library for "Zuletzt hinzugefügt" on
Start and in Übersicht) groups new episodes: several new episodes of one season come back as a
`Season` item, a single one as an `Episode`, a whole new series as `Series`. Every device routes a
Jellyfin item to a page with one rule, "Series → series page, anything else → film page":
`DetailScreen` (Apple TV, `LibraryComponents.swift`), `DetailPage` (iOS, `LibraryViews.swift`),
`JellyfinItemDetailView` (Mac, `JellyfinViews.swift`). Season and episode items carry `seriesId`,
`seriesName`, `seriesPrimaryImageTag`; episodes also `seasonId`, `indexNumber`,
`parentIndexNumber`. The assistant tools already map Season/Episode to their series
(`MCPTools.swift`, `TVModel+Assistant.swift`), and the Mac has `seriesItem(for:)`, which only finds
series in the cached library.

The series pages pick their first season themselves (the next episode's season, else the first
or first unwatched season) and take no outside choice.

## Goals / Non-Goals

**Goals:**
- One shared rule in FernsyCore for "which page does this Jellyfin item open", used by all three
  routers, so the devices cannot drift apart again.
- Series pages that accept a season to select and an episode to show.
- Card titles that name the series for seasons and episodes.

**Non-Goals:**
- Changing what clicking a card does in Weiterschauen / Nächste Folge on Apple TV and iOS (it plays).
- A season page, or regrouping the server's "latest" answer.

## Decisions

1. **A page target in FernsyCore.** `JFItem` gets a small value describing its page: the series item,
   the season id to select and the episode id to show (nil for films and series). Season: series from
   `seriesId`, season = the season's own id. Episode: series from `seriesId`, season = `seasonId`,
   episode = its id. The routers switch on it: series target → series page with the selection,
   otherwise the film page as today.
   - Rejected: patching each router with `type == "Season"` checks – three copies of the same rule
     are how the dead end came about.

2. **Series item without the cache.** When the cached library has no item for `seriesId` (a series
   that arrived with the new season), the target builds a minimal series `JFItem` (id, name from
   `seriesName`, primary image tag from `seriesPrimaryImageTag`, type `Series`). The series pages
   already load the details, seasons and episodes by id, so the page fills itself in.
   - Rejected: loading the series before navigating – a network wait on a click, and it fails
     offline although the pages handle a missing detail already.

3. **Initial selection beats the page's own choice once.** The series pages take an optional season
   id and episode id. If given, the season is selected on first load instead of the next episode's
   season; afterwards the user's picker choice rules as now. The episode is scrolled into view on
   the Mac and iOS and gets the focus on the Apple TV once the episodes of that season are loaded.
   A season id the series does not list (stale card) falls back to the page's own choice.

4. **Card texts from one place.** FernsyCore gives the title and second line for a Jellyfin card:
   season → series name / localized "Staffel N" from `indexNumber` (falling back to the item's own
   name when there is no number, e.g. "Specials"); episode → series name / the existing episode line
   ("S2 F4"). Films and series keep their name and year. Start's `recentlyAdded()` and the poster
   rows of Übersicht on all devices use it. The card image stays the item's own poster (the season
   poster), falling back to the series poster as today.

## Risks / Trade-offs

- [Mac Weiterschauen/Nächste Folge posters now open the series instead of an episode page] → wanted:
  it matches IPTV episodes and the context menu's "Open Series"; Play stays in the context menu and
  in the card's own play action.
- [What `Items/Latest` groups depends on the server version and timing] → the rule covers Season,
  Episode and Series alike, so whatever the server returns has a working page.
- [Test fixture] → `Items/Latest` groups only *unwatched* new episodes: a series whose episodes are
  all new comes back as Series, a new season of a series whose earlier season was watched as Season,
  a single unwatched episode as Episode (checked on Jellyfin 12.4). The test Jellyfin therefore has
  "Later Show" with Season 1 watched (tasks 4.1).

## Notes from implementing

- Two existing shortcuts bent an episode straight to its series item and would have lost the
  selection: iOS Start's `info(_:)` and the Apple TV's `DetailTarget.series(for:jellyfin:)` (used by
  "Zur Serie" and the series page beneath the player). Both now hand on the season or episode itself,
  and `DetailScreen`/`DetailPage` route it. So "Zur Serie" from Weiterschauen/Nächste Folge also opens
  the series with the episode's season selected and the episode focused.
- The Apple TV and iPhone/iPad poster cards have no second text line: the season or episode line
  goes into the card's badge (where Start's "Zuletzt hinzugefügt" names the source otherwise); the
  Mac card puts it in place of the year.
- Mac screenshot runs: `IPTV_SCENE=jellyfinHome:-:item:<id>` now also finds items from Übersicht's
  and Start's rows (latest, resume, next up), so a season or episode page can be opened without input.
