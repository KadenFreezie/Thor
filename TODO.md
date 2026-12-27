# To do

- Once the scores server runs with a paid key and `SCORES_URL` is set (see `server/README.md`): check it on the TV for a few days,
  then take ESPN and theScore out for good. That is `Core/BackupScores.swift`, the ESPN parsers in `Core/Sports.swift`
  (`Scoreboard`, `Standings.parse`, `TeamList`), what uses them in `App/SportsModel.swift`, their tests, and the leagues in
  `ScoresFeed.missing`. The App Store version can't have them.
- App Store: `store/APP_STORE.md` has the listing, the notes for the reviewer and what must be true first.
- A league added to `Core/Sports.swift` also goes in the list in `server/thor_scores.py`, or in `ScoresFeed.missing`.

- Tables in Sports: a redesign, with everything on one screen and new league buttons at the top. Mockups first: Kaden picks.
- Records and tables for the American leagues from our own server. TheSportsDB has neither: tables only for the big soccer
  leagues, no 11-3 behind a name, no rankings. The first two can be worked out from a season's results. Until then
  switching to the server loses them.

## On hold

- Close-game alerts
- Picture in picture
- A PIN for single channels and groups
- Sync between Apple TVs
