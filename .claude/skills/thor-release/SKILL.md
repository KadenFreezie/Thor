---
name: thor-release
description: "Releasing Thor to everyone, a failed build, a new or updated library, sync/ going online, and what is confirmed on a real Apple TV."
---

# Building and releasing
- To release: merge the version Kaden tried and approved, by its tag and never as dev:
  `git merge --no-ff v4.0.83 -m "Release"` on stable, then push. Another chat may have
  put more on dev since. That same build becomes the latest release. Never work on stable itself.
- A cloud clone only has dev: first `git fetch origin +refs/heads/stable:refs/remotes/origin/stable`, then
  `git checkout -B stable origin/stable`, merge, push, and go back to dev. After the merge `git diff <tag> HEAD` must be empty,
  or the Stable workflow finds no build for it. It takes a minute: then the tag is no longer a pre-release.
- No GPL-only libraries. A new library needs its text in Licenses/, and a
  line in Licenses/NOTICE.txt and App/LicenseRows.swift.
- VLCKit is pinned in the Podfile. Update it, or AetherEngine, in a release of its own.
  What differs from the original AetherEngine is in Packages/AetherEngine/CHANGES.md: keep it up to date.
- Commit subjects become the release notes, which Thor shows in
  Settings > Profiles and Help > What's New. Write them for the viewer. Ones that start with
  "Internal" are left out there, but stand on GitHub and in Discord under "Behind the scenes" (tools/release-notes.sh).

# On a real Apple TV (as of v3.3.42, so before much of what is there now)
Seen working: reminders, launch animation, accent colors, rainbow outline, and in 4.0.173 the guide's group list (speed and look).
Not confirmed: pause, rewind and swiping; big plays; guide preview to full screen
and back; sharpest channel for games; saved channel lists;
Storage; What's New; HDR; frame rate matching since its crash fix; iPhone photo
upload; backup and restore; Back inside Settings.
Home screen row: never showed up to v3.3.37. v3.3.39 added the extension's missing
package type. Settings > Appearance > Apple TV Home Screen says what stands in its way.
Everything new since then is unconfirmed too, until Kaden says it works.
