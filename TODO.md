# To do

## Waiting for Kaden

- Whether a movie with TrueHD 7.1 is heard now (Spider-Man: Across the Spider-Verse, source 1). On 4.0.135 VLC played it in silence, and with
  FFmpeg's own mixing down it played nothing. Since then VLC mixes it to stereo (`App/StereoSound.swift`). If it is still silent: the test log.
  Real surround for movies would take AetherEngine for them.

## Later: everything through AetherEngine

Kaden wants to switch fully to AetherEngine (2026-12-29). Live channels use it already, movies and episodes still play with VLC, in stereo.
- First: how it handles TrueHD 7.1 and DTS-HD, and whether 5.1 and Atmos reach a soundbar.
- Then what the player needs from it for titles: resume and seeking, length, audio tracks, subtitles inside the file and beside it, speed, chapters
  and skipping intros, the next episode, picking a source, headers for a Jellyfin source, and Trakt and Simkl.
- Selectable first, default in the release after, as it went for live channels. VLC steps in where it fails, and only goes once nothing needs it.
- Multiview, the guide's preview and recordings use VLC too: `grep -rn VLCMediaPlayer App`.
- `App/StereoSound.swift` goes when movies no longer play with VLC.

## In progress: lists, and trying Discover and Home (started 2026-12-29)

Done, not yet built or tried on a TV:
- Movies and TV has no All / Movies / TV shows / Genres / Browse all on top any more. The search field shows only when the highlight goes up to it
  from the first row. Movies or TV shows alone is now "Show" among the filters.
- Settings > Appearance > Search: what is searched, and the order of the results.
- Discover in the menu (`TitlesView(discover: true)`): only movies and TV shows, with a big picture that goes on by itself every few seconds, genres and
  rows. Home has the same picture (`App/Spotlight.swift`) with live games first, then titles. Kaden picked layout A for this.

Look at first on a TV: that Home and Discover start on the picture's first button, that up from it shows the search, and that the highlight stays put
when the picture changes.

Also done and not tried: rows on Home and Discover from Trakt's public lists (trending, popular, anime), the Trakt watchlist, and lists behind a link the
viewer adds (`Core/TitleLists.swift`, `App/ListStore.swift`). A Jellyfin server made of catalogs shows all its rows on Home.

Back in a movie or an episode asks before it leaves (`askExit` in `App/PlayerScreen.swift`). Not tried either: that Keep watching plays on, and that
Continue watching has the right place after Exit.

Next, in this order:
1. Simkl's watchlist, and the lists people make themselves at Trakt.
2. Adding a list link from the phone page, as for Jellyfin (`PhoneSetup.swift`, `Resources/setup.html`): typing one with the remote is tedious.

- TestFlight: `store/APP_STORE.md`, "Uploading" and "TestFlight". Everything on Thor's side is ready.
- App Store: `store/APP_STORE.md` has the listing, the notes for the reviewer and what must be true first.
- Going private before the App Store: `store/GOING_PRIVATE.md` has the steps, in order. Add nothing new that only works while this repository is public.
- A league added to `Core/Sports.swift` also goes in the list in `server/thor_scores.py`. TheSportsDB has no college softball, baseball,
  volleyball, soccer, lacrosse, field hockey, water polo or women's hockey, and no Little League.
- There are no college rankings: TheSportsDB has none, and the AP poll needs a licence.

## On hold

- Close-game alerts
- Picture in picture
- A PIN for single channels and groups
- Sync between Apple TVs
