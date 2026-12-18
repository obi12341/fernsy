## MODIFIED Requirements

### Requirement: Search input on Apple TV
Search SHALL take the query from tvOS' own search field with its keyboard row at the top of the
Search tab, from dictation with the Siri Remote's microphone button while that keyboard row has
the focus, or typed on a nearby iPhone, and SHALL update the results while typing. The results
SHALL stay visible below the keyboard row and SHALL be reachable by moving down from it.

#### Scenario: Typing with the letter row
- **WHEN** the user clicks k, a, r, t in tvOS' letter row at the top of the Search tab
- **THEN** the search field reads "kart" and the results update after each letter

#### Scenario: Dictating a search
- **WHEN** the focus is in the Search tab's keyboard row and the user holds the microphone button and says "Tagesschau"
- **THEN** the search field reads "Tagesschau" and the results for it show, without tvOS' own Siri opening

#### Scenario: From the keyboard to the results
- **WHEN** results show and the user moves down from the keyboard row
- **THEN** the focus reaches the first result

### Requirement: Text fields on Apple TV
Text fields in the Apple TV app (the sign-in forms and the categories search) SHALL look as in
the design and show no system field platter: a sign-in field is a card with its label over the
value, the password as dots and the label alone when empty, and lifts and turns light on focus.
Selecting a field SHALL open tvOS' text entry (keyboard, dictation, typing on a nearby iPhone)
and the entered text SHALL show in the field afterwards.

#### Scenario: Focusing a sign-in field
- **WHEN** the focus moves to "Server Address" on the IPTV sign-in form
- **THEN** the field's card lifts and turns light, and no second shape or white bar appears inside it

#### Scenario: Entering a value
- **WHEN** the user selects "Username", types "demo" and returns
- **THEN** the card shows "demo" under its label

#### Scenario: Password stays hidden
- **WHEN** a password has been entered
- **THEN** the field shows dots, not the password

#### Scenario: Typing on the iPhone
- **WHEN** the user selects a sign-in field while an iPhone is nearby
- **THEN** the iPhone offers to type into it, as with a system text field

#### Scenario: Search field
- **WHEN** the user moves down from the tab bar into the Search tab
- **THEN** tvOS' search keyboard row has the focus, without a full-screen keyboard, and the query typed there updates the results
