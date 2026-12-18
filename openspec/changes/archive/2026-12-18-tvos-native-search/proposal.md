# Proposal

## Why

On Apple TV the Search tab cannot be used by voice. Its letter row is a set of plain buttons,
not a text field, so the Siri Remote's microphone button starts tvOS' own Siri instead of
dictating into the search. Dictation only works after moving down to the hint line and opening
tvOS' full-screen keyboard, although the hint says "Dictate with the Siri button". The letter
row was built because tvOS' search keyboard was said to cover the results (tvos-library,
decision D). A check on tvOS 27 shows the opposite: `.searchable` in the Search tab draws a
one-line letter row at the top and leaves the results below free, which is the layout the
design asks for.

## What Changes

- The Apple TV Search tab uses tvOS' own search field and keyboard row (`.searchable` in the
  `Tab(role: .search)`), so the microphone button dictates straight into the query and a
  nearby iPhone offers to type into it, as in Apple's apps.
- Removed: Fernsy's own letter row (a–z, ä, ö, ü, space, delete), the query line above it and
  the hint line "Dictate with the Siri button or type on your iPhone" with its hidden text field.
- Results (live TV, then films and series) stay as they are and still update while typing;
  Down from the keyboard row reaches them.
- The `IPTV_SEARCH` debug switch keeps filling the query (store screenshots).
- UI tests that used the letter row or the `search.field` card type through the system field.

Out of scope:
- The categories search in "Alle Kategorien": selecting it already opens tvOS' text entry with
  dictation, and `.searchable` outside the Search tab opens the same full-screen entry, so
  switching it gains nothing. It keeps the shared `TVTextEntry` component.
- The assistant overlay and the sign-in forms (they keep `TVTextEntry`).
- Search on iPhone, iPad and Mac (they already use `.searchable`).
- Siri voice commands such as "search Fernsy for …" on Apple TV.
- New store screenshots: the next `scripts/store-media.sh` run picks up the new look.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `apple-tv`: "Search input on Apple TV" takes the query from tvOS' search keyboard row with
  dictation and iPhone typing instead of Fernsy's letter row; "Text fields on Apple TV" no
  longer covers the search field, whose scenario now describes the system keyboard row.

## Impact

- `FernsyTV/Screens/JellyfinSearchScreens.swift` (`SearchScreen`).
- `FernsyTV/Localizable.xcstrings`: the hint line's string goes; the prompt reuses "Channels,
  shows, movies, series".
- UI tests: `FernsyTVUITests/SearchUITests.swift`, `TabsUITests.swift`
  (Search tab marker), `VODSwitchUITests.swift`, possibly `UITestSupport.swift`.
- DEVELOPMENT.md where it describes the letter row or `search.field`.
- No change to the search index, matching or results logic in FernsyCore.
