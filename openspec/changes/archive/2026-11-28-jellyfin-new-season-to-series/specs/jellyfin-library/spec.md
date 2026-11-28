## ADDED Requirements

### Requirement: Seasons and episodes open their series
Wherever a Jellyfin season or episode opens a page instead of playing, Fernsy SHALL open the page
of its series, on the Mac, the Apple TV, iPhone and iPad. A season SHALL be selected on that page;
for an episode its season SHALL be selected and the episode shown in the list (on the Apple TV it
has the focus). This SHALL also work when the series is not yet in the cached library. No device
SHALL show a film page for a season or an episode.

#### Scenario: New season in Zuletzt hinzugefügt
- **WHEN** season 2 of a series was added on the server and the user opens its card in "Zuletzt hinzugefügt"
- **THEN** the series page opens with season 2 selected and its episodes listed

#### Scenario: New episode in Zuletzt hinzugefügt
- **WHEN** a single episode S2 F4 was added and the user opens its card in "Zuletzt hinzugefügt" on the Apple TV
- **THEN** the series page opens with season 2 selected and the focus on episode 4

#### Scenario: Series not cached yet
- **WHEN** a new season belongs to a series that the cached library does not contain yet
- **THEN** its card still opens the series page with that season selected

#### Scenario: Episode poster on the Mac
- **WHEN** the user clicks the poster of a Jellyfin episode in Weiterschauen on the Mac
- **THEN** the series page opens with the episode's season selected and the episode in view

### Requirement: Season and episode cards name their series
A card for a Jellyfin season or episode SHALL show the series name as its title and "Staffel N"
or "S N F M" (in English "Season N", "S N E M") as its second line.

#### Scenario: Season card
- **WHEN** season 2 of "Andor" appears in "Zuletzt hinzugefügt"
- **THEN** the card reads "Andor" with "Staffel 2" below
