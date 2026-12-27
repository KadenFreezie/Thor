# Thor

Live TV and sports for Apple TV.

Thor plays your own Xtream or M3U subscription in a native tvOS app, and matches live games to the channels that carry them. It is written in SwiftUI for tvOS 26, with VLC and AetherEngine for playback.

[Download the latest version](https://github.com/KadenFreezie/Thor/releases/latest) | [Install](#install) | [User guide](docs/GUIDE.md)

![Home, with a live game on top and favorite channels below](docs/tv/home.jpg)

The pictures show the app itself, running with made-up channels and teams. Thor comes with no channels or playlists.

## Guide

![The TV guide, with a preview and a timeline](docs/tv/guide.jpg)

A timeline of every channel, with a preview of the one that is highlighted. Copies of a channel are folded into one entry that plays the sharpest version and moves to the next if it stops working. Groups and channels can be hidden, reordered or saved as favorites, and search covers both channel names and what is on.

## Sports

![My Sports, with live games, upcoming games and results](docs/tv/sports.jpg)

Scores, schedules and tables for 110 leagues. Choose a game and Thor opens the best channel showing it, judging by your guide, your channel names and the listed networks. Follow teams, set reminders, or hide scores until you have watched.

| Two columns | Sport tiles |
|---|---|
| ![Leagues in two columns](docs/tv/leagues-columns.jpg) | ![Leagues as sport tiles](docs/tv/leagues-tiles.jpg) |

Turn off the leagues you don't care about. There are two layouts to pick from.

## Profiles

![Who's watching, with three profiles](docs/tv/profiles.jpg)

Everyone gets their own favorites, order and teams. A kids profile shows only what you allow, and a PIN keeps it that way.

## Also included

- Pause and rewind for live TV, and multiview with up to four channels
- Sign-in, profile photos and backups from your phone
- Several playlists used as one
- HDR10, HLG and Dolby Vision for live channels, and frame rate matching (both optional)
- 28 accent colors
- Movies and series, hidden until you switch them on

## Install

You need an Apple TV on tvOS 26 and a way to sideload. These steps use [atvloadly](https://github.com/bitxeno/atvloadly), which runs on Windows, macOS or Docker.

1. Download `Thor.ipa` from the [latest release](https://github.com/KadenFreezie/Thor/releases/latest).
2. On the Apple TV, open **Settings > Remotes and Devices > Remote App and Devices**.
3. Pair the Apple TV in atvloadly.
4. Install `Thor.ipa` with your Apple ID, or with your own tvOS certificate under **Accounts > Signing identities**.

With a free Apple ID the app expires after 7 days, so leave atvloadly running to renew it. It can also follow this repository and install new versions.

If the install fails, switch on **Remove extensions (Plug-ins)** in atvloadly. You lose only the home screen row.

## Build

Every push to `main` is built by GitHub Actions and published as a release, so no Mac is needed. To build your own, fork the repository and run **Build** from the Actions tab.

On a Mac with Xcode 26, XcodeGen and CocoaPods:

```
tools/engine.sh
xcodegen generate
pod install
open Thor.xcworkspace
```

`swift test` runs the tests for `Core/`, on Linux too.

| Folder | Contents |
|---|---|
| `App/` | Interface and player |
| `Core/` | Playlists, guide, sports data and models, with tests in `Tests/` |
| `HomeRow/`, `Shared/` | The Apple TV home screen row |
| `Engine/`, `Packages/` | AetherEngine, and what connects it to Thor |
| `Resources/` | Artwork, sound and the phone setup page |

## Privacy

Your login is stored on the Apple TV and is never part of this project. Phone setup runs on the Apple TV itself, over your home network, only while its code is on screen. It isn't encrypted, so use your own Wi-Fi.

## Credits

Built by Kaden Ward. Playback uses [VLCKit](https://code.videolan.org/videolan/VLCKit) (LGPL 2.1) and [AetherEngine](https://github.com/superuser404notfound/AetherEngine) by Vincent Herbst (LGPL 3, changed as described in [CHANGES.md](Packages/AetherEngine/CHANGES.md)). AetherEngine brings [FFmpeg](https://github.com/superuser404notfound/FFmpegBuild) (LGPL 2.1), dav1d, zimg, libzvbi, libdovi by quietvoid and Anime4K by bloc97. Their licenses are in [Licenses](Licenses). Scores come from public ESPN and theScore feeds, which are not official services. Team names and logos belong to their owners.

Thor is a personal project and is not connected to Odin, AIOStreams or any TV provider.
