# Design

## Context

See proposal.md – Why. The Apple TV and iOS apps share `TVModel` (FernsyTV/Model). Hiding goes
through `setHidden(_:_:)` for channels and categories into `visibility` (`ChannelVisibility`, per
account, synced by `TVModel+Sync`); only `true` is ever passed today (`ChannelListScreen`,
`AllCategoriesScreen`, iOS `LiveTVView`). Adult content is removed in two places: live through
`isAdult(_:)` / `visibleCategories` (`TVModel+Live.swift`, `adultCategoryIDs` from
`LiveRules.isAdultCategory`), films and series once when the cache is applied
(`TVModel+Library.swift` `apply(_:)`), so everything built on those lists (Start, search, Top Shelf,
assistant) never sees them. The Mac keeps `showAdult` and `showAdultInRecent` in UserDefaults
(`library.showAdult`, `library.showAdultInRecent`), not synced, with `YouthProtectionSettings`.
The Apple TV settings carried the comment "no youth protection rows (user decision 2026-10-26)";
the user reversed that on 2026-12-02 (this change).

## Goals / Non-Goals

**Goals:**
- A way back for every hidden category and channel on the Apple TV, iPhone and iPad.
- The Mac's youth protection settings and detected list on those devices, with the Mac's rules.

**Non-Goals:**
- A PIN lock; an Edit mode in Live TV; new adult detection.

## Decisions

1. **"Ausgeblendet" as a settings page, not an Edit mode.** One list with two sections (Kategorien,
   Sender), each row shows the item again on tap/click (`setHidden(_, false)`), plus "Alle einblenden".
   Channels hidden only through their category are not listed separately: showing the category brings
   them back, as the Mac's Edit mode says. Ids no longer in the catalog are not listed (the stored set
   keeps them, as channel-visibility requires).
   - Rejected: a Mac-like Edit mode in Live TV – checkboxes per row are slow with the Siri Remote and
     crowd the iPhone list; the settings page covers the "hidden by mistake" case at one place.
   - Rejected: dimmed hidden categories in "Alle Kategorien" – does not cover channels, so a second
     place would still be needed.

2. **Youth protection settings in the device's UserDefaults, same keys as the Mac.**
   `library.showAdult` and `library.showAdultInRecent` on the Apple TV and iOS, not added to the sync
   store. A child's device stays filtered whatever a parent's Mac shows.
   - Rejected: syncing them with the other settings – one switch on the Mac would unhide adult content
     on every family device.

3. **One adult rule, applied where the lists are made.** `TVModel` gets `showAdult` and
   `showAdultInRecent` (published). Live: `isAdult` and `visibleCategories` consult `showAdult`;
   "Zuletzt gesehen" leaves adult channels out unless both are on (Mac rule, catalog "Adult channels in
   Zuletzt gesehen"). Library: `apply(_:)` filters only while `showAdult` is off, and toggling it
   re-applies the cached library (no network) so grids, Start, search and Top Shelf follow at once.
   - Rejected: filtering in each view – the Mac had that and the Apple TV moved away from it so Start,
     search, Top Shelf and the assistant cannot drift (tvos-top-shelf design).

4. **The detected list from the unfiltered categories.** The page lists live, film and series categories
   for which `LiveRules.isAdultCategory` holds, by name, from the full category lists (kept beside the
   filtered ones), like the Mac's `YouthProtectionSettings`.

5. **Test switch.** The demo server has no adult category. A debug switch
   `IPTV_TESTADULTCATEGORIES=<category id,…>` treats those live, film and series categories as adult
   (in memory), next to the Mac's `IPTV_TESTADULT` for channels; `IPTV_SHOWADULT` / `IPTV_ADULTRECENT`
   set the two settings in memory as on the Mac.

## Risks / Trade-offs

- [App Review: a switch that reveals adult content] → the age rating is 18+ already because content
  comes unfiltered from the provider; the setting only stops hiding what the provider sends, and the
  review notes say so.
- [Re-applying the library on toggle with a big catalog] → it is the same in-memory decode as at launch
  (`IPTV_TESTBIGCATALOG` checks the cost); done off the main thread as the launch path does.

## Notes from implementing

- Hiding for tests already had a switch on the Apple TV and iOS: `IPTV_TESTHIDE=category:<id>,channel:<id>`
  (as on the Mac); only `IPTV_TESTADULTCATEGORIES`, `IPTV_SHOWADULT` and `IPTV_ADULTRECENT` are new there.
- Apple TV pitfall: after "Show All" the page had nothing focusable left, and the Siri Remote's Back did
  not leave it. The empty state is a focusable row ("Nothing is hidden") that goes back on click; the
  detected adult categories are focusable rows without an action, so a long list scrolls.
- The model keeps the last applied library (`lastLibraryCache`) and the unfiltered film and series
  category lists; turning "Show adult categories" on or off re-applies the library in memory, so grids,
  Start, search and Top Shelf follow without a download.
- iPad UI tests: the floating tab bar pages when the tabs do not fit, and "Settings" can sit half under
  "Search"; the test pages with "Next Page" before tapping it.
