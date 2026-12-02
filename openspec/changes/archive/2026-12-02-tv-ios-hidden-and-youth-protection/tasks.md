# Tasks

## 1. Model (FernsyTV, shared by Apple TV and iOS)

- [x] 1.1 `showAdult` / `showAdultInRecent` in `TVModel`, stored in UserDefaults (`library.showAdult`, `library.showAdultInRecent`), not synced
- [x] 1.2 Live: `isAdult`, `visibleCategories` and "Zuletzt gesehen" follow the settings by the Mac's rules
- [x] 1.3 Library: `apply(_:)` keeps adult film and series categories while `showAdult` is on; toggling re-applies the cached library; the unfiltered category lists stay available for the detected list
- [x] 1.4 Hidden lists for the page: hidden categories and channels of the account that the catalog still has, "show all"
- [x] 1.5 Debug switches `IPTV_TESTADULTCATEGORIES`, `IPTV_SHOWADULT`, `IPTV_ADULTRECENT` (in memory); hiding for tests uses the existing `IPTV_TESTHIDE=category:<id>,channel:<id>`

## 2. Apple TV settings

- [x] 2.1 Settings › Ausgeblendet: sections Kategorien and Sender, click shows again, "Alle einblenden", empty state; only with an IPTV account
- [x] 2.2 Settings › Jugendschutz: both toggles (second disabled while the first is off), note "not a parental lock", detected categories by section

## 3. iPhone and iPad settings

- [x] 3.1 Settings › Ausgeblendet as on the Apple TV (tap shows again)
- [x] 3.2 Settings › Jugendschutz as on the Apple TV
- [x] 3.3 German strings for both pages in the FernsyTV string catalog (shared with iOS)

## 4. Verification

- [x] 4.1 Apple TV UI test (demo server): hide a channel and a category, Settings › Ausgeblendet shows them, clicking brings each back to Live TV; "Alle einblenden" empties the page
- [x] 4.2 Apple TV UI test (demo server, `IPTV_TESTADULTCATEGORIES` on a live and a film category): hidden by default and listed under Jugendschutz; turning the setting on shows the category in Live TV and the film grid without restart
- [x] 4.3 iPhone/iPad UI test (demo server): unhide a hidden category from Settings › Ausgeblendet; Jugendschutz toggle shows an adult category (`IPTV_TESTADULTCATEGORIES`)
- [x] 4.4 Existing Live TV, Start and search UI tests on Apple TV and iOS still pass: Apple TV Assistant, FavoriteStar, Guide, LiveAndGuide, LiveTV, Search, Settings, Start, Tabs, TopShelf (`testPaddingApplies` asserted the old "no youth protection row" decision and now expects the rows); iPhone FernsyiOSUITests, GuideLongPress, GuideSourceSwitch
- [x] 4.5 App Store review notes (iOS, tvOS): the paragraph on Settings › Youth Protection and Hidden is in `docs/app-store.md` › Notes, to go into App Store Connect with the first iOS/tvOS version after 2.8.2 (2.8.1 is in review now and its notes cannot change)
