# To do

## Waiting for Kaden

- Whether the lists moved to `LongList` (App/Drawer.swift) look and move right: "Edit this list", Reorder, Hide groups, past
  shows, teams, the player's channel list and several channels at once. The guide's programmes and the poster grids are still
  lazy stacks and grids: change them only if they lag.
- Whether "Copy the log" now copies on an iPhone, and left on the first pick of the big picture opens the menu.
- Whether films with TrueHD are heard now, "Trolls Band Together" and "Spider-Man: Across the Spider-Verse", source 1. VLC plays TrueHD in silence
  (his log from 4.0.142), so Thor goes to the file's Dolby Digital by itself since the build after that. The log then says "left sound".

## Next: everything through AetherEngine

Kaden wants to switch fully to AetherEngine (2026-12-29). Live channels use it already. Movies and episodes do since the build after 4.0.144.
**The plan with all steps is in `docs/AETHER_PLAN.md`.** Step 5 is next: recordings, past shows, the guide's preview and multiview.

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

Not tried either: the Simkl watchlist and your own Trakt lists as rows, and adding a list link from the phone.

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

## Later
- 3D, in this order: a 3D button in the player with subtitles for both eyes; one eye only and red-cyan; spatial video (MV-HEVC) turned side by side;
  3D Blu-ray (MVC) last, which needs a new decoder and a license check. tvOS apps can't switch a TV into 3D.
- Emby, Plex and network shares (WebDAV, SMB): left out until someone can try them.
- Trailers that play on the focused poster, and intro clips before a movie: both need video files of the viewer's own to play.

