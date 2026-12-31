# Using Thor

## Live TV

**Live TV** is a timeline guide with a preview of the highlighted channel. Programme data comes from three places, in this order:

1. your provider's guide file, downloaded in the background
2. the provider's listing for that one channel, when the file doesn't cover it
3. an extra XMLTV link of your own (`.xml` or `.xml.gz`), set in **Settings**

**Settings > Playlists** says when it is fetched:

- **Update TV guide** and **Update playlists:** every time Thor opens, every 4, 8, 12 or 24 hours, or only by hand. The guide starts at every 12 hours, the playlists at every time Thor opens. New channels appear in place, without the page reloading. Thor can't update while it is closed, so a missed update happens when you open it. Coming back within ten minutes doesn't count as opening. An M3U list is always read when Thor starts, because its links can change.

**Settings > TV Guide** has the rest:

- **Time offset:** moves every show by whole hours, when your provider's times are off.
- **Past shows:** how far the timeline goes back, up to three days. It starts switched off. With it on, left goes back in time before it reaches the menu, and Back still opens the menu. A past show plays with a click, if your provider keeps it.
- **Upcoming shows:** how far it looks ahead, from half a day to three days.
- **Reminders change the channel:** when the show or game starts, Thor goes to its channel without asking. If it has been on for more than five minutes, or Thor finds no channel for a game, it asks as usual.

If your plan allows one stream and you watch on another device too, turn off **Play channels as you highlight them** in **Settings > TV Guide**. The guide then shows a channel's logo, and nothing plays until you click.

Click a show that hasn't started to be reminded of it. Upcoming games have a **Remind me** button. The reminder comes up on whatever screen of Thor is open, and **Settings > TV Guide > Your reminders** lists them all and can send a test. Apple TV doesn't let apps show reminders while they are closed.

## Past shows

Some providers keep what was on their channels for a few days. Where they do, hold the click on a channel in the guide for **Past shows**, or on what is on now for **Start over**, which is also a button in the player. It works with Xtream logins and with M3U lists that say how to ask for it. If the wrong show plays, correct the hours with **Settings > TV Guide > Past shows time correction**. **Settings > Player > Start over and past shows** switches all of it off.

## Recording

Hold the click on a show in the guide and choose **Record**, or choose **Record** in the player. **Settings > TV Guide > Recordings** has what was recorded, what is still to come, how many minutes to add before and after, and when old recordings are deleted. They also show on Home, and on a page of their own in the left menu: click a recording to play it, or one that is running or still to come to stop it. **Settings > Menus and Home** takes the page out of the menu.

- Thor has to be open. tvOS stops an app that isn't on screen, so going to the home screen, or switching the Apple TV off along with the TV, interrupts a recording. When Thor comes back before the show is over, it goes on in the same file.
- On a plan with one stream, you can watch the channel that is being recorded, and no other. If a planned recording needs the stream you're using, Thor asks first and starts by itself after 30 seconds.
- tvOS may delete recordings when the Apple TV runs out of space, and Thor stops recording before it gets that far.
- Channels that only come in parts (HLS) can't be recorded.

## Playback

**Settings > Menus and Home** can open Thor on the last channel, and **Settings > Picture and Sound** can match the TV to each stream's frame rate. Both start switched off. For the second one, also turn on **Match Content > Match Frame Rate** in the Apple TV's own **Settings > Video and Audio**.

**Settings > Picture and Sound > True HDR and Dolby Vision** plays live channels that broadcast in HDR10, HLG or Dolby Vision with Apple's own decoders, so the TV gets the real thing. It starts switched off. Turn on **Match Content > Match Dynamic Range** in the Apple TV's settings too. Everything else keeps playing with VLC. It has no effect on AetherEngine, which does this by itself. Subtitles and picture looks aren't available on those channels.

**Settings > Player > Connection > Engine for live channels** picks what plays them, always inside Thor. **AetherEngine** is the default: it shows HDR and Dolby Vision, passes Dolby Atmos on, and keeps 1080i sports smooth. If it can't play a channel, VLC takes over. After the second time that channel goes straight to VLC. Picking an engine again gives every channel a fresh start. AetherEngine has no picture looks, tones or volume boost, and starts a channel anew when you go between the guide and the player. If Thor closes by itself while it plays, Thor goes back to VLC. To compare the two, turn on **Stream info** in the player, under **More** on live TV and under **Info** in a movie.

**Settings > Player > Connection > Engine for movies and episodes** picks what plays those. **AetherEngine** is the default: it plays 5.1, Dolby TrueHD and DTS as surround, and HDR and Dolby Vision as they are. If it can't play a title, VLC goes on from the same place, and after the second time that source goes straight to VLC. **VLC** plays them in stereo, with picture looks and volume boost. Recordings and past shows always play with VLC. If Thor closes by itself while AetherEngine plays a title, movies and episodes go back to VLC, and channels stay as they are.

**Settings > Picture and Sound** and **Settings > Player > Connection** also have:

- **Picture:** aspect ratio, smooth motion for 1080i, and upscaling of SD and 720p channels with AetherEngine. Full Dolby Vision layer adds the second layer of 4K Blu-ray rips that have one (Profile 7 FEL, up to 30 frames a second); Dolby Digital Plus Atmos then plays as ordinary surround. Lossless surround keeps TrueHD, DTS-HD and DTS in movies as they were made, up to 7.1, for a receiver or an eARC soundbar. Atmos speakers places the height effects of TrueHD Atmos and DTS:X on your speakers. Pass-through (experimental) sends Dolby Digital, Dolby Digital Plus, DTS and DTS-HD to the receiver as they are: turn the volume down first, and switch Continuous Audio Connection off on the Apple TV. Clearer voices, volume leveling and other speeds play decoded as usual. Look, brightness, contrast and color work with VLC.
- **Home theater** (under Picture and Sound): Atmos speakers, pass-through, lossless surround, audio delay and the full Dolby Vision layer are on this page of their own.
- **Sound:** the preferred language, 5.1 by default where a channel has stereo too, clearer voices, and an audio delay for every channel. Volume leveling needs AetherEngine. **Even** brings quiet channels up, **Night** also brings loud moments down. Clearer voices and leveling turn Dolby Atmos into ordinary surround there. Tone and volume boost need VLC.
- **Subtitles:** on by default or not, the preferred language, size and style. **Softer subtitles in HDR** turns them down over an HDR picture. **Read subtitles aloud** has the Apple TV's own voice speak them over a movie or episode, with the film turned down meanwhile; it needs subtitles that are text, not pictures. **Line up with the speech**, in the player's subtitle settings, listens for a minute and moves subtitles that run early or late, by up to ten seconds. **Search online**, under **Audio & Subtitles** in a movie or episode, finds them at OpenSubtitles: it needs a free API key from opensubtitles.com, typed in once at **Settings > Picture and Sound > OpenSubtitles key**. With Jellyfin, the server's own subtitle plugin is asked first, without a key, where your account may manage subtitles. With them off, AetherEngine still shows those for a few foreign words, where a title marks them. If a stream has none in that language, none come on.
- **Connection:** the buffer, how long a picture may stand still before Thor reconnects, a size limit for HLS channels, and the User-Agent, for providers that only let certain apps in. **Clear failovers** lets channels and titles that went over to VLC try AetherEngine again.
- **Ask before leaving a pause:** a question before Back closes a paused channel.

These start switched off or on automatic, and take effect when the next channel opens.

## The first start

After the launch animation Thor asks what to add: a TV provider, your own [Jellyfin](#jellyfin) server, or both. Scan the code in the shield to paste the logins on your phone, or type them with the remote. Either one alone is enough: choose **Continue without Jellyfin** or **Continue without live TV**, and add the other later in Settings.

Without Jellyfin, the movies and TV shows come from your provider, if it has any. Without a provider, Live TV and Recordings are left out of the menu until you add one in **Settings > Playlists**.

After a first start, a guided tour greys the screen and lights up what is easy to miss, with **Next** and **Back**. The Back button leaves it, and **Settings > Profiles and Help > Tutorial** runs it again.

## Playlists

Sign in with an Xtream login, or put a plain M3U link in the server box on its own. For an M3U list, Thor reads the groups, logos and the guide it names. To look around without a provider, type `demo` in the server box: it adds a few free films, a guide and made-up games in Sports.

With more than one playlist, **Settings > Playlists > Use all playlists as one** gives one guide, one search and one set of favorites. It is on by default. Switched off, the menu lists the playlists and uses one at a time.

Used as one, the guide's list of groups has a button at the top that names the playlist on show. Click it and pick **All** or one playlist. All lists each playlist's groups under its name. Favorites, search and games still use all of them.

**Default playlist** picks which one comes first, and the one Thor starts with when they are used one at a time. Holding the click on a playlist in the guide's menu does the same. Under **Playlist details** each playlist can be given a name, which shows in place of its address. There are buttons under each one to make it the primary (default) one, change its login, move it up or down, and remove it. Each playlist there also shows how many live categories and channels it has, while it is in use.

Copies of a channel, such as "ABC HD" and "ABC FHD", are listed as one. It plays the sharpest, or the version you pick: hold the click on it in the guide and choose **Versions**, or use **More > Version** in the player, or the **Sources** button in a movie. If a version stops working, Thor tries the next. Channels that only look alike, such as two cities' ABC, stay apart. **Settings > TV Guide > One entry per channel** switches this off, and **Split this channel** undoes a single one.

If a channel shows no guide or the wrong one, hold the click on it in the guide and choose **Fix the guide**.

## Sports

**Sports** shows live scores, schedules and tables for the big leagues and dozens more, and finds the channels in your playlist that carry each game. It looks for both teams in your guide and in channel names ("Showing it"), then for the networks listed for the game ("Maybe"). If a channel dies during a game, the next one takes over. **Teams** picks the teams and leagues you follow. **Settings > Sports > Hide all scores** hides them everywhere, and Thor then stops checking for them. **Leagues** picks which ones show, as two columns or as sport tiles: see **Settings > Appearance**.

Scores come from TheSportsDB. When live scores are down, a line on the Sports page says so. Games, channels and reminders go on without them. Team names belong to their owners.

## Movies and series

Thor switches them on when you connect [Jellyfin](#jellyfin), or when your provider has some. **Settings** has a switch for each, which adds it to the sidebar, Home, search and Favorites.

To search in Movies and TV, press up from the first row. The search keeps looking while you type or speak, and the results are there when you close the keyboard.

**Discover** in the left menu has only movies and TV shows: a big picture that moves on to the next pick by itself, the genres, and your rows. A genre's page starts with its new releases, what is trending and what is popular, from Trakt's public lists, and then everything you have of it. Anime counts as Animation only: it stays out of the other genres, the New and Best rated rows and the full grid. You find it under Animation, in your server's or playlist's anime categories and with search. The arrow beside its buttons goes on at once. With Animations off it stays until you press it.

**Settings > Movies and TV > Lists** picks the rows on Home and Discover. Trending, popular and anime lists from Trakt are there from the start and update by themselves, and your Trakt watchlist and your own Trakt lists once you connect Trakt. With Simkl connected, what you plan to watch there gets rows too. You can also add a link from a list service, which ends in `manifest.json`: type it, or scan the code there and paste it on your phone. Thor shows its lists, and reads nothing else there. Lists show only what your playlist or server has. A Jellyfin server made of catalogs shows all of its own rows too, and is asked for a title when you click it.

In the **Shelves** layout, the highlighted title's picture fills the screen, with its rating, length and plot above the rows. **Settings > Appearance > Movies & TV layout** has three others.

A title's page shows what your provider sends: plot, cast, director, age rating, and the file's quality where it is known. Cast who come without a picture get one from Trakt or [TVmaze](https://www.tvmaze.com), where there is one. Where your provider or Jellyfin server names a trailer, **Trailer** opens it in the YouTube app, which needs to be on the Apple TV. **More like this** comes from your own playlist. **Calendar**, on Movies & TV, shows the next episodes of your favorite and half-watched shows, from TVmaze: the next seven days side by side, or, with **Settings > Appearance > Calendar layout > Day rows**, a row of posters for each day. With Jellyfin, a face in the cast or the studio's name shows what else the server has of theirs. With [Jellyfin](#jellyfin) it all comes from your server, which usually knows more.

Back asks before it closes a movie or an episode, which waits meanwhile. Your place is saved either way. **Settings > Player > Ask before leaving a movie or show** switches the question off.

**Settings > Player > Skip intros and recaps** shows a button during an intro or recap, or jumps over it by itself. **Play the next episode** counts down during the credits. Press the button to go on at once, or Back to watch the credits. When they start comes from [TheIntroDB](https://theintrodb.org), which its users fill in, or from chapters in the file. It needs the show's number from your provider, so not every episode has it. Without it, the next episode starts at the very end.

**Settings > Movies and TV > Trakt and Simkl** adds what you watch to your profile there. Pick a service, scan the code with your phone and allow Thor. From then on it shows what you're playing, and marks it as watched once you stop after 80 percent. Nothing is sent in the first 20 seconds. Each of Thor's profiles connects its own accounts. Live TV is never sent.

Films are recognized by the number your provider sends along, or else by name and year. When neither is clear, Thor leaves it out rather than add the wrong one, and the line under the service says so.

Thor uses Trakt but is not endorsed or certified by Trakt.

## Jellyfin

If you have a [Jellyfin](https://jellyfin.org) server, its movies and TV shows can take the place of your provider's. Live TV and sports stay with your provider. Without a server, nothing changes.

**Settings > Movies and TV > Jellyfin** signs in, for the profile you're using:

1. Type the server's address, such as `jellyfin.example.com` or `mynas.local:8096`. For a long one, scan the code and paste it on your phone.
2. Pick your name and type your password. If your server uses a PIN, type it as the password. Or choose **Quick Connect** and type the code in a Jellyfin app that is signed in already.

Each profile signs in by itself. A kids profile doesn't, because it has no movies and shows.

- Favorites, **Continue watching** and what you've watched are the server's own, the same as in your other Jellyfin apps. Thor brings them in every time it opens, along with what the server knows from Trakt, Simkl and the like. **Not watched** on the Movies and TV page then leaves out what you've seen.
- The search also asks the server. Where it is made of catalogs rather than files, the page shows the first hundred titles of each, and the search finds the rest.
- Where the server goes looking for streams, Play opens a list of every source it found: click one to watch it. The buttons above the list narrow it down, and **Look again** has the server search anew. The next episodes stay with the same kind of source. To always start with the server's first choice, switch on **Settings > Movies and TV > Auto play first source**. **Auto play previous source** plays a movie or show you have watched with the source you had before. A source that Thor took by itself and that shows no picture within 15 seconds makes way for the next one; one you pick from the list is left alone. An episode that the server has no picture of gets one from [TVmaze](https://www.tvmaze.com), where it has one.
- Where it has files, Play starts at once. To pick a different source, hold the click on **Play** and choose **Choose a source**.
- To change the source while you watch, open the player's options and choose **Source**. It goes on from the same place.
- If a source doesn't start, Thor tries the next one.
- Thor plays files as they are. If one won't play, it asks the server to convert it, where the server can.
- If your server reports to Trakt or Simkl itself, don't connect them in Thor as well, or everything is counted twice.
- The server's address and its key stay on this Apple TV, in no backup and no sync. **Sign out** on the same page goes back to your provider's movies and shows.

## Look, storage and updates

**Settings > Appearance** has everything about how Thor looks and moves:

- **Colors:** 28 accent colors for the highlight and the marker on the timeline, filling the selection or outlining it, and a rainbow outline.
- **Animations:** everything that moves. Four ways to change pages, five ways for the highlight to move between cards, and eight ways for icons to move, from still to drawing themselves. Only the icon you land on or switch on moves. The choice you're on plays beside the list. The switch turns those off. Here too: the **launch** (two animations, the shield behind Thor's name or the shield as the O, and their sound), six ways for the **left menu** to open and close, and four ways for the **guide's sections** to open.
- **Left menu:** the shield and the look of Thor's name.
- **24-hour clock:** times as 19:30. Off, they are written as the Apple TV writes them.
- **Layouts:** of Movies & TV and of the Leagues page, and a compact guide.

**Settings > Menus and Home** has what is shown where: the pages in the left menu and their order, movies and TV shows on or off, the rows on Home, the big picture, what Thor opens with, search, and the Apple TV's home screen.

**Settings** has a search at the top. It also knows other words for a setting, such as "sidebar" for the menu.

The left menu opens when you press left at the edge of a page, or Back. All but the icon strip leave the whole screen to the page.

**Update** in the menu fetches the channels and the guide again. Thor keeps both on the Apple TV, so it starts with them and refreshes behind the scenes. **Settings > Playlists > Storage** shows how much that takes and deletes it.

Thor checks this repository for a newer version. A dot on **Settings** means there is one, and **Settings > Profiles and Help > What's New** says what changed.

## Hiding what you don't use

Open the group list in the guide and hold the click on a group to hide it, or hold the click on a channel in the guide. **Settings** has switches for every group and brings hidden channels back. Hidden groups and channels also stay out of search, Home and Sports.

**Rename** is in the same place: hold the click on a channel in the guide, or on a group in the group list. Leaving the name empty goes back to your provider's.

## Profiles and your phone

**Settings > Profiles and Help > Profiles and phone setup** shows a code. Point a phone's camera at it, on the same Wi-Fi, to sign in, add profiles, choose photos or GIFs, pick what a kids profile may see, and set a PIN. Photos are cut square and shrunk; GIFs become a short loop. The same page saves everything to a backup file on the phone and restores it. The file never holds your TV login or PIN.

The page is served by the Apple TV itself, only while the code is on screen, and goes no further than your home network. It isn't encrypted there, so use your own Wi-Fi rather than a public one.

**Settings > Menus and Home > Always ask who's watching** starts Thor at the profiles every time.

Each profile has its own favorites, order, hidden groups and teams. Playlists and settings are shared.

## Thor account

**Settings > Profiles and Help > Create a Thor account** keeps your profiles, colors and styles, favorites, order, hidden groups, teams, reminders and places in movies the same on every Apple TV.

With an account, scan the QR code on that page with your phone. It opens a web page where you sign in or create an account with a username (3 to 24 letters, numbers, dots or dashes) and a password of 8 or more. The Apple TV then signs in by itself. There is no email.

- Do the same on each Apple TV.
- A forgotten password can be replaced: scan the QR code on any Apple TV that is still signed in. The same adds an account to a sync code you already use.
- **Delete my account and synced data** removes both, for all devices.

It also works without an account:

1. On the Apple TV that has everything, choose **Make a sync code**. It shows a code.
2. On the other one, type that code in the same place. On a new Apple TV, you can also type it as the server on the first screen. With an iPhone nearby, scan the code and paste it with the phone's keyboard.

A device that joins takes over the look of the others and adds its own favorites to theirs. After that, changes arrive as soon as Thor is opened, or within half an hour while it is open. If two devices change the same thing, the one that syncs last wins.

- **Sync the TV login too** signs new devices in by themselves. It is off at first.
- Recordings, the PIN, Trakt and Simkl, Jellyfin, and settings that depend on the TV or the network stay on each device: engine, buffer, HDR, frame rate, sound delay and the like. A moving profile picture arrives as a still one.
- Everything is encrypted before it leaves the Apple TV, and the server never gets the code. That also means that nobody can recover it: if you lose your password or code and all your devices, what was synced is lost.
- **Delete my account and synced data** removes it from the server for good. What is on each device stays.

## Test log

**Settings > Profiles and Help > Report a problem** lists what Thor did, for finding out why something didn't work. Its code opens the log on your phone, to copy and to report a problem with. It stays on the Apple TV otherwise. It clears itself: the newest 600 lines stay, for three days at most. Addresses, links and logins are left out, channel names are not.

## Home

The big picture on Home and Discover goes on by itself. Anime isn't in it, only in its own rows and the lists. Press left on its first button or right on its last one to change it yourself. On the first pick, left opens the menu. **Settings > Menus and Home** has how many seconds it waits, whether games are in it, whether artwork stays behind the rows, and the order of the rows on Home.

## Home screen row

With Thor in the top row of the home screen, your favorite channels and your teams' games show above the apps. Some signing certificates don't allow it, and **Settings** says so. If an install fails because of it, switch on **Remove extensions (Plug-ins)** in atvloadly: everything else works without it.

## Order

Open the category list in the guide and choose **Reorder**, or hold the click on a channel for **Move this channel**. Click a row to pick it up, move it with up and down, and click to put it down. Play/Pause sends it to the top.

## Search

**Search** finds channels by name, what's on now and what's coming up. A programme that hasn't started opens the guide at its time. **Settings > Menus and Home > Search** picks what it looks through, and whether live TV, movies or TV shows come first. With more than one playlist in use, **Live TV from** under the search field narrows the channels and programmes to one of them.

## Player

Recordings and past shows play with the engine that Settings has for movies and episodes, with VLC stepping in when needed.

**Player**, in the player's options and under **Audio & Subtitles** in a movie or episode, switches between AetherEngine and VLC for what is on, from the same place. Your choice in Settings stays as it is.

**Remember for this show**, under **Audio & Subtitles** in an episode (**Remember for this movie** in a movie), keeps the sound and subtitles for that title alone, such as Japanese sound with English subtitles for one anime. Every episode then starts with them, whatever Settings says; a change made while it is on is kept too.

The first click brings up the time bar and the buttons, with the time bar selected.

| On the time bar | Live TV | Movies and episodes |
|---|---|---|
| Click | Pause or play | Pause or play |
| Press left / right | Rewind / forward | 10 seconds back / 30 forward |
| Swipe left / right | Rewind / forward | Moves a marker along the timeline |
| Up | Buttons, then live scores | - |
| Down | - | Tabs |
| Left, with the controls hidden | Channel list | Rewind |
| Back | Hide the controls, then return to the guide | Hide the controls, then leave |

In movies and episodes a swipe works with the controls hidden too. Slow is exact, a flick goes far. The bubble shows the time and how far away it is. Click to go there, or press Back to stay. After 6 seconds without either, it goes away by itself.

Live channels can be paused and rewound as far back as you have been watching, or as far as there is room for on the Apple TV. Going back to the guide keeps the recording, and changing the channel deletes it. In a game, each score gets a mark on the timeline once you have seen it, and a swipe near one goes to just before it. The first has a switch in **Settings > Player**, the second in **Settings > Sports**. Channels that come in parts (HLS) can't be paused this way.

On live TV, buttons above the time bar lead to the channels, the last channel, starting over, recording, multiview, **Audio & CC** and **More**: favorites, version, picture (shape, look, smoothing), sound (tone, volume boost, sync), subtitles (size, sync), a sleep timer and stream info. Picture and sound choices are remembered. The score of the game on the channel stands in the corner.

In a movie or an episode, press down for square buttons over the time bar: **Info** (speed, sleep timer, picture, stream info), **Chapters**, **Episodes**, **Sources** and **Audio & Subtitles**. A click opens that one's card. **Settings > Appearance > Player menu > Side panel** shows them in a panel on the right instead. **Settings > Player > Show what's playing** names resolution, HDR and sound as it starts. With Jellyfin, **Sources first** picks which sharpness Play takes, and a film that keeps stopping offers a less sharp one. The time bar names the chapters, with intro, recap and credits striped. Pause and wait a moment for what it is about and who is in it.

Live scores show with the controls, always, or never: see **Settings**.

**Multiview** shows up to four channels. Click one to hear it, click it again to fill the screen, hold for more. It needs a plan that allows as many streams at once.

## In the guide

Back jumps to the top of the category. Play/Pause opens the category list from anywhere. Hold the click on a channel for favorites, multiview, arranging and hiding.
