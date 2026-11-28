# Tasks

## 1. Shared rule (FernsyCore)

- [x] 1.1 Page target for a `JFItem`: series item, season id to select, episode id to show; minimal series item from `seriesId`/`seriesName`/`seriesPrimaryImageTag` when the cached library has none
- [x] 1.2 Card title and second line for seasons ("Staffel N" from `indexNumber`, own name without a number) and episodes (series name, "S2 F4"); German and English strings
- [x] 1.3 Unit tests: season, episode, series, film, series missing from the cache, season without number

## 2. Series pages take a selection

- [x] 2.1 Mac `JellyfinSeriesDetailView`: optional initial season and episode, episode scrolled into view; `JellyfinItemDetailView` routes by the page target
- [x] 2.2 Apple TV `SeriesScreen`: optional initial season and episode, focus on the episode; `DetailScreen` routes by the page target
- [x] 2.3 iOS `SeriesPage`: optional initial season and episode, episode scrolled into view; `DetailPage` routes by the page target
- [x] 2.4 Unknown season id falls back to the page's own first season

## 3. Card texts

- [x] 3.1 Start "Zuletzt hinzugefügt" (`recentlyAdded()`) and the Übersicht poster rows on Mac, Apple TV and iOS use the shared title and second line

## 4. Verification

- [x] 4.1 Test Jellyfin (`scripts/jellyfin-test-server.sh`): a second series "Later Show" with two seasons, Season 1 watched, so `Items/Latest` returns "Season 2" as a Season item; the unwatched Fixture Show S01E03 comes as an Episode (checked with a read-only request); internet metadata off for the series library; the credits UI tests count only Fixture Show episodes
- [x] 4.2 UI test Apple TV (local test Jellyfin, `JF_TEST*`/`IPTV_JELLYFIN*` switches as in the existing Jellyfin UI tests): the season card in Übersicht › Zuletzt hinzugefügt opens the series with Staffel 2 selected; the episode card focuses its episode
- [x] 4.3 UI test iPhone/iPad: the season card opens the series page with Staffel 2 selected
- [x] 4.4 Mac on the local test Jellyfin (Fernsy Dev, `IPTV_SCENE=jellyfinHome:-:item:<id>` now also finds Übersicht/Start items, window screenshots): the season opens Later Show with Season 2 selected; the episode opens Fixture Show scrolled to the highlighted S01E03. The Mac card text could not be shot (Recently Added lies below the window on this screen and is not built off-screen); it comes from the same `cardTitle`/`cardDetail` as Apple TV and iOS, covered by `JellyfinPageTargetTests`
- [x] 4.5 Existing Jellyfin UI tests on the local test Jellyfin: Apple TV 33 of 34 pass (AutoSignIn, ContinueToSeries, ContinueWatchingSync, JellyfinEdges, Library, JellyfinSignIn, JellyfinOverview, NextEpisodeCredits, NewSeason, SubtitleOverlay, DetailPages, Start); iOS NewSeason and NextEpisodeCredits pass. Adapted to the second fixture series: `testNextPosterShowsAtTheEdge` moves down until Recently Added is on screen, `testSeriesOffersTheNextEpisode` picks Fixture Show by name, the credits tests count only Fixture Show, the new tests set their watched states. Failing on `main` as well (order-dependent, not this change): Apple TV `testFilmResumesAndStartsOver` in the full suite, iOS `testComingBackShowsWhatWasWatchedElsewhere`, iPad `testChosenSubtitleIsShown`
