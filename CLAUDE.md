# Notes for working on Thor

tvOS 26 live TV and sports app in SwiftUI. Logs in with Xtream or an M3U link. Plays with AetherEngine, and with VLC (TVVLCKit) where that can't.
No Mac: GitHub Actions compiles it, and Thor.ipa is sideloaded with atvloadly.
Where these notes and the code disagree, the code is right: correct the note.

## How to work
Kaden wants Claude to use as little as it can, and doesn't mind if updates take longer. Every step reads the whole chat again.
1. Search in the folders that matter (App, Core), never from the root: Packages/AetherEngine is most of the code here.
2. Read only the lines that matter, and again only when they changed or you aren't sure: never guess to save a read. That goes before the thor-build skill's "read the whole file".
   But do read everything that calls or shares what you change: a wrong guess costs a build and a try on the TV.
3. Make the smallest change that does it, with the parts Thor already has.
4. Look at `git diff`, not at the files again. Run the smallest check that covers it.
5. Fix what the change broke, commit, and stop.

- Don't tidy, redesign or look for trouble elsewhere. A bug you happen to see: name it in a line, leave it.
- Stay out of Engine/, Packages/, server/ and sync/ unless the task is about them, or the cause turns out to lie there.
- Keep what commands print short: filter logs with rg, head or tail.
- A list the highlight goes through, with hundreds of rows: `LongList` (App/Drawer.swift) or `List`, not `LazyVStack` in a `ScrollView`, which stands still for seconds
  at a step (the guide's 932 groups, fixed in 4.0.173 after four tries). Measure first, with the stall timer in `SectionColumn`.
- Times on screen: `date.timeOfDay` or `date.dayAndTime` (App/Components.swift), so that the 24-hour clock holds everywhere.
- A big feature: first a short plan with the files it touches, and wait for his yes. Then build that, without planning again unless something blocks it.
- When he moves on to something unrelated in a long chat, suggest a new one, in a line.
- No screenshots, browser or helper agents unless he asks for them, except the two helpers below.

## Models
The cheapest that does it well. Use only the names haiku, sonnet and opus: they follow whatever Claude Code has now.
- Chats start on Sonnet (.claude/settings.json), which does nearly everything itself, small edits too: a helper starts from nothing and costs more than a small edit.
- A search through many files: the Explore helper with model haiku. One or two searches: do them yourself.
- Hard thinking: the thor-expert helper, on Opus. Kaden allows it without asking. It is for a fault where several parts of Thor work on each other
  (highlight or Back between screens, player handover, concurrency), a new subsystem or a large migration, or when a second try has failed.
  Not because something is important or touches many files. Find the lines first, then give it those, what was tried and one question. Then write the code yourself.
- Already on Opus: think for yourself, without thor-expert.

## Skills
Read the one that fits before changing its part, and no other: thor-ui (screens, highlight, Back, Settings), thor-playback, thor-titles (movies, Jellyfin, Trakt),
thor-release (releases, failed builds, libraries, what is confirmed on the TV). thor-build is long: only for highlight and Back faults, and before pushing
a change to the app, for its check and TV list. thor-build-shared is the same text: never load both.

Mockups: the ui-motion-kit plugin, only when Kaden asks for one. Load animated-mockups alone, no other skill of the plugin.
One screen, 1920x1080, black only (no light copy), in mockups/ (not committed), reusing mockups/motion.css and the choices in Core/Motion.swift.
He opens it himself: no screenshots. Build it in SwiftUI only after his yes.

## Building
- Two branches only: dev and stable. Never make another one, and never push
  to main: it is now called stable. Never work on stable itself.
- Commit to dev. Kaden leaves commits and merges to Claude: no need to ask.
  No credit to Claude in them: no Co-Authored-By, no "Generated with", not as author.
  This holds for every commit, iPhone and Apple TV alike. A cloud session can start with git set to Claude: before
  committing, `git config user.name "Kaden Freezie"` and `git config user.email 224462808+KadenFreezie@users.noreply.github.com`.
  Before pushing, `git log origin/dev..HEAD --format='%an %ae %cn %ce %B'` must not mention Claude or Anthropic.
- A push to dev builds, and publishes a pre-release, v4.0.<run number>, if the tests pass.
  One that changes only Phone/ builds the iPhone and iPad app (one file for both) and not the Apple TV one.
  Core/, Engine/, Packages/ and tools/engine.sh build both.
  It also cancels the build that is waiting or running, so fetch and look first: another chat may be working on dev.
- Push once, when the whole task is done and checked, never to try an idea.
- [skip ci] skips the build, for docs, notes and server/, never for a change to the app. It skips the Sync workflow too, which puts sync/ online:
  start that one by hand then.
- The GitHub build is the only real compile check. If it fails, the errors are in errors.txt
  of the release failed-<run number>.
- Wait for a build with one command in the background that ends when the build does. No looking in between.
  It is out once the release `v4.0.<run number>` exists: the Intel Mac may still be busy then. In a cloud session
  `gh run list` and `gh release list` don't work: use `gh api repos/KadenFreezie/Thor/...`.
- `swift test` runs the Core/ tests, on Linux too. In a cloud session without Swift, use the `swift:6.1-noble` Docker image (docs/PERFORMANCE.md). For server/: `python3 -m unittest`.
  For sync/: `node --test --experimental-sqlite`.
- The repo is public: no logins, certificates or provider addresses, and nothing that leads to the scores server's
  own address. Add nothing that only works while it is public, see store/GOING_PRIVATE.md.
- Commit subjects are the release notes: write them for the viewer. Ones the viewer wouldn't notice start with "Internal".
- No GPL-only libraries. A new or updated one: thor-release first.
- No two Swift files may have the same name, not even in different folders.

## Keep as is
- Bundle id com.kadenfreezie.odintv and keychain service "OdinTV".
  Changing them signs people out.
- The name Thor, the shield as icon, in the launch animation and as the loading sign, and the credit to Kaden Ward.
- In project.yml: AVKit, the nine AetherLib frameworks with embed: true, and the home row's CFBundlePackageType.
  They look unused, but without them Thor crashes or tvOS passes over the row.

## Design
- Like Odin, in tvOS Liquid Glass: black, graphite, white. No clutter, no duplicates.
- Live TV and sports first. Movies and TV shows share one page. They are switched on with Jellyfin, or without it
  where the provider has some, at the first start or when the first provider is added later.

## Map
- App/ThorApp.swift: shell, Back, reminder alert
- App/AppModel.swift: app state. Call rearrange() before a page swaps what holds the highlight.
- App/Tutorial.swift: the guided tour after the first start, also in Settings. Pages mark what it lights with .tourSpot
- App/Theme.swift, Components.swift, Drawer.swift: buttons, rows, cards and the panel from the right. Look here before drawing a new one.
- Core/ChannelFold.swift: copies of a channel as one entry
- Core/FineDetail.swift: real 4K and 1080p or stretched, from the detail in the picture. App/DetailWatch.swift looks while a channel plays, App/Check4K.swift goes
  through all 4K channels, App/Sharpness.swift keeps the answers. Read docs/FINE_DETAIL.md before changing it.
- App/Storage.swift and Core/ListCache.swift: what is kept to load faster
- App/Sync.swift, Core/SyncState.swift and sync/: the same favorites and styles on every Apple TV, with a code.
  Encrypted on the Apple TV. Without SYNC_URL on GitHub, Thor leaves it out of Settings.
- App/SportsModel.swift and Core/ScoresFeed.swift: games, scores and tables from Thor's own scores server, which takes
  them from TheSportsDB. Its code is in server/. When it is down, Thor says so and goes on without scores.
- Core/TestLog.swift: what Thor did lately, for a phone to read. No addresses or logins in it.
- App/Demo.swift and Core/SampleGames.swift: made-up channels and games, shown when the server is "demo"
- HomeRow/ and Shared/: Apple TV home screen row
- Phone/: the iPhone and iPad app, early. Its own project (Phone/project.yml), shares Core/, Engine/ and a few App/ files, built by
  the Phone workflow into the pre-release phone-<number>. Read and update Phone/NOTES.md with it.
- store/: TestFlight, App Store, going private
- TODO.md: next ideas
