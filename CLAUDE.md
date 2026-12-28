# Notes for working on Thor

tvOS 26 live TV and sports app in SwiftUI, with TVVLCKit and an Xtream login.
No Mac: GitHub Actions compiles it, and Thor.ipa is sideloaded with atvloadly.

## Building
- Two branches only: dev and stable. Never make another one, and never push
  to main: it is now called stable.
- Commit to dev. Kaden leaves commits and merges to Claude: no need to ask.
- A push to dev builds, and publishes a pre-release if the tests pass.
  [skip ci] skips it. It also cancels the build that is running, so fetch
  first: another chat may be working on dev.
- To release: merge the version Kaden tried and approved, by its tag and never as dev:
  `git merge --no-ff v4.0.83 -m "Release"` on stable, then push. Another chat may have
  put more on dev since. That same build becomes the latest release. Never work on stable itself.
- No GPL-only libraries. A new library needs its text in Licenses/, and a
  line in NOTICE.txt and App/LicenseRows.swift.
- The GitHub build is the only real compile check.
- `swift test` runs the Core/ tests, on Linux too.
- The repo is public: no logins, certificates or provider addresses.
- Commit subjects become the release notes, which Thor shows in
  Settings > About > What's New. Write them for the viewer. Ones that start with
  "Internal" are left out.
- VLCKit is pinned in the Podfile. Update it in a release of its own.

## Keep as is
- Bundle id com.kadenfreezie.odintv and keychain service "OdinTV".
  Changing them signs people out.
- The name Thor, the shield icon, the shield in the launch animation, the hammer as the loading sign, and the credit to Kaden Ward.

## Design
- Like Odin, in tvOS Liquid Glass: black, graphite, white. No clutter, no duplicates.
- The accent (Core/Accent.swift) changes the highlight and the timeline,
  never the background.
- Live TV and sports first. Movies and series are off by default.
- Player: up/down never changes channel. First Back hides the controls,
  second returns to the guide. Click pauses, a swipe rewinds. No buttons for either.
- Back button: pages set model.stepPage and answer model.steps.
  MainView.back handles it.
- A list that scrolls needs room around its rows, or it cuts off the outline.
- An endless animation goes around its one effect, as in .animation(_) { $0.rotationEffect(...) }.
  withAnimation also takes along everything else that changes in that moment.
- Pages change with Following in ThorApp.swift: from below going down the menu, from above going up.
- The left menu has six styles (MenuStyle in Core/Preferences.swift, Sidebar.swift). Closed, all but the
  strip leave nothing on screen: the highlight then enters through an unseen strip at the edge, the "door".
- Half of the icon's shield stands by Thor's name in the left menu (ShieldLook in Core/Preferences.swift, App/ThorShield.swift). Settings > Look and Feel > Left Menu previews each look.
- No LIVE label in the guide. The preview's quality stands after the channel's name.
- Settings opens on 16 tiles, four by four (SettingsTiles.swift): keep the grid full. Everything visual goes under Look and Feel. A new setting also needs a line in Core/SettingsIndex.swift, for the search. The invite for the Discord goes in Community there, and its logo in CommunityCard.

## Map
- App/ThorApp.swift: shell, Back, reminder alert
- App/AppModel.swift: app state. Call rearrange() before a page swaps what holds the highlight.
- App/PhoneSetup.swift and Resources/setup.html: phone page
- Core/LiveRecorder, LiveBuffer, LocalStream, LivePlace: pause and rewind.
  One download goes to disk, and both players read it from a local address.
- App/Carried.swift: hands a running channel from the guide to the player and back.
  Many plans allow one stream: ask makeRoom and hasRoom before opening a second.
- Core/BigPlays.swift: scores as marks on the timeline, hidden until watched
- App/Storage.swift and Core/ListCache.swift: what is kept to load faster
- Core/Tracking.swift and App/Tracker.swift: Trakt and Simkl, for movies and episodes only. The player reports to
  app.tracker, which picks the moments to send. No client secret, ever. Keys stay on the Apple TV and out of backups.
- App/SportsModel.swift and Core/ScoresFeed.swift: games, scores and tables from Thor's own scores server, which takes
  them from TheSportsDB. Its code is in server/. When it is down, Thor says so and goes on without scores.
- App/Trail.swift: what Thor was doing when it crashed, and what to switch off
- HomeRow/ and Shared/: Apple TV home screen row
- TODO.md: next ideas

## On a real Apple TV (as of v3.3.42)
Seen working: reminders, launch animation, accent colors, rainbow outline.
Not confirmed: pause, rewind and swiping; big plays; guide preview to full screen
and back; sharpest channel for games; saved channel lists;
Storage; What's New; HDR; frame rate matching since its crash fix; iPhone photo
upload; backup and restore; Back inside Settings.
Home screen row: never showed up to v3.3.37. v3.3.39 added the extension's missing
package type. Settings > Home Page > Apple TV Home Screen says what stands in its way.
