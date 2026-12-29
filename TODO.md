# To do

## In progress: Trakt and Simkl lists, anime rows (started 2026-12-29)

Done, not yet built or tried on a TV:
- Movies and TV has no All / Movies / TV shows / Genres / Browse all on top any more. The search field shows only when the highlight goes up to it
  from the first row. Movies or TV shows alone is now "Show" among the filters.
- Settings > Appearance > Search: what is searched, and the order of the results.
- Discover in the menu (`TitlesView(discover: true)`): only movies and TV shows, with a big picture that goes on by itself every 9 seconds, genres and
  rows. Home has the same picture (`App/Spotlight.swift`) with live games first, then titles. Kaden picked layout A for this.

Look at first on a TV: that Home and Discover start on the picture's first button, that up from it shows the search, and that the highlight stays put
when the picture changes.

Next, in this order:
1. Lists from Trakt and Simkl as rows: the watchlist and own lists, read with the keys `App/Tracker.swift` already holds. Show only titles that can be
   played, matched by TMDB or IMDb number, then by name and year. Check the services' terms first, and change docs/PRIVACY.md: today it says Thor only sends.
2. Anime rows. Thor has no MyAnimeList code: those rows are lists of the viewer's own Jellyfin server, so they are changed there or hidden in
   Settings > Movies and TV. AniList is free for apps that earn under $150 a month, but not for competing anime list or tracker services. Kitsu's terms
   weren't found.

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
