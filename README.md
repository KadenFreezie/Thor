# CouchTV

An Xtream player for Apple TV (tvOS 26 or later), written in SwiftUI with VLC's engine for playback.

## Build it (no Mac needed)

1. Unzip the project, open the folder in VS Code and run this in the terminal. It needs the [GitHub CLI](https://cli.github.com), signed in.

   ```
   git init -b main
   git add .
   git commit -m "CouchTV"
   gh repo create CouchTV --public --source . --push
   ```

2. Open the repository's **Actions** tab and wait for **Build** to finish.
3. Download `CouchTV.ipa` from **Releases**. The **screenshots** artifact on the build's page shows every screen with made-up channels.

Public repositories get free Mac build time. The project never contains your TV login: you type that in on the Apple TV, and it is stored in the keychain there.

## Put it on the Apple TV

Use [atvloadly](https://github.com/bitxeno/atvloadly), which runs on Windows or in Docker on Linux.

1. On the Apple TV, open **Settings > Remotes and Devices > Remote App and Devices**.
2. Pair it in atvloadly, then install `CouchTV.ipa` with your Apple ID.

With a free Apple ID the app expires after 7 days, so leave atvloadly running to renew it. It can also follow this repository's releases and install new versions.

## Remote

| | Live TV | Movies and episodes |
|---|---|---|
| Up / down | Previous / next channel | Up: audio, subtitles, favourites |
| Left | Channel list | Back 10 seconds |
| Right | Audio, subtitles, favourites | Forward 30 seconds |
| Click | Show or hide the info bar | Pause |

Hold the click on a channel or card for its menu.

## Code

- `Core/`: Xtream API, data models, favourites and resume points. Test with `swift test`.
- `App/`: the interface and the player. Colours and glass styles are in `Theme.swift`.
- `App/Demo.swift`: made-up content for the automatic screenshots.
- `project.yml`: becomes the Xcode project through XcodeGen.

Playback uses [VLCKit](https://code.videolan.org/videolan/VLCKit) (LGPL 2.1).
