# Thor on iPhone and iPad: notes for the next chat or agent

Read this before changing Phone/. Keep it up to date, and short.

## How it is put together
- `Phone/project.yml` builds `Phone/App`, all of `Core/`, the engine, and these files of the TV app: Artwork, TitleTypes, JellyfinHome,
  SportsModel, LaunchAnimation, LaunchSound, Loading, IconMoves, Sync, Tracker. A TV file used here must also be in the paths of `.github/workflows/phone.yml`.
- A TV file that is mostly tvOS screens is not listed: what the phone needs from it moves into a file of its own.
- The shared files ask for a few TV types (`AppModel`, `Demo`, `Kept`, `Theme`, `\.motion`): `PhoneStandIns.swift` holds small ones.
  A new TV-only name in a shared file breaks the iPhone build: add it there, or keep it out of the shared file.
- Images the TV marks `tv` only (Shield, LaunchShield) are copied into `Phone/Assets.xcassets` as universal.
- Sync is the TV's `Sync.swift`; `PhoneModel` gives what it asks of an app. Profiles arrive with sync and are switched on Home. The phone never writes
  the household or the logins (it only takes the TV's over). The sign-in screen uses a guest `PhoneModel` (demo server) so that an account can bring the TV login.
- `LaunchAnimation` draws on a 1920x1080 stage by default. The phone passes a stage of its own shape.
- No two Swift files with the same name anywhere. Phone files start with `Phone`.
- Only the GitHub build can compile it. Errors: `errors.txt` of the release `phone-failed-<n>`. Out: release `phone-<n>`, ThorPhone.ipa.
- Signed and installed by Kaden with Sideloadly from a Windows PC.
- TestFlight: Actions > Apple, "iPhone and iPad" (store/APP_STORE.md). The ID is `THOR_ID`: com.kadenfreezie.thor there, odintv when sideloaded.

## Screens
PhoneApp (launch, tabs) · PhoneModel (state) · PhoneHome · PhoneLive · PhoneSports (games, game, leagues, teams, tables) ·
PhoneTitles + PhoneDetail (movies, shows, seasons) · PhoneSearch · PhonePlayer · PhoneSettings (and Jellyfin sign-in) · PhoneAccount (Thor account) · PhoneSchedule (guide, reminders, catch-up) · PhoneAccounts (Trakt, Simkl, hidden) · PhoneNotices · PhoneParts (cards, rows)

## Look
The same as on the TV: black, white, Liquid Glass, the shield, the TV menu's icons and Home's order, the accent color.
No live TV in Home's big picture, and it picks as the TV does: lists and the first categories in turn, never the newest of everything. With Jellyfin signed in, only Jellyfin titles (Kaden). Motion: press spring, rows that settle in on scroll, posters that zoom into their page, the shield while loading.

## Confirmed on the iPhone by Kaden
Sign-in, launch, live playback (phone-3). Nothing since. Jellyfin, sync, trackers, reminders, catch-up: not tried. iPad: nothing.

## Not ported, and why
- Recordings: Kaden said not on iPhone or iPad.
- Apple TV only: highlight styles, the left menu, frame rate matching, the small picture in the guide, the home screen row.
- Jellyfin logins in sync: the Apple TV never syncs them either (docs/PRIVACY.md says so). Ask Kaden first.
- Home screen widget: Kaden said leave it.

## 2026-12-30, after the first try of phone-5
- Kaden reported: Movies spinner never ended, only one TV row, no grid guide, no profile picture. Added: PhoneGuide.swift (grid; default on iPad),
  All/Movies/TV Shows (All by default), an empty state with Try Again, category-by-category fallback, and App/ProfilePhoto.swift shared for Face.
  Moving pictures sync as a small copy in state["faces"] (SyncState.faces); the TV must be on a version that sends it. Why Movies came back empty is not known yet.

## Plan from 2026-12-30: bring over the rest (Kaden: "all of the stuff that appletv has", save usage, note as you go)
Do in this order, one commit each, tick when pushed. A new chat carries on at the first unticked line.
- [x] About Thor in Settings (PhoneAbout.swift). No What's New yet: the phone build has no release notes of its own.
- [x] Playback engines (pushed, watch the Phone build): the phone runs App/PlayerModel.swift with VLC (Phone/Podfile, MobileVLCKit 3.7.4).
      Phone/App/PhonePlayback.swift answers what it asks of the app; PhonePlayer.swift is only the screen. Screen-mode switching is `#if os(tvOS)`.
      A change to PlayerModel that asks the app for something new needs it in PhonePlayback too. Not yet on a device.
      Stubbed for now: recordings, other copies of a channel (versions(of:)), TMDB extras, the moving of a picture between guide and player.
- [x] Playback controls and settings (PhonePlayerExtras.swift): tracks, online subtitles, timing, shape, sleep, speed, skip and up next. Not on a device yet.
- [ ] Picture-in-picture and background sound
- [x] Recordings (App/Recordings.swift shared, PhoneRecordings.swift). Not on a device yet.
- [ ] Several channels at once (iPad)
- [x] "Who's watching?" and a PIN (PhoneProfiles.swift); Favorites and Recordings in the iPad sidebar.
- [x] Lists and Discover (PhoneDiscover.swift on the shared App/ListStore.swift; its TV views are now App/ListViews.swift).
## "Port the rest" (2026-12-31), in this order
- [x] Calendar of new episodes (PhoneCalendar.swift). Standings were already on each league's page.
- [x] Several channels at once (PhoneMulti.swift on App/MultiTile.swift, split out of MultiScreen.swift). Not on a device yet.
- [x] Guide search, profiles added and edited on the phone (they sync), update notice, list rows on Home. Backup: sync covers it.
- [x] Sound in the background, a setting that is off: untried, the engine may stop or crash without a picture.
- [ ] Picture-in-picture and background sound (need engine work, untestable without a device: last)
- Not possible yet: adding or editing profiles on the phone. It never writes the household in sync, so the TV's copy would undo it.

## 2026-12-30, from Kaden's screen recording
- Fixed: shield over Home's rows while loading, Home jumping when the big picture arrived, big picture filling a sideways phone,
  Live TV title missing over the guide, times drawn over "No favorites yet", "No guide" shown while still loading.
- Open: Jellyfin (catalogs) gave one shows list and no movies. Libraries that fail or come back empty are now asked once more and
  logged; Settings > Send the test log brings the log out. Next: read it.
- Seen, not changed: the group menu has names twice; a college basketball game said "Q1" (from the scores server).

## Kaden, 2026-12-31
- No recordings on iPhone or iPad. (App/Recordings.swift stays shared, as the player asks it things; nothing starts one.)
- An iPhone has five tabs, the last Search: Favorites, Calendar and Discover are on its page. No "More" tab.
- The accent has to show: tint everywhere, light from the top of each page, marks on row names, hearts.
- The look is the Apple TV's: its card shapes (PhoneShape, phoneCard), settings as tiles and rows as tiles (ThorList). No pills, no circles for buttons.
- Picture-in-picture: Engine/EnginePlayer.swift with the engine's own PictureInPictureSession, in App/PlayerModel.swift for iOS only. Not for what VLC plays. Untried on a device.
- Sources (PhoneSources.swift), several playlists, TV Guide and Connection settings (PhoneGuideSettings.swift). Untried on a device.
- 2026-12-30: ported copies of a channel (pick, split, dead one moves on; the fold switch), big plays in the player, extra XMLTV link,
  guide picked by hand, 24-hour clock, animations switch, Home rows and start page, movies/TV switches, category order,
  playlist details, more sound and picture choices, clearing saved files. Not on a device yet.
- 2026-12-30: guided tour (PhoneTour.swift), What's New (release notes made in phone.yml), reminder tap opens its channel,
  how often guide and channels update, editing a playlist's login.
- 2026-12-30, bug and speed pass: PhoneModel is made once per playlist (PhoneRoot); playing no longer remakes every list; search and
  the channel pickers no longer filter 100,000 rows at each redraw; a saved show opens its page; player menus get time to be read.

## "Port more" (2026-12-31)
- [x] Settings search (names from Core/SettingsIndex.swift: a new phone setting goes into `places` in PhoneSettings.swift, under the TV's name), Report a Problem page (PhoneLog.swift), missing player, picture and sound rows.
- [x] Customization and animations (PhoneMark.swift): accent outline and rainbow, page changes, moving icons (hearts only: the tab bar's icons are the system's), games and artwork in the big picture, compact guide. Not on a device yet. 2026-12-31: the choices of page change, icon motion, layout and launch look are gone, as on the Apple TV.
      "One after another" has no page-building version on the phone, so it isn't offered. Guide sections are still missing.
- [ ] Not on the phone yet either: backup and restore, past and upcoming days in the guide, ask before leaving, what's playing badges.

- 2026-12-31: screenshot check of iPhone and iPad (Phone/UITests/PhoneShots.swift; run: gh workflow run pictures.yml --ref dev -f check=true). Fixed from it: switches
  were solid white (PhoneSwitch), the player had no room for the name upright, the guide drew a time over "now", Live TV had a gap for its title.

## 2027-01-02
- Big picture (PhoneHero.swift) is shared: Home, and now Movies & TV (films only, shows only or both, by the chips). Discover has none yet.
- Home's top: profile picture on the left, Settings on the right, each its own plain glass. The tab bar and iPad sidebar are white with no accent:
  `.tint(.white)` on the TabView, and each page sets the accent again (PhoneTabPage). Not seen on a device yet.
