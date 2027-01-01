# AetherEngine in Thor

This is [AetherEngine](https://github.com/superuser404notfound/AetherEngine) 7.87.0 by Vincent Herbst, under the
LGPL 3 with an app store exception (see LICENSE). Changed for Thor since 2026-12-27:

- `Diagnostics/PerFrameBenchmark.swift` is left out. It measures the engine's own speed, nothing else uses it, and
  Xcode 26.5 can't build it.
- `Package.swift`: only the engine itself, without the SMB part, the command line tool, the tests and the optional parts.
  FFmpeg comes from FFmpegBuild-SPM, which holds the same files and is much smaller to download. Its version
  is fixed, so that the source published with Thor is the source of what is used. iOS is named beside tvOS, for Thor on
  iPhone and iPad.
- Three optional parts are back and on: `DualLayerDolbyVision`, for Profile 7 FEL movies, and `TrueHDObjectAudio`
  (with LibTrueHD) and `DTSXObjectAudio`. `BitstreamMediaClock` stays off: it uses a part of tvOS that apps may not use.
- `AudioShaping.gainDB` and `bandsDB`, with `Audio/Shaping/ToneShaper.swift`: volume boost and tone, as Thor has
  them with VLC.
- `setPictureEnhancement(_:bypassed:again:)` and `runningPictureEnhancement`, in `Video/PictureEnhancement.swift` with the
  shaders in `Video/Metal/PictureEnhancer.swift` (2027-01-01): the upscale stage can measure the grain, clean and sharpen the picture before its
  Lanczos pass, step that down when the GPU can't keep up, and be passed by without a reload. It goes through
  `FrameUpscaler.swift`, `LanczosPlaneScaler.encode(enhancer:)`, `SoftwarePlaybackHost.swift`, `AetherEngine.swift`,
  `AetherEngine+Loading.swift`, `AetherEngine+Upscale.swift` and `UpscaleCostMemories`. Off unless asked for. Each place says
  "Added for Thor".
- `renewSilentLiveSource(after:)` in `AetherEngine+Live.swift`, down to `endSilentLiveConnection(after:)` in
  `AVIOReader.swift`. The engine waits 20 seconds before it replaces a connection that has gone silent. With this Thor
  can have it done as soon as the picture stands still. Each place says "Added for Thor".

Once a release builds with the Xcode on GitHub's `macos-26`, `project.yml` can point at the original again.
