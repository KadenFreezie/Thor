# Notes for working on Thor

tvOS 26 live TV and sports app in SwiftUI, with TVVLCKit and an Xtream login.
No Mac: GitHub Actions compiles it, and Thor.ipa is sideloaded with atvloadly.

## Building
- A push to main builds and publishes a release. [skip ci] skips it.
- The GitHub build is the only real compile check.
- `swift test` runs the Core/ tests, on Linux too.
- The repo is public: no logins, certificates or provider addresses.

## Keep as is
- Bundle id com.kadenfreezie.odintv and keychain service "OdinTV".
  Changing them signs people out.
- The name Thor, the spear icon, and the credit to Kaden Ward.

## Design
- Like Odin, in tvOS Liquid Glass: black, graphite, white. No clutter, no duplicates.
- Live TV and sports first. Movies and series are off by default.
- Player: up/down never changes channel. First Back hides the controls,
  second returns to the guide.
- Back button: pages set model.stepPage and answer model.steps.
  MainView.back handles it.

## Map
- App/ThorApp.swift: shell, Back, reminder alert
- App/AppModel.swift: app state
- App/PhoneSetup.swift and Resources/setup.html: phone page
- HomeRow/ and Shared/: Apple TV home screen row
- TODO.md: next ideas

## Untested on a real Apple TV (as of v3.3.7)
iPhone photo upload, home screen row, frame rate matching, reminders,
backup and restore, Back inside Settings
