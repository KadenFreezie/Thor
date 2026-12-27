# AetherEngine in Thor

This is [AetherEngine](https://github.com/superuser404notfound/AetherEngine) 7.87.0 by Vincent Herbst, under the
LGPL 3 with an app store exception (see LICENSE). Changed for Thor on 2026-12-27:

- `Diagnostics/PerFrameBenchmark.swift`: `keyFramePacket` is written out in steps. Xcode 26.5 gave up on it.
  It does the same as before.
- `Package.swift`: only the engine itself, without the SMB part, the command line tool, the tests and the optional parts.

Once a release builds with the Xcode on GitHub's `macos-26`, `project.yml` can point at the original again.
