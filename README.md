# OdinTV

An Xtream player for Apple TV (tvOS 26 or later), written in SwiftUI with VLC's engine for playback.

## Build it (no Mac needed)

1. Install the [GitHub CLI](https://cli.github.com) and sign in with `gh auth login -h github.com -p https -w -s workflow`. Then open this folder (the one with `project.yml` in it) in VS Code and run:

   ```
   git init -b main
   git add .
   git commit -m "OdinTV"
   gh repo create OdinTV --public --source . --push
   ```

2. Open the repository's **Actions** tab and wait for **Build** to finish.
3. Download `OdinTV.ipa` from **Releases**. The screenshots next to it show every screen with made-up channels.

Public repositories get free Mac build time. The project never contains your TV login: you type that in on the Apple TV, and it is stored in the keychain there.

## Put it on the Apple TV

Use [atvloadly](https://github.com/bitxeno/atvloadly), which runs on Windows or in Docker on Linux.

1. On the Apple TV, open **Settings > Remotes and Devices > Remote App and Devices**.
2. Pair it in atvloadly, then install `OdinTV.ipa` with your Apple ID.

With a free Apple ID the app expires after 7 days, so leave atvloadly running to renew it. It can also follow this repository's releases and install new versions.

## Guide

**Live TV** is a timeline guide with a silent preview of the highlighted channel. Programme data comes from three places, in this order:

1. your provider's guide file, downloaded in the background and refreshed every eight hours
2. the provider's listing for that one channel, when the file doesn't cover it
3. an extra XMLTV link of your own (`.xml` or `.xml.gz`), set in **Settings**

If times are off by whole hours, correct them in **Settings** with **Earlier** and **Later**. If your plan allows one stream and you watch on another device too, turn off **Preview channels in the guide**.

## Sports

**Sports** shows live scores, schedules and tables for 20 leagues, and finds the channels in your playlist that carry each game. It looks for both teams in your guide and in channel names ("Showing it"), then for the networks listed for the game ("Maybe"). If a channel dies during a game, the next one takes over. The eye button hides scores.

Scores come from ESPN's free public feed, which isn't an official service and could change. Team names and logos belong to their owners.

## Hiding what you don't use

Open the group list in the guide and hold the click on a group to hide it, or hold the click on a channel in the guide. **Settings** has switches for every group and brings hidden channels back. Hidden groups and channels also stay out of search, Home and Sports.

## Remote

| | Watching live TV | Watching a movie or episode |
|---|---|---|
| Click | Show the controls, then pause | Pause |
| Up / down | Previous / next channel | Go to the round buttons |
| Left | Channel list | Back 10 seconds |
| Right | Go to the round buttons | Forward 30 seconds |
| Back | Close the menu, then the player | Close the menu, then the player |

Hold the click on any channel, movie or series to add it to **Favorites**. Back opens the sidebar.

## Code

- `Core/`: Xtream API, guide files, data models, favorites and resume points. Test with `swift test`.
- `App/`: the interface and the player. Colours and glass styles are in `Theme.swift`.
- `App/Demo.swift`: made-up content for the automatic screenshots.
- `project.yml`: becomes the Xcode project through XcodeGen.

Playback uses [VLCKit](https://code.videolan.org/videolan/VLCKit) (LGPL 2.1).

OdinTV is a personal project. It is not made by, or connected to, the developers of the Odin video player or AIOStreams.
