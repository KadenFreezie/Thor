# Thor Privacy Policy

Last updated December 29, 2026

Thor is a TV player for Apple TV, made by Kaden Ward. It needs no account to use, and has no ads, no analytics and no tracking. Kaden Ward can't see your login, your playlists or what you watch, also not when you use sync.

## What stays on your Apple TV

Your TV provider's address and your login are stored in the Apple TV's keychain. In a version you installed yourself, where the keychain may not be available, they are stored in the app instead.

If you connect Trakt or Simkl, the keys to that account are stored in the same way. They are not part of a backup.

The same goes for a Jellyfin server. The server's address and the key it gives Thor stay on this Apple TV. They are in no backup, not synced and not in the log. Your Jellyfin password is used once to sign in and isn't stored.

Profiles, photos, favorites, watch history, teams, reminders and settings are stored in the app.

Channel, movie and show lists, the TV guide and pictures are kept so that Thor loads faster. You can delete them under Settings, Playlists, Storage. What pause and rewind records is deleted when you change the channel. Shows you record are files on the Apple TV. They stay until you delete them, until the number of days you set has passed, or until the Apple TV needs the space. They are not part of a backup and don't leave the Apple TV.

Thor keeps a log of what it did, for finding problems. Links, addresses and logins are taken out before it is written. It leaves the Apple TV only when you open it on your phone.

## What Thor connects to

Like any connection to the internet, each of these can see your IP address.

Your TV provider. Thor sends your login to the server you entered, to load your channels and play them. Many providers use connections without encryption. What your provider does with your data is up to its own privacy policy.

Addresses in your playlist, such as those of the TV guide and channel logos.

Scores. Thor asks its scores server for games, teams and tables. The request doesn't say who you are or what you watch, and the server keeps no record of it. The connection goes through Cloudflare, which handles it under its own privacy policy.

An add-on, only if you add one under Settings, Connections: Thor asks its address for its page about itself, so whoever runs it sees your address and what is in the link you added. The link stays on this Apple TV, in no backup and not synced.

Your Jellyfin server, only if you sign in to one under Settings, Connections. Thor then loads your movies and shows from it and plays them. It tells the server what you play, how far you are, when you start, pause and stop, what you search for there, and what you add to your favorites. Some servers send Thor on to another address for the video itself, and that address then sees yours. What the server keeps is up to whoever runs it. Many servers at home use connections without encryption. Sign out in the same place to stop it.

Trakt and Simkl, only if you connect your account there under Settings, Movies and TV. While you play a movie or an episode, Thor then sends its title, year, season and episode number, how far you are, and when you start, pause and stop. The service adds it to your profile and handles it under its own privacy policy. Live TV is never sent. It goes from your Apple TV straight to the service, and Kaden Ward doesn't receive it. Disconnect in the same place to stop it. What is already in your profile can be deleted there.

Trakt's public lists, while movies or TV shows are switched on: Home and Discover ask Trakt for what is trending and popular, and load some of the pictures from there. Nothing about you is sent beyond what every connection shows, such as your IP address. If you connected Trakt, Thor also asks for your watchlist. Switch lists off under Settings, Movies and TV, Lists.

Links to lists, only if you add one in the same place. Thor asks that address for its lists and their titles, and loads pictures from where the lists say. The link stays in this Apple TV's keychain, and isn't part of a backup or of sync.

TheIntroDB, while you play an episode, to find out when its intro and credits are. Thor sends the show's number at The Movie Database, the season, the episode and its length, and nothing about you. To stop it, switch off both Play the next episode and Skip intros and recaps under Settings, Movies and TV.

TVmaze, when you open the page of a show from your Jellyfin server, for pictures of episodes that the server has none of. Thor sends the show's number at IMDb and nothing about you, and loads the pictures from there.

Trakt and TVmaze, when you open the page of a movie or show and some of its cast have no picture. Thor sends Trakt the title, or its number at IMDb or The Movie Database, and sends TVmaze the names of the actors still without a picture. It sends nothing about you, needs no account, and loads the pictures from there.

The Movie Database (TMDB), only in versions of Thor that show its information. When you open the page of a movie or show, or rest on it in the list, Thor asks for it by its number, or by its name and year, and loads pictures from there. Nothing about you is sent. Titles from a Jellyfin server aren't looked up there.

GitHub, to show what is new in your version. If you type "demo" as the server, the demo playlist comes from there too, and its films from the sites that host them.

## Thor account and sync, only if you switch it on

Sync keeps several devices the same. It is off until you start it under Settings, Profiles and Help, Create a Thor account. It asks for no name or email. Thor makes a random code, and every device with that code shares the same data.

You can also make an account with a username and password, on a web page that a QR code on the TV opens on your phone. The password is turned into keys there, on your phone. The server then keeps the username, your code locked with a key made from your password, and a second key made from it that shows the password is right. The password itself is never sent. Somebody who got hold of the server's data could try passwords one by one, so choose a long one that you use nowhere else.

Synced are your profiles with their names and pictures, colors and other styles, favorites, recent channels, the order of channels, hidden groups, teams, reminders and where you left off. Your TV login is included only if you switch that on. The PIN, recordings, the keys to Trakt and Simkl and your Jellyfin server are never synced.

Thor encrypts all of it on your Apple TV before it is sent, with a key made from your code. The code and the key never leave your devices on their own, so neither Kaden Ward nor anyone else who runs the server can read what is stored. The server keeps the encrypted data, the day it was last used, and a number that stands for it. It runs at Cloudflare, which handles the connection under its own privacy policy.

You can delete it at any time with Delete my account and synced data, in the same place. It is gone from the server at once, and your devices stop syncing. Data that no device has used for 400 days is deleted by itself, and its account with it.

## Setup from your phone

When you scan the code on the TV, your phone talks to the Apple TV directly over your home network. What you type there goes to the Apple TV and not through the internet. The connection isn't encrypted and works only while the code is on screen, so use your own Wi-Fi.

## Sharing

Thor's maker doesn't collect, sell or share personal data. If you report a problem on GitHub, what you write there is public.

If you test Thor through TestFlight, Apple passes crash reports, how often you opened it and any feedback you send on to Thor's maker. If you were invited by email, your name and address too. Apple's own privacy policy covers how that works.

## Deleting your data

Remove your playlists under Settings, Playlist, disconnect Trakt and Simkl and sign out of Jellyfin if you use them, and then delete the app. Do it in that order, because an Apple TV can keep logins in its keychain after an app is deleted.

## Children

Thor doesn't knowingly collect data from anyone, including children. A kids profile is a setting on your Apple TV and is sent nowhere.

## Changes and contact

If this policy changes, the new version appears here and in the app, with a new date. Questions: github.com/KadenFreezie/Thor/issues
