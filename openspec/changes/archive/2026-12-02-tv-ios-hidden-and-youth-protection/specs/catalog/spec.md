## ADDED Requirements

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
