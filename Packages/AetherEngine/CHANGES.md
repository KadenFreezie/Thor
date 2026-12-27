# AetherEngine in Thor

This is [AetherEngine](https://github.com/superuser404notfound/AetherEngine) 7.87.0 by Vincent Herbst, under the
LGPL 3 with an app store exception (see LICENSE). Changed for Thor on 2026-12-27:

- `Diagnostics/PerFrameBenchmark.swift` is left out. It measures the engine's own speed, nothing else uses it, and
  Xcode 26.5 can't build it.
- `Package.swift`: only the engine itself, without the SMB part, the command line tool, the tests and the optional parts.
  FFmpeg comes from FFmpegBuild-SPM, which holds the same files and is much smaller to download. Its version
  is fixed, so that the source published with Thor is the source of what is used.

Once a release builds with the Xcode on GitHub's `macos-26`, `project.yml` can point at the original again.
