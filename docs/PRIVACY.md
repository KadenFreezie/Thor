# Thor Privacy Policy

Last updated December 29, 2026

Thor is a TV player for Apple TV, made by Kaden Ward. It needs no account, and has no ads, no analytics and no tracking. Kaden Ward can't see your login, your playlists or what you watch, also not when you use sync.

## What stays on your Apple TV

Your TV provider's address and your login are stored in the Apple TV's keychain. In a version you installed yourself, where the keychain may not be available, they are stored in the app instead.

If you connect Trakt or Simkl, the keys to that account are stored in the same way. They are not part of a backup.

Profiles, photos, favorites, watch history, teams, reminders and settings are stored in the app.

Channel lists, the TV guide and pictures are kept so that Thor loads faster. You can delete them under Settings, Playlists, Storage. What pause and rewind records is deleted when you change the channel. Shows you record are files on the Apple TV. They stay until you delete them, until the number of days you set has passed, or until the Apple TV needs the space. They are not part of a backup and don't leave the Apple TV.

Thor keeps a log of what it did, for finding problems. Links, addresses and logins are taken out before it is written. It leaves the Apple TV only when you open it on your phone.

## What Thor connects to

Like any connection to the internet, each of these can see your IP address.

Your TV provider. Thor sends your login to the server you entered, to load your channels and play them. Many providers use connections without encryption. What your provider does with your data is up to its own privacy policy.

Addresses in your playlist, such as those of the TV guide and channel logos.

Scores. Thor asks its scores server for games, teams and tables. The request doesn't say who you are or what you watch, and the server keeps no record of it. The connection goes through Cloudflare, which handles it under its own privacy policy.

Trakt and Simkl, only if you connect your account there under Settings, Movies and TV. While you play a movie or an episode, Thor then sends its title, year, season and episode number, how far you are, and when you start, pause and stop. The service adds it to your profile and handles it under its own privacy policy. Live TV is never sent. It goes from your Apple TV straight to the service, and Kaden Ward doesn't receive it. Disconnect in the same place to stop it. What is already in your profile can be deleted there.

TheIntroDB, while you play an episode, to find out when its intro and credits are. Thor sends the show's number at The Movie Database, the season, the episode and its length, and nothing about you. To stop it, switch off both Play the next episode and Skip intros and recaps under Settings, Movies and TV.

The Movie Database (TMDB), only in versions of Thor that show its information. When you open the page of a movie or show, Thor asks for it by its number, or by its name and year, and loads pictures from there. Nothing about you is sent.

GitHub, to show what is new in your version. If you type "demo" as the server, the demo playlist comes from there too, and its films from the sites that host them.

## Sync, only if you switch it on

Sync keeps several devices the same. It is off until you start it under Settings, Profiles and Help, Sync across devices. It asks for no name, email or password. Thor makes a random code instead, and every device with that code shares the same data.

Synced are your profiles with their names and pictures, colors and other styles, favorites, recent channels, the order of channels, hidden groups, teams, reminders and where you left off. Your TV login is included only if you switch that on. The PIN, recordings, and the keys to Trakt and Simkl are never synced.

Thor encrypts all of it on your Apple TV before it is sent, with a key made from your code. The code and the key never leave your devices on their own, so neither Kaden Ward nor anyone else who runs the server can read what is stored. The server keeps the encrypted data, the day it was last used, and a number that stands for it. It runs at Cloudflare, which handles the connection under its own privacy policy.

You can delete it at any time with Delete my synced data, in the same place. It is gone from the server at once, and your devices stop syncing. Data that no device has used for 400 days is deleted by itself.

## Setup from your phone

When you scan the code on the TV, your phone talks to the Apple TV directly over your home network. Nothing goes through the internet. The connection isn't encrypted and works only while the code is on screen, so use your own Wi-Fi.

## Sharing

Thor's maker doesn't collect, sell or share personal data. If you report a problem on GitHub, what you write there is public.

If you test Thor through TestFlight, Apple passes crash reports, how often you opened it and any feedback you send on to Thor's maker. If you were invited by email, your name and address too. Apple's own privacy policy covers how that works.

## Deleting your data

Remove your playlists under Settings, Playlist, disconnect Trakt and Simkl if you use them, and then delete the app. Do it in that order, because an Apple TV can keep logins in its keychain after an app is deleted.

## Children

Thor doesn't knowingly collect data from anyone, including children. A kids profile is a setting on your Apple TV and is sent nowhere.

## Changes and contact

If this policy changes, the new version appears here and in the app, with a new date. Questions: github.com/KadenFreezie/Thor/issues
