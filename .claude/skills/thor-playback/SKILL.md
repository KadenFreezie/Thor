---
name: thor-playback
description: "Thor's player and what feeds it: AetherEngine, VLC, pause and rewind, recordings, catch-up, several channels at once. Use before changing playback."
---

# Player
- Player: up/down never changes channel. First Back hides the controls,
  second leaves, to the guide unless Settings says otherwise. Click pauses, a swipe rewinds. No buttons for either.
  Back asks before it closes a movie or an episode (askExit), and pauses it meanwhile, which saves the place.
  In movies and episodes a swipe only aims (PlayerModel.glide): a click goes there, Back or 6 seconds lets go.

# Where
- Engine/ and Packages/AetherEngine: the engine, compiled apart from the app. App/EngineMemory.swift: channels and titles only VLC can play.
  PlayerModel has a tick of its own for films with it, tick(film:). App/CaptionView.swift draws the subtitles it reads. Next steps: docs/AETHER_PLAN.md.
- Upscale: for live channels alone (Playable.takesUpscale). Levels and words in Core/Upscale.swift, the work in Packages/AetherEngine,
  Video/PictureEnhancement.swift and Video/Metal/PictureEnhancer.swift, before the engine's own scaler (FrameUpscaler).
  PlayerModel.followUpscale watches it. AetherEngine only: VLC draws by itself and hands over no frames.
- Core/LiveRecorder, LiveBuffer, LocalStream, LivePlace: pause and rewind.
  One download goes to disk, and both players read it from a local address.
- App/Carried.swift: hands a running channel from the guide to the player and back.
  Many plans allow one stream: ask makeRoom and hasRoom before opening a second.
- App/MultiScreen.swift: two to four channels at once
- App/Recordings.swift and Core/Recording.swift: recordings. They only run while Thor is on screen: tvOS stops everything else.
- Core/CatchUp.swift: shows from the provider's archive
- Core/BigPlays.swift: scores as marks on the timeline, hidden until watched
- Core/EpisodeMarks.swift: skipping intros and the next episode, from chapters or TheIntroDB. PlayerModel.lookAhead decides, OfferCard shows it.
- App/Trail.swift: what Thor was doing when it crashed, and what to switch off. New playback features that could crash are marked with Trail.risk.
