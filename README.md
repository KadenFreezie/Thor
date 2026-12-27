# Thor

**Built by Kaden Ward.**

Live TV and sports for Apple TV (tvOS 26 or later): an Xtream player written in SwiftUI, with VLC's engine for playback.

## Build it (no Mac needed)

1. Install the [GitHub CLI](https://cli.github.com) and sign in with `gh auth login -h github.com -p https -w -s workflow`. Then open this folder (the one with `project.yml` in it) in VS Code and run:

   ```
   git init -b main
   git add .
   git commit -m "Thor"
   gh repo create Thor --public --source . --push
   ```

2. Open the repository's **Actions** tab and wait for **Build** to finish.
3. Download `Thor.ipa` from **Releases**.

Public repositories get free Mac build time. The project never contains your TV login: you type that in on the Apple TV, and it is stored in the keychain there (or in the app's private storage, if your signing certificate gives no keychain access).

## Put it on the Apple TV

Use [atvloadly](https://github.com/bitxeno/atvloadly), which runs on Windows or in Docker on Linux.

1. On the Apple TV, open **Settings > Remotes and Devices > Remote App and Devices**.
2. Pair it in atvloadly, then install `Thor.ipa` with your Apple ID.

To use a certificate of your own instead of an Apple ID, open **Accounts > Signing identities** in atvloadly and import the `.p12` file with its `.mobileprovision`. The profile has to be for tvOS and list your Apple TV. Then pick that certificate when you install.

With a free Apple ID the app expires after 7 days, so leave atvloadly running to renew it. It can also follow this repository's releases and install new versions.

## Guide

**Live TV** is a timeline guide with a preview of the highlighted channel. Programme data comes from three places, in this order:

1. your provider's guide file, downloaded in the background and refreshed every eight hours
2. the provider's listing for that one channel, when the file doesn't cover it
3. an extra XMLTV link of your own (`.xml` or `.xml.gz`), set in **Settings**

If times are off by whole hours, correct them in **Settings** with **Earlier** and **Later**. If your plan allows one stream and you watch on another device too, turn off **Show the highlighted channel** in **Settings > TV Guide**.

Click a show that hasn't started to be reminded of it. Upcoming games have a **Remind me** button. The reminder comes up on whatever screen of Thor is open, and **Settings > Reminders** lists them all and can send a test. Apple TV doesn't let apps show reminders while they are closed.

## Playback

**Settings > Playback** can start Thor on the last channel, and can match the TV to each stream's frame rate. Both start switched off. For the second one, also turn on **Match Content > Match Frame Rate** in the Apple TV's own **Settings > Video and Audio**.

**Settings > Playback > True HDR and Dolby Vision** plays live channels that broadcast in HDR10, HLG or Dolby Vision with Apple's own decoders, so the TV gets the real thing. It starts switched off. Turn on **Match Content > Match Dynamic Range** in the Apple TV's settings too. Everything else keeps playing with VLC. Subtitles and picture looks aren't available on those channels.

## Playlists

Sign in with an Xtream login, or put a plain M3U link in the server box on its own. For an M3U list, Thor reads the groups, logos and the guide it names.

With more than one playlist, **Settings > Playlist > Use all playlists as one** gives one guide, one search and one set of favorites. It is on by default. Switched off, the menu lists the playlists and uses one at a time.

Copies of a channel, such as "ABC HD" and "ABC FHD", are listed as one. It plays the sharpest, or the version you pick: hold the click on it in the guide and choose **Versions**, or use **Options > Version** in the player. If a version stops working, Thor tries the next. Channels that only look alike, such as two cities' ABC, stay apart. **Settings > Groups and Channels** switches this off, and **Split this channel** undoes a single one.

If a channel shows no guide or the wrong one, hold the click on it in the guide and choose **Fix the guide**.

## Sports

**Sports** shows live scores, schedules and tables for 20 leagues, and finds the channels in your playlist that carry each game. It looks for both teams in your guide and in channel names ("Showing it"), then for the networks listed for the game ("Maybe"). If a channel dies during a game, the next one takes over. The eye button hides scores.

Scores come from ESPN's free public feed, which isn't an official service and could change. Team names and logos belong to their owners.

## Movies and series

Both start hidden. **Settings** has a switch for each, which adds it to the sidebar, Home, search and Favorites.

## Look, storage and updates

**Settings > Look and Start** has 28 accent colors for the highlight and the timeline, an option to outline the selection instead of filling it, and a rainbow outline.

**Update** in the menu fetches the channels and the guide again. Thor keeps both on the Apple TV, so it starts with them and refreshes behind the scenes. **Settings > Storage** shows how much that takes and deletes it.

Thor checks this repository for a newer version. A dot on **Settings** means there is one, and **What's New** says what changed.

## Hiding what you don't use

Open the group list in the guide and hold the click on a group to hide it, or hold the click on a channel in the guide. **Settings** has switches for every group and brings hidden channels back. Hidden groups and channels also stay out of search, Home and Sports.

## Profiles and your phone

**Settings > Profiles, Phone Setup and Backup** shows a code. Point a phone's camera at it, on the same Wi-Fi, to sign in, add profiles, choose photos or GIFs, pick what a kids profile may see, and set a PIN. Photos are cut square and shrunk; GIFs become a short loop. The same page saves everything to a backup file on the phone and restores it. The file never holds your TV login or PIN.

The page is served by the Apple TV itself, only while the code is on screen, and goes no further than your home network. It isn't encrypted there, so use your own Wi-Fi rather than a public one.

Each profile has its own favorites, order, hidden groups and teams. Playlists and settings are shared. tvOS may clear an app's files when space runs low: a moving photo then stands still until you send it again.

## Home screen row

With Thor in the top row of the home screen, your favorite channels and your teams' games show above the apps. Some signing certificates don't allow it, and **Settings** says so. If an install fails because of it, switch on **Remove extensions (Plug-ins)** in atvloadly: everything else works without it.

## Order

Open the category list in the guide and choose **Change the order**, or hold the click on a group for **Arrange its channels**. Click a row to pick it up, move it with up and down, and click to drop it.

## Search

**Search** finds channels by name, what's on now and what's coming up. A programme that hasn't started opens the guide at its time.

## Player

| | Live TV | Movies and episodes |
|---|---|---|
| Click | Pause | Pause |
| Swipe left / right | Rewind / forward | Back 10 / forward 30 seconds |
| Down | Buttons | Buttons |
| Up | Live scores | |
| Press left / right | Channel list / buttons | Back 10 / forward 30 seconds |
| Back | Clear the picture, then return to the guide | Clear the picture, then leave |

Live channels can be paused and rewound as far back as you have been watching, or as far as there is room for on the Apple TV. Going back to the guide keeps the recording, and changing the channel deletes it. In a game, each score gets a mark on the timeline once you have seen it, and a swipe near one goes to just before it. Both have a switch in **Settings > Playback**. Channels that come in parts (HLS) can't be paused this way.

**Options** holds the last channel, favorites, multiview, picture (shape, look, smoothing), sound (tone, volume boost, sync), subtitles (size, sync), speed, a sleep timer and stream info. Picture and sound choices are remembered.

Live scores show with the controls, always, or never: see **Settings**.

**Multiview** shows up to four channels. Click one to hear it, click it again to fill the screen, hold for more. It needs a plan that allows as many streams at once.

## In the guide

Back jumps to the top of the category. Play/Pause opens the category list from anywhere. Hold the click on a channel for favorites, multiview, arranging and hiding.

## Code

- `Core/`: Xtream API, guide files, data models, favorites and resume points. Test with `swift test`.
- `App/`: the interface and the player. Colours and glass styles are in `Theme.swift`.
- `HomeRow/`: the home screen row. `Shared/` is what it and the app both use.
- `Resources/setup.html`: the page the phone opens.
- `App/Demo.swift`: made-up content for trying the screens without a provider.
- `project.yml`: becomes the Xcode project through XcodeGen.

Playback uses [VLCKit](https://code.videolan.org/videolan/VLCKit) (LGPL 2.1).

Thor is a personal project by Kaden Ward, named after the Norse god. It is not connected to the developers of the Odin video player or AIOStreams.

The bundle identifier still carries the app's first name, OdinTV, so that updates install over it and keep your login and favorites.
