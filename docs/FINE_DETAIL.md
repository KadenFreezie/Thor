# Real 4K and 1080p, or stretched

How Thor tells them apart, for whoever works on it next. What viewers read is in docs/GUIDE.md.

## The idea
Stretching adds size, never detail. Thor measures how much fine detail a picture has, compared with coarser detail. It all runs on the Apple TV.

## The flow
1. `PlayerModel.tick(aether)`: a live channel of 1000 lines or more, playing for 6 s on AetherEngine, calls `DetailWatch.tick`.
   Looks come every 15 s (first 8), 30 s (to 20), then 60 s, 40 at most. `Preferences.checks4K` switches it off.
2. `EnginePlayer.glance()` takes the frame on screen (the engine's `captureDisplayedFrame`, no second connection) and returns the brightness of
   the middle 70 x 58 percent: logos, scores and tickers are sharp on any picture. Nil for Dolby Vision. VLC has no such look.
3. `FineDetail.isNew` passes over a scene that was looked at already. `FineDetail.look` judges the rest, by the width of the piece:
   - 4K (2400 and up): `.fine`, `.coarse(low:)` or nil. Patches of 128 x 128; the level at steps 20-28 against 35-43 of 64 (1080p ends at 32).
     A quarter of the patches with a drop under 0.85 is fine; nine in ten over 0.95 is coarse. `low` above zero leans to 720p or less.
     Too few patches with texture: coarse only if `low` is over 1.
   - 1080p (1250 to 1400): `.scored(hd:sd:)`, from learned weights over 14 steps along rows and along columns. Single frames are weak (about 74%).
4. `FineDetail.Evidence` adds the looks up, per channel. `lines` is the verdict, nil while unsure:
   - 2160: 3 fine, and fine x 2 >= coarse.
   - 1080 or 720 for a 4K channel: 6 coarse, fine x 8 <= coarse, 4 minutes from first to last (longer than an ad break). Mean `low` over 0.5 is 720.
   - 1080p channel: 12 scored scenes. Mean `hd` over 0.3, and 4 minutes: 720, or 480 if mean `sd` is over 0.3. Under -0.3: really 1080.
   It is kept for 30 days, then looked at anew, and the old verdict stands until then. The viewer's own mark (`byHand`) always wins.
5. `Measured` (Core/ChannelFold.swift) turns that into the label (True 4K, Upscaled, 4K, 1080p) and the rank among copies.
   `App/Sharpness.swift` stores it (UserDefaults, `sharpness.detail`, 600 channels at most).
6. A new verdict goes through `DetailWatch.decided` to `PlayerModel.verdict`, and `VerdictCard` in PlayerScreen shows it top right for 7 s.

Games (`GameFinder.channels`): among channels equally sure to show the game, those checked and known to hold 1080p or more come first.
A stretched one counts as what it was made from, so under 1080p it gets no head start.

`App/Check4K.swift` (Settings > Picture and Sound > Picture > Check 4K channels, or Check all channels) gives each playlist only the streams its plan allows (three at once at most),
4K ones for up to 13 s, and those that seem stretched a second time after 4 minutes. Of others only the size is noted: 1080p needs minutes per channel.
Check resolution (player, Info) looks anew at the channel that is on and doesn't wait the 4 minutes (`Evidence.lines(asked:)`), `DetailWatch.ask`.
Verdicts are kept packed (`Packed`, Core/ChannelFold.swift, 24,000 channels) in `sharpness.all`, apart from the looks.
A crash during a look switches `checks4K` off at the next start (`Trail.Risk.detail`).

## How well it did
Simulated channels, made from photos that were shrunk, stretched and compressed. Not real TV: expect less there.
| Sent as, really | Right |
|---|---|
| 4K, real | 99.9% |
| 4K, from 1080p | 99%, hardest case 95% |
| 4K, from 720p or SD | 99.9% (the rule for blurry pictures was added after seeing these photos) |
| 4K, from 1440p | about 2 in 3, the rest undecided |
| 1080p, real | 99%; soft and heavily compressed 91%, 5% wrongly Upscaled |
| 1080p, from 720p | 98%, hardest case 86% |
| 1080p, from SD | 100% |

It misses 4K from 1800p and 1080p from 900p.

## Changing it
The weights in Core/FineDetail.swift belong to these patches, steps and limits: change one and they have to be learned again.
The scripts are in tools/finedetail, as they were used: they expect /tmp/finedetail with `clips/`, photos listed with NUL between them, ffmpeg and numpy.
`make.sh`, `hd.sh` and `low.sh` make the frames; `hdfeat.py` and `final.py` the 1080p weights; `lowfeat.py`, `held.py` and `gap.py` the 720p ones;
`whole-rule.swift.txt` runs the real Swift rule over frames. The photos came from Ubuntu's wallpaper packages.
Tests: testRealAndStretched4K, testStretchedHD, testDetailInAPicture.

## Where it stands, 1 January 2027
- Pushed to dev in three commits (4051616, f8deb6e, 289135f). Core tests pass. Build 280 failed on a missing `import ThorEngine`, fixed in 289135f.
- Build 281: the Intel Mac failed at "Generate the Xcode project", before any code was compiled; the Apple silicon Mac was still going.
  Look at its result first. Until a build passes, the app's side of this is not known to compile.
- Nothing was tried on a real Apple TV yet. To try: a hitch at each look, the pop-up with and without a score, HDR colors, Check 4K channels with Back.
