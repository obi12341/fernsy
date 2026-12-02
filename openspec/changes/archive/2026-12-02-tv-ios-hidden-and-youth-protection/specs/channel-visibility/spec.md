## ADDED Requirements

### Requirement: Showing hidden items again on Apple TV, iPhone and iPad
Settings on the Apple TV, iPhone and iPad SHALL offer "Ausgeblendet" while an IPTV account is
signed in. It SHALL list the account's hidden live categories and hidden channels by name, those
the current catalog still has, and show an item again with one tap or click, everywhere the
hiding applied. "Alle einblenden" SHALL show all of them at once. With nothing hidden, the page
SHALL say so. Showing an item again SHALL be stored and synced like hiding it.

#### Scenario: Category hidden by mistake on the iPhone
- **WHEN** the user hid the category "Sport DE" on the iPhone and opens Settings › Ausgeblendet
- **THEN** "Sport DE" is listed, and tapping it brings it back to Live TV and "Alle Kategorien" with its channels

#### Scenario: Showing everything on the Apple TV
- **WHEN** two categories and three channels are hidden and the user chooses "Alle einblenden"
- **THEN** all of them appear again in Live TV, the guide and zapping, and the page says nothing is hidden

#### Scenario: Hidden on the Mac
- **WHEN** a channel was hidden on the Mac and iCloud sync brought it to the iPad
- **THEN** the iPad lists it under Ausgeblendet and can show it again
