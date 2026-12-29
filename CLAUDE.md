# Notes for working on Thor

tvOS 26 live TV and sports app in SwiftUI. Logs in with Xtream or an M3U link. Plays with AetherEngine, and with VLC (TVVLCKit) where that can't.
No Mac: GitHub Actions compiles it, and Thor.ipa is sideloaded with atvloadly.
Where these notes and the code disagree, the code is right: correct the note.

## Building
- Two branches only: dev and stable. Never make another one, and never push
  to main: it is now called stable.
- Commit to dev. Kaden leaves commits and merges to Claude: no need to ask.
  No credit to Claude in them: no Co-Authored-By, no "Generated with", not as author.
- A push to dev builds, and publishes a pre-release, v4.0.<run number>, if the tests pass.
  It also cancels the build that is waiting or running, so fetch and look first: another chat may be working on dev.
- [skip ci] skips the build, for docs, notes and server/. It skips the Sync workflow too, which puts sync/ online:
  start that one by hand then.
- To release: merge the version Kaden tried and approved, by its tag and never as dev:
  `git merge --no-ff v4.0.83 -m "Release"` on stable, then push. Another chat may have
  put more on dev since. That same build becomes the latest release. Never work on stable itself.
- The GitHub build is the only real compile check. If it fails, the errors are in errors.txt
  of the release failed-<run number>.
- `swift test` runs the Core/ tests, on Linux too. For server/: `python3 -m unittest`.
  For sync/: `node --test --experimental-sqlite`.
- The repo is public: no logins, certificates or provider addresses, and nothing that leads to the scores server's
  own address. Add nothing that only works while it is public, see store/GOING_PRIVATE.md.
- Commit subjects become the release notes, which Thor shows in
  Settings > Profiles and Help > What's New. Write them for the viewer. Ones that start with
  "Internal" are left out there, but stand on GitHub and in Discord under "Behind the scenes" (tools/release-notes.sh).
- No GPL-only libraries. A new library needs its text in Licenses/, and a
  line in Licenses/NOTICE.txt and App/LicenseRows.swift.
- No two Swift files may have the same name, not even in different folders.
- VLCKit is pinned in the Podfile. Update it, or AetherEngine, in a release of its own.
  What differs from the original AetherEngine is in Packages/AetherEngine/CHANGES.md: keep it up to date.

## Saving usage
Kaden wants Claude to use as little as it can, and doesn't mind if updates take longer. Every step reads the whole chat again.
- Read only the parts of a file that matter: search first, then those lines. That goes before the thor-build skill's "read the whole file".
  Keep what commands print short.
- No screenshots, browser or helper agents unless he asks for them.
- Wait for a build with one command in the background that ends when the build does. No looking in between.

## Keep as is
- Bundle id com.kadenfreezie.odintv and keychain service "OdinTV".
  Changing them signs people out.
- The name Thor, the shield as icon, in the launch animation and as the loading sign, and the credit to Kaden Ward.
- In project.yml: AVKit, the nine AetherLib frameworks with embed: true, and the home row's CFBundlePackageType.
  They look unused, but without them Thor crashes or tvOS passes over the row.

## Design
- Like Odin, in tvOS Liquid Glass: black, graphite, white. No clutter, no duplicates.
- The accent (Core/Accent.swift) changes the highlight and the timeline,
  never the background.
- Live TV and sports first. Movies and TV shows are off by default, and share one page.
  The first start switches them on with Jellyfin, or without it where the provider has some.
- Player: up/down never changes channel. First Back hides the controls,
  second leaves, to the guide unless Settings says otherwise. Click pauses, a swipe rewinds. No buttons for either.
  Back asks before it closes a movie or an episode (askExit), and pauses it meanwhile, which saves the place.
  In movies and episodes a swipe only aims (PlayerModel.glide): a click goes there, Back or 6 seconds lets go.
- Guide: left opens the sections, in one of four ways (Core/SectionStyle.swift). Back closes them,
  then goes to the top, then to the menu.
- No LIVE label in the guide. The preview's quality stands after the channel's name.
- Back button: pages set model.stepPage and answer model.steps.
  MainView.back handles it.
- A text field must stay the same view while someone types: when the page around it is swapped, tvOS closes the keyboard.
- A list that scrolls needs room around its rows, or it cuts off the outline.
- An endless animation goes around its one effect, as in .animation(_) { $0.rotationEffect(...) }.
  withAnimation also takes along everything else that changes in that moment.
- How pages change, the highlight moves and icons move are each a choice (Core/Motion.swift). Everything that moves
  needs a still version, for when Animations is off or Reduce Motion is on.
- The left menu has six styles (MenuStyle in Core/Preferences.swift, Sidebar.swift). Closed, all but the
  strip leave nothing on screen: the highlight then enters through an unseen strip at the edge, the "door".
- Half of the icon's shield stands by Thor's name in the left menu (ShieldLook in Core/Preferences.swift,
  App/ThorShield.swift). Settings > Appearance > Left Menu previews each look.

## Settings
- Opens on nine tiles, three by three, with just a name (SettingsTiles.swift): keep it at nine.
  Everything visual goes under Appearance. What a row does is explained at the bottom of the page.
- A new setting needs its line in Core/Preferences.swift and one in init(from:) there, or it goes back to its default
  at every start. Then its row in SettingsView.swift, a line in Core/SettingsIndex.swift for the search,
  its value in SettingsTiles.swift, and docs/GUIDE.md. A new page needs its parent, for Back.
- The invite for the Discord goes in Community in SettingsTiles.swift.

## Map
- App/ThorApp.swift: shell, Back, reminder alert
- App/AppModel.swift: app state. Call rearrange() before a page swaps what holds the highlight.
- App/Theme.swift, Components.swift, Drawer.swift: buttons, rows, cards and the panel from the right. Look here before drawing a new one.
- App/SetupView.swift: the first start, with the shield as guide. model.needsSetup shows it, finishSetup ends it. account can be nil
  for good: Jellyfin alone is enough (model.ready). App/LoginView.swift: another TV login, from Settings.
- App/PhoneSetup.swift and Resources/setup.html: phone page
- Engine/ and Packages/AetherEngine: the engine, compiled apart from the app. App/EngineMemory.swift: channels and titles only VLC can play.
  PlayerModel has a tick of its own for films with it, tick(film:). App/CaptionView.swift draws the subtitles it reads. Next steps: docs/AETHER_PLAN.md.
- Core/LiveRecorder, LiveBuffer, LocalStream, LivePlace: pause and rewind.
  One download goes to disk, and both players read it from a local address.
- App/Carried.swift: hands a running channel from the guide to the player and back.
  Many plans allow one stream: ask makeRoom and hasRoom before opening a second.
- App/MultiScreen.swift: two to four channels at once
- App/Recordings.swift and Core/Recording.swift: recordings. They only run while Thor is on screen: tvOS stops everything else.
- Core/CatchUp.swift: shows from the provider's archive
- Core/ChannelFold.swift: copies of a channel as one entry
- Core/BigPlays.swift: scores as marks on the timeline, hidden until watched
- App/TitlesView.swift and Core/TitleShelves.swift: the page with movies and TV shows, and its four layouts
- Core/TitleLists.swift and App/ListStore.swift: rows for Home and Discover from Trakt's public lists and from links the viewer adds.
  Thor asks such a link for its list of lists and for their titles, never for streams: that keeps it fit for the App Store. The links can hold keys.
- App/Spotlight.swift: the big picture that goes on by itself, on Home (live games, then titles) and Discover (TitlesView with discover: true)
- App/DetailView.swift and Core/TitleInfo.swift: a title's page. The provider's information first, then TMDB's where the build has a TMDB_KEY. The builds have
  none, and it stays that way: Thor is to earn money, which TMDB allows only with a written agreement. A key from the viewer was left out for the same reason.
- Core/EpisodeMarks.swift: skipping intros and the next episode, from chapters or TheIntroDB. PlayerModel.lookAhead decides, OfferCard shows it.
- Core/Jellyfin.swift, App/JellyfinHome.swift and App/JellyfinRows.swift: the viewer's own Jellyfin server, whose movies and shows then stand in place
  of the provider's. The first asks the server, the second holds what it said and is app.jelly, the third signs in. Signed in per profile. Favorites and places
  are the server's and never go into Library. Pictures are noted as "jellyfin:...", because addresses can hold secrets. Name no particular server or add-on in public.
- App/SourcesScreen.swift: what such a server found for a title, to pick from. It is a PlayRequest with `choosing`, so it stands in the player's place and the
  player follows it there. Servers made of catalogs are asked for everything (JellyfinClient.CatalogAsk), and play the picked one once it was asked for by name.
- App/Storage.swift and Core/ListCache.swift: what is kept to load faster
- App/Sync.swift, Core/SyncState.swift and sync/: the same favorites and styles on every Apple TV, with a code.
  Encrypted on the Apple TV. Without SYNC_URL on GitHub, Thor leaves it out of Settings.
- Core/Tracking.swift and App/Tracker.swift: Trakt and Simkl, for movies and episodes only. The player reports to
  app.tracker, which picks the moments to send. No client secret, ever. Keys stay on the Apple TV and out of backups.
- App/SportsModel.swift and Core/ScoresFeed.swift: games, scores and tables from Thor's own scores server, which takes
  them from TheSportsDB. Its code is in server/. When it is down, Thor says so and goes on without scores.
- App/Trail.swift: what Thor was doing when it crashed, and what to switch off. New playback features that could crash are marked with Trail.risk.
- Core/TestLog.swift: what Thor did lately, for a phone to read. No addresses or logins in it.
- App/Demo.swift and Core/SampleGames.swift: made-up channels and games, shown when the server is "demo"
- HomeRow/ and Shared/: Apple TV home screen row
- store/: TestFlight, App Store, going private
- TODO.md: next ideas

## On a real Apple TV (as of v3.3.42, so before much of the above)
Seen working: reminders, launch animation, accent colors, rainbow outline.
Not confirmed: pause, rewind and swiping; big plays; guide preview to full screen
and back; sharpest channel for games; saved channel lists;
Storage; What's New; HDR; frame rate matching since its crash fix; iPhone photo
upload; backup and restore; Back inside Settings.
Home screen row: never showed up to v3.3.37. v3.3.39 added the extension's missing
package type. Settings > Appearance > Apple TV Home Screen says what stands in its way.
Everything new since then is unconfirmed too, until Kaden says it works.
