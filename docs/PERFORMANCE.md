# Speed: what was done, and what is left

## Pass of 2026-12-29

Times are from a release build of `Core/` on a 4-core Linux server with made-up data. An Apple TV is slower, so read
them as before against after. Screen and player changes can't be timed here: try them on a TV.

### Measured

| What | Before | After |
| --- | --- | --- |
| Reading a 139 MB TV guide (216,000 programmes kept), done at every start | 6.0 s | 1.05 s |
| Sorting 60,000 movies and shows into what they can be filtered by | 2.6 s | 0.4 s |
| Making 60,000 names searchable | 0.46 s | 0.10 s |
| Cleaning 60,000 names to match them with Trakt and link lists | 2.2 s | 1.15 s |

Each gave exactly the same output as before.

### How

- **Guide** (`Core/Guide.swift`): the file is cut where programmes begin and the pieces are read at the same time, one to
  a core. Trimming and the `&` check look at bytes before building a string.
- **Titles** (`Core/TitleInfo.swift`, `TitleShelves.swift`, `Tracking.swift`, `App/TitleStore.swift`): plain ASCII names
  skip Foundation's folding, each category's genre is worked out once, and patterns are only searched for where the
  ending could match.
- **Lists** (`App/ListStore.swift`, `App/AppModel.swift`): no index of the whole library when there is no list to match,
  and the full movie or show list is downloaded once however many ask at the same moment. Discover's first page no longer
  works out the Years and category tiles it doesn't show.
- **Channels** (`Core/ChannelFold.swift`, `Library.swift`, `M3U.swift`): channels without copies aren't ranked, and
  relinking an M3U list indexes only what was saved.
- **HDR player** (`Core/TransportStream.swift`): the frame being gathered was copied for every 188-byte packet. It is now
  only added to. It also starts as soon as enough has arrived.
- **Players** (`App/PlayerModel.swift`, `PlayerScreen.swift`): the player looks for the first picture every 100 ms
  instead of every 500 ms, and a movie's controls are no longer redrawn every second by the "Stop watching?" question.
- **Screens**: pictures already in memory show in the first frame (`Components.swift`); the guide fetches a channel's
  colour only once the highlight rests, and only the lit cell casts a shadow (`GuideView.swift`); Home folds its
  favorites once per redraw (`HomeView.swift`).

### Try on a TV

- Start Thor and open the guide: it should be there sooner and hold the same programmes.
- Scroll Home and Movies and TV away and back: logos and posters shouldn't blink.
- Change channels: the loading shield should leave a little sooner.
- An HDR channel: it should start and play as before.
- Movies and TV: search, genres and the Trakt rows should show the same as before.

### Later the same day, on the TV

- The guide's list of sections stood still for up to 4 s at a step through 932 groups. Not the preview, not rows being built
  and not the guide redrawing (all logged). `List` in place of `LazyVStack` fixed it: 0 stalls in Kaden's log.

## Left alone, for another time

In the order of what they might gain.

1. **The guide redraws every row on screen at each move** (`GuideView.row`). Making a row its own `Equatable` view would
   fix it, but it can upset the highlight and leave menus or badges stale, so it needs a TV at hand.
2. **Guide cells that are on air each have their own glass** (`CellStyle`). Dropping it would scroll more lightly, but
   changes the look.
3. **Movies and TV's backdrop is blurred live** where a title has no wide picture, and its rows are drawn through a mask.
4. **Requests that wait for each other**: My Sports fetches its days one by one, Home its category rows, and the Trakt
   lists follow each other. Running a few together would help, but providers limit connections.
5. **M3U lists are read again at every start** (4.8 s for 150,000 entries on the server).
6. **Movie and show lists aren't kept on disk**, so they are downloaded at every start. Keeping them changes how fresh
   they are.

## Measuring again

In a cloud session, where Swift isn't installed:

```
docker run --rm -v "$PWD":/src:ro -v /tmp/build:/build -w /src swift:6.1-noble swift test --scratch-path /build
```

For timings, copy `Core/*.swift` into a throwaway package with a `main.swift` of its own and build it with `-c release`.
