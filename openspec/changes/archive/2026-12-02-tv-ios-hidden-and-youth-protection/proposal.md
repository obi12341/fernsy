# Proposal

## Why

On the Apple TV, iPhone and iPad a channel or a live category can be hidden (long press), but
nothing shows it again: only the Mac's Edit mode can, through iCloud sync, and only if sync is on.
A category hidden by mistake is gone for good on these devices. And adult categories are always
hidden there, with no setting to show them, while the Mac has "Show adult categories" and a list
of what it detected (Youth protection). Users with adult categories they want, or who want to
check what was hidden, have no way to do it on these devices.

## What Changes

- Settings on the Apple TV, iPhone and iPad get "Ausgeblendet" ("Hidden"): the account's hidden
  live categories and hidden channels by name, each shown again with one tap or click, and
  "Alle einblenden" ("Show All"). Only with an IPTV account; the list follows iCloud sync like
  the hiding itself.
- Settings on the Apple TV, iPhone and iPad get "Jugendschutz" ("Youth Protection") as on the Mac:
  "Erwachsenen-Kategorien anzeigen" and "Erwachsenen-Sender unter „Zuletzt gesehen“ anzeigen", both
  off by default, and the list of detected adult categories of Live TV, Movies and Series. Turning
  the first on shows adult categories, their channels, films and series everywhere on that device
  (Live TV, guide, Start, search, Top Shelf, assistant), exactly as on the Mac.
- The settings stay on the device and are not synced: a child's iPad does not show adult content
  because a parent's Mac does.

Out of scope:
- A parental lock with a PIN (on no device; the Mac setting is not one either, and the text says so).
- A Mac-like Edit mode with checkboxes in Live TV on the Apple TV or iPhone.
- Changing how adult categories are detected (by name, `LiveRules.isAdultCategory`).

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `channel-visibility`: adds "Showing hidden items again on Apple TV, iPhone and iPad".
- `catalog`: adds "Youth protection on Apple TV, iPhone and iPad".
- `apple-tv`: "Channel actions on Apple TV" no longer says the Apple TV has no setting to show adult
  categories.

## Impact

- FernsyTV model (shared by Apple TV and iOS): the adult filters in `TVModel+Live.swift` and the
  library load in `TVModel+Library.swift` follow a new device setting; the library is rebuilt when it
  changes; unhiding through the existing `setHidden(..., false)`.
- Apple TV `SettingsScreen` and iOS `SettingsView`: two new rows and pages; German strings.
- The App Store age rating is 18+ already (content comes unfiltered from the provider); the App Review
  notes mention the setting.
- UI tests on the demo server with the existing debug switches for adult content.
