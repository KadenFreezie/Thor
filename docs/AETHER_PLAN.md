# Plan: movies and episodes with AetherEngine

Written 2026-12-29 for whoever works on this next, also from another account. Read `CLAUDE.md` first: it has how to build, commit and
name things. Tick off steps here as they are done, in the same commit. Nothing below is started unless it is ticked.

**Steps 1 to 4 are done (2026-12-29).** Kaden says that movies play well with 4.0.144. He didn't go through the list at the bottom point by point.
Next is step 5.

What was checked by reading the code says so with a file name. What only a TV can tell is under "Not known yet". Nobody has played a film with
AetherEngine in Thor so far.

## What Kaden decided

- AetherEngine becomes the player for everything, movies included. He has asked for it twice (2026-12-29).
- Everything plays inside Thor, never in another app.
- First as a choice in Settings, as the default in the release after. That is how it went for live channels.
- VLC steps in where AetherEngine fails, and goes only once nothing needs it.
- Guess what he left open and say so in a line. No mockups for this: the player keeps its looks.

## Why

VLC shows the picture of a film with TrueHD sound and plays nothing. His log from 4.0.142, "Trolls Band Together":

| Sound | Result with VLC |
|---|---|
| Dolby TrueHD, 8 channels | Silent, also after starting it again twice |
| Dolby Digital, 6 channels, the same file | Heard right after he picked it |
| DTS, 2 channels, another film | Heard at once |

Telling VLC that the TV has two channels (`App/StereoSound.swift`, 4.0.138) helped the others and not TrueHD.

**The stopgap**, in the build after 4.0.142: with VLC, Thor leaves a TrueHD sound by itself for another one in the same language
(`TrackChoice.audible`, `PlayerModel.leaveSound`). A source with nothing but TrueHD is still silent, and all films are in stereo. Only this plan
mends that: AetherEngine decodes TrueHD and DTS-HD and passes them on as Dolby Digital Plus 5.1 (`Audio/AudioBridge.swift`).

## What is there

- `Engine/EnginePlayer.swift` is the only file that knows the engine. It is compiled apart from the app, about 8 minutes more on a Mac when it changes.
  So put all changes to it into as few builds as possible: steps 1 and 3 can share one.
- `App/PlayerModel.swift` has three players: `vlc`, `aether` and `cast` (HDR broadcasts). `open` picks one for channels, `askServer` asks a Jellyfin
  server for a source and then calls `run`, which always means VLC for a film.
- It is written for live only: `Core.open` says `isLive: true`, `.ended` counts as a failure, `Status` has no length, and `PlayerModel.wantsAether`
  begins with `item.isLive`.

## Steps

Each one ends with a build that is no worse than the one before.

### [x] 1. Teach EnginePlayer about films

In `Engine/EnginePlayer.swift`:

- `Plan`: add `live` (default true), `start: Double?` and `headers: [String: String]`. Everything public needs a default, so that channels stay as they are.
- `Core.open`: for a film `isLive: false`, no `dvrWindowSeconds`, no `liveJoinProfile`, `httpHeaders` with the source's own headers over the
  User-Agent, and `engine.load(url:startPosition:options:)` with the start.
- Leave `audioBridgeMode` at `.surroundCompat`, its default: 5.1 on every soundbar. `.lossless` is 7.1, but falls to stereo on some (see the comment
  in `PlayerState.swift`). A setting for it can come later.
- `State`: add `.ended`. For a film `playbackPhase == .ended` is that, for a channel it stays a failure.
- `Status`: add `duration` (`engine.duration`), `chapters` (`engine.mediaChapters`: name and start, on the same clock as `seek`), and
  `soundWay` (`engine.activeAudioDecoder`, such as "TrueHD → FLAC bridge") for the log.
- `Sound`: add `name` and `isCommentary` from `TrackInfo`.
- `go(to:)` is `seek` already. Add `setRate`, which takes up to 2 (`maxSupportedRate`): just the most that Thor offers.
- `Notes.hide(url)` hides the parts of a channel's address. A source's address can hold keys in its query and in short parts too: hide every part of the
  path and every value of the query before anything can reach the test log.

### [x] 2. Let PlayerModel use it

- A setting `titleEngine: PlayEngine = .vlc`, "Engine for movies and episodes", beside `engine`. A setting touches five places, see `CLAUDE.md`.
- `wantsAether`: for a film go by that setting. Not for `item.isRecording`, `item.past != nil` or the demo: those stay with VLC for now.
- Open it from the same two places as VLC: in `askServer` where it calls `run(found.url, at: start)`, and in `open`. `askServer` calls `endAether()` first,
  so check that going to the next episode doesn't make the TV change its mode twice.
- `beginAether(url)` needs the start and `stream?.source.headers`. `rewind` is nil for a film. `alone` is only about providers' plans.
- A second `tick` for films, instead of more conditions in the one for channels. It has to do what the VLC part of `tick()` does, or things break
  quietly: `seconds`, `duration`, `buffering`, `steadySince`, `pictured()`, `tell(.playing)` for Trakt, Simkl and the server, `save()` as often as
  there, `app.jelly.prepare(next)` in the last 150 seconds, `lookAhead()`, and `advance()` at `.ended` near the end.
- Chapters: fill `chapters` and `fileMarks = EpisodeMarks.chapters(...)`, as `readChapters` does, for skipping intros.
- `follow(aether)` sets `rewindable` and `position` for live channels. Not for films: `togglePause`, `glide` and `scrub` go by `rewindable`.
- These call `vlc` directly and need the other player too: `togglePause`, `seek`, `choose(audio:)` (has it), `choose(subtitle:)`, `choose(speed:)`,
  `shiftText`, `tick()` where it pauses again. Find the rest with `grep -n "vlc\." App/PlayerModel.swift`.
- In the live `tick`, `.paused` means "not by the viewer" and plays on. A film that the viewer paused must stay paused.
- Another sound rebuilds the stream at the same place (`selectAudioTrack`), so expect a moment without picture. Pick the language with
  `preferredAudioLanguages` at the start instead.
- When it fails: note where it was, then `skipsAether = true` and `run` the same source with VLC from there. Only if VLC fails too, go on to the next
  source. `EngineMemory` counts by title. For films count by title and source, because another source can be another kind of file.
- `StereoSound.use(true)` must stay off while AetherEngine plays, or it is told that the TV has two channels.
- `beginAether` calls `Trail.hold(.aether)`, and after a crash `AppModel` then sets `engine = .vlc`, which is the one for channels. Films need a
  risk of their own in `App/Trail.swift`, such as `aetherTitles`, that sets `titleEngine = .vlc`.

Try after this step: TrueHD is heard, resume, seek, pause, the next episode. Subtitles are missing, and the setting should say so.

### [x] 3. Subtitles

The engine reads them but doesn't draw them: `AetherPlayerView` only shows the picture.

- `EnginePlayer`: `texts` (`engine.subtitleTracks`), `choose(text:)` (`selectSubtitleTrack` / `clearSubtitle`), and the cues for this moment.
  `engine.subtitleCues` is timed on `engine.clock.sourceTime`, not on `currentTime`.
- Files beside the film go into `LoadOptions.externalSubtitles` with name and language. They then have names of their own, so VLC's trick with
  `loadTexts` isn't needed.
- Cues are text, text with styles, or pictures (Blu-ray). Pictures are placed by `SubtitleImage.position` on `canvasSize`: read the comment there.
- Draw them in a layer over the picture, under the controls, with Thor's settings for size, style, position and color (`Core/PlayerSettings.swift`).
  The delay is Thor's own then: add it to the time.
- The language from Settings, forced subtitles and the choice of the viewer: `speak()` has the rules, and they should stay in one place.
- Then take out the lines that say AetherEngine has none: `PlayerScreen.swift`, two places in `PlayerPanel.swift`, `PlayEngine.note`, `docs/GUIDE.md`.
  Channels get subtitles with it too.

Decided along the way:

- A source that can only be read from its beginning goes to VLC at once, and so does one that the server converts.
- With subtitles off, AetherEngine shows forced ones in the language of the sound.
- Words are drawn by `App/CaptionView.swift`. What styles a file asks for beyond color, bold, italics, underline and place is left out.
- To the next episode the engine rests (`EnginePlayer.rest`) instead of stopping, so that the TV stays in its mode.

### [x] 4. Make it the default

Only after Kaden says that a release with steps 1 to 3 works. `titleEngine` starts with `.aether`. Whoever picked VLC by hand keeps it: their choice is
saved, but so is the old default, so save a new key or a version number to tell the two apart.
Done with a new key, `filmEngine`. A VLC picked by hand in 4.0.144 looks the same as the old default, so it starts over once too.

### [ ] 5. The rest, then VLC can go

Done first (2026-12-30): a switch between the two in the player (`PlayerModel.switchEngine`), then recordings and past shows (not yet tried on a TV). Kaden said to go ahead with the rest after it: recordings and
past shows, then the preview, then multiview. VLC stays.

The guide's preview (`GuidePreview.swift`, `Carried.swift`) and multiview (`MultiTile.swift`) are done since 2026-12-31, not yet tried on a TV.
Both load as `.secondary`, which leaves the TV's mode alone: `matching: false` alone doesn't. Left: recordings and past shows on a TV,
and channels in `EngineMemory` from the preview and multiview.
Multiview needs several engines at once: whether that works isn't known. What VLC does and AetherEngine doesn't: picture looks (volume boost and tone are in since 2026-12-31).
`App/StereoSound.swift` and `TrackChoice.audible` go when no film plays with VLC any more.

## Not known yet

- Whether TrueHD 7.1 is heard as 5.1 on his soundbar. The first thing to try, before writing step 3.
- Whether the servers he uses let a player jump to any place in a file. The engine can't seek without that (`isSourceSeekable`), and VLC then stays
  the better one for that source.
- Atmos: inside Dolby Digital Plus it is passed on as it is. Inside TrueHD it is lost, and 5.1 remains. The engine has a part for that
  (`TrueHDObjectAudio`), which is left out of Thor's copy. Look at its license before adding it.
- Memory with 4K films. VLC leaves about 1.6 GB.
- 4K Dolby Vision, and whether the TV changes its mode once and not twice.

## What to try on the TV

1. "Trolls Band Together" and "Spider-Man: Across the Spider-Verse", first source, TrueHD 7.1: sound from all sides, without touching anything.
2. "Monster High: Boo York, Boo York", DTS in stereo: worked with VLC and has to go on working.
3. Leave at ten minutes, come back from Continue watching: the same place. Also on the server.
4. Swipe far ahead and click, three times in a row. Pause for five minutes and play on.
5. An episode to its end: intro skipped, the next one starts, Trakt or Simkl shows it as watched.
6. Another sound, subtitles from the file and from beside it, each with a delay.
7. A film the engine can't play: VLC takes over at the same place, without a message.
8. Then a live channel, the guide's preview, and a film again.

The log (Settings > Profiles and Help > Report a problem) should say for each film: engine, picture, sound codec and channels, `soundWay`, and how
many channels go to the TV. Without that nobody can tell from afar why something is silent.
