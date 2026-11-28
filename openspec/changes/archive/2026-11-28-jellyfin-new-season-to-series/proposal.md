# Proposal

## Why

When a whole new season lands on the Jellyfin server, "Zuletzt hinzugefügt" (Start and Jellyfin's
Übersicht) shows it as a card named only "Staffel 2". Opening it leads to a film page for the
season: no episodes, no season choice, a Play button that has nothing to play. It is a dead end on
every device. The same rows show a single new episode as an episode card, which opens a film page
for that one episode instead of its series.

## What Changes

- A Jellyfin season card opens the page of its series with that season selected, on the Mac,
  the Apple TV, iPhone and iPad.
- A Jellyfin episode card that opens a page (instead of playing) opens its series page with the
  episode's season selected and the episode shown in the list (focused on the Apple TV).
- Season and episode cards are titled with the series name; the second line says "Staffel 2" or
  "S2 F4".
- On the Mac, an episode poster in Weiterschauen and Nächste Folge therefore also opens its series
  page, as IPTV episodes already do ("Open Series").

Out of scope:
- Clicking a card in Weiterschauen or Nächste Folge on the Apple TV, iPhone and iPad keeps playing
  the episode; their long-press menu already offers "Zur Serie".
- IPTV series and episodes (they already open the series).
- A separate season page: the series page with its season picker stays the only place for seasons.
- What Jellyfin's "latest" endpoint groups into a season; Fernsy shows what the server returns.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `jellyfin-library`: adds "Seasons and episodes open their series" and "Season and episode
  cards name their series".

## Impact

- FernsyCore: one shared rule for the page of a Jellyfin item (series, season to select, episode to
  show), including a series item built from the season's or episode's series id and name when the
  series is not in the cached library; card title and second line for seasons and episodes.
- Mac: `JellyfinItemDetailView` and the series page (initial season, episode to scroll to); card
  texts in Start's "Zuletzt hinzugefügt" and Übersicht.
- Apple TV: `DetailScreen` and `SeriesScreen` (initial season, focused episode); card texts.
- iPhone/iPad: `DetailPage`, `SeriesPage` (initial season, episode scrolled into view); card texts.
- UI tests on the local test Jellyfin (it needs a season and an episode in "latest").
