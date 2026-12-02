## MODIFIED Requirements

### Requirement: Channel actions on Apple TV
A long press on a channel row SHALL offer Aufnehmen (or stop the recording), adding to or
removing from the favourites, and hiding the channel. Favourites, recently watched channels
and hidden channels and categories SHALL behave as in the Mac app and be kept on the Apple TV;
pinned categories SHALL be kept per account. Categories marked as adult content SHALL stay hidden
unless Settings › Jugendschutz shows them, as in the Mac app.

#### Scenario: Hiding a channel
- **WHEN** the user long-presses a row and chooses "Ausblenden"
- **THEN** the channel disappears from Live TV, the guide and zapping, as in the Mac app

#### Scenario: Adding a favourite
- **WHEN** the user long-presses a row and chooses "Favorit"
- **THEN** the row shows the star and the channel is listed under "Favoriten"
