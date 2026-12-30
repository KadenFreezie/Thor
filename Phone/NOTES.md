# Thor on iPhone and iPad: notes for the next chat or agent

Read this before changing Phone/. Keep it up to date, and short.

## How it is put together
- `Phone/project.yml` builds `Phone/App`, all of `Core/`, the engine, and these files of the TV app: Artwork, TitleTypes, JellyfinHome,
  SportsModel, LaunchAnimation, LaunchSound, Loading, IconMoves, Sync. A TV file used here must also be in the paths of `.github/workflows/phone.yml`.
- A TV file that is mostly tvOS screens is not listed: what the phone needs from it moves into a file of its own.
- The shared files ask for a few TV types (`AppModel`, `Demo`, `Kept`, `Theme`, `Stay`, `\.motion`): `PhoneStandIns.swift` holds small ones.
  A new TV-only name in a shared file breaks the iPhone build: add it there, or keep it out of the shared file.
- Images the TV marks `tv` only (Shield, LaunchShield) are copied into `Phone/Assets.xcassets` as universal.
- Sync is the TV's `Sync.swift`; `PhoneModel` gives what it asks of an app. The phone uses the first profile only and never writes
  the household or the logins (it only takes the TV's over). The sign-in screen uses a guest `PhoneModel` (demo server) so that an account can bring the TV login.
- `LaunchAnimation` draws on a 1920x1080 stage by default. The phone passes a stage of its own shape.
- No two Swift files with the same name anywhere. Phone files start with `Phone`.
- Only the GitHub build can compile it. Errors: `errors.txt` of the release `phone-failed-<n>`. Out: release `phone-<n>`, ThorPhone.ipa.
- Signed and installed by Kaden with Sideloadly from a Windows PC.

## Screens
PhoneApp (launch, tabs) · PhoneModel (state) · PhoneHome · PhoneLive · PhoneSports (games, game, leagues, teams, tables) ·
PhoneTitles + PhoneDetail (movies, shows, seasons) · PhoneSearch · PhonePlayer · PhoneSettings (and Jellyfin sign-in) · PhoneAccount (Thor account) · PhoneParts (cards, rows)

## Look
The same as on the TV: black, white, Liquid Glass, the shield, the TV menu's icons and Home's order, the accent color.
No live TV in Home's big picture. Motion: press spring, rows that settle in on scroll, posters that zoom into their page, the shield while loading.

## Confirmed on the iPhone by Kaden
Sign-in, launch, live playback (phone-3). Nothing since. Jellyfin: not tried. iPad: nothing.

## Not ported
VLC, picture-in-picture, Skip Intro, recordings, catch-up, multiview, reminders, syncing of other profiles, Jellyfin logins, Trakt and Simkl, lists and Discover, profiles,
hidden or renamed channels, score strip in the player.
