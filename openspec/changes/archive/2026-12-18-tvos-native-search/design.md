# Design

## Context

`SearchScreen` (`FernsyTV/Screens/JellyfinSearchScreens.swift`) draws its own query line, a row
of 31 focusable buttons (a–z, ä, ö, ü, space, delete) and a `TVTextEntry` hint line whose
hidden `UITextField` opens tvOS' full-screen keyboard. The screen sits in
`SwiftUI.Tab(value: .search, role: .search)` in `RootScreen`. Results come from
`model.liveSearchHits(query)` and `model.vodSearchHits(query, in:)`, keyed only on the `query`
string. See proposal.md for why the letter row fails for dictation.

Check done during exploration (2026-12-15, throwaway app on the tvOS 27 simulator): a
`NavigationStack { ScrollView { … } .searchable(text:prompt:) }` inside a `Tab(role: .search)`
shows the search field with a one-line keyboard row (globe, 123, SPACE, a–z, delete) at the top
and the scroll view's rows below, fully visible. Focus entered the Search tab on the tab bar.

## Goals / Non-Goals

**Goals:**
- The Siri Remote's microphone button dictates into the query whenever the keyboard row has the
  focus, and a nearby iPhone offers to type, both without an extra screen.
- Results, their order and their actions do not change.

**Non-Goals:**
- Changing `TVTextEntry` or the other screens that use it.
- Search suggestions or tokens (`.searchSuggestions`, scopes).

## Decisions

### A. `.searchable` on the Search tab's content

`SearchScreen` keeps its `NavigationStack` and `ScrollView` of results and adds
`.searchable(text: $query, prompt: Text("Channels, shows, movies, series"))`, the prompt iOS
already uses (German string exists in the FernsyTV catalog). The query line, the letter row, the
hint line, `keys` and `type(_:)` go. `query` stays the single source for the results, so
`liveHits`, `vodHits`, the "Nothing found" line and the `IPTV_SEARCH` switch keep working
unchanged.

Rejected:
- Keeping the letter row and opening tvOS' keyboard as soon as the tab appears: that is the
  full-screen keyboard, which hides the results, and Back from it leaves the tab empty-handed.
- A microphone button of our own: tvOS has no public API to start dictation or read the Siri
  Remote's microphone from an app.
- Keeping the letter row next to `.searchable`: two keyboards for one query, and the microphone
  button still opens Siri while the custom row has the focus.

This reverses tvos-library decision D ("`.searchable` alone … its tvOS keyboard covers the
results"). New reason: on tvOS 27 the search keyboard is a single row at the top and leaves the
results visible (checked above), and the custom row cannot take dictation.

### B. The categories search keeps `TVTextEntry`

"Alle Kategorien" hides the navigation and tab bars and puts its search capsule next to the
title. Selecting it already opens tvOS' text entry, where dictation and iPhone typing work.
`.searchable` outside the search tab would open the same full-screen entry, so there is nothing
to gain and the custom layout would be lost. tvos-text-fields decision C ("Search fields use the
same component") now covers only the categories search.

### C. Focus between keyboard row and results

The results stay one `.focusSection()` so Down from any key reaches the first result on the
left, and Up from a result returns to the keyboard row. If the system row does not hand focus
down into a `ScrollView` inside the searchable container, the fallback is
`.defaultFocus` on the first result within the results section; this is checked by a UI test.

### D. UI tests type through the system field

The letter-row checks (`key.a`, `key.delete`, `search.query`) go; they tested Fernsy's own row.
Tests reach the Search tab, move Down into the keyboard row and use `app.typeText(_:)`, reading
the query from `app.searchFields.firstMatch.value`. The Search tab marker in `TabsUITests` becomes
`app.searchFields.firstMatch`. `typeOnKeyboard` is not used for the Search tab: there is no
full-screen keyboard to close with Menu, and Menu would leave the tab.

Rejected: keeping `search.field` as an identifier on the searchable field. tvOS assigns the
field itself; `app.searchFields.firstMatch` is unique on that screen.

## Risks / Trade-offs

- [ä, ö, ü have no own keys in the system row] → Click-and-hold on a, o, u offers them in tvOS'
  keyboard, and the search folds diacritics anyway (`makeSearchKey`; `ShowSearchTests` finds
  "Tatort: Münster" for "MUNSTER"). As built: holding Select on o in the simulator's keyboard
  row showed ò ó ô ö ǒ œ ø õ ō ő.
- [Dictation cannot be checked in the simulator or in UI tests] → The user checks once on the
  real Apple TV with a Release build (task 4.2); the UI tests cover typing. As built: with the
  focus in the keyboard row the simulator shows tvOS' hint "Hold (mic) to dictate in English"
  next to the field, which the old letter row never did.
- [Focus may land on the tab bar or results unexpectedly after typing] → UI test for Down from
  the keyboard row to the first result (spec scenario "From the keyboard to the results").
- [Store screenshot 07-search changes its look] → Accepted; the next `scripts/store-media.sh`
  run uses `IPTV_SEARCH` as before.

## Migration Plan

None: no stored data changes. Rollback is reverting the change's commit.
