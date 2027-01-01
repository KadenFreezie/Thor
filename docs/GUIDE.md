# Using Thor

## Live TV

**Live TV** is a timeline guide with a preview of the highlighted channel. Programme data comes from three places, in this order:

1. your provider's guide file, downloaded in the background
2. the provider's listing for that one channel, when the file doesn't cover it
3. an extra XMLTV link of your own (`.xml` or `.xml.gz`), set in **Settings**

**Settings > Connections** says when it is fetched:

- **Updates** happen by themselves: the playlists every time Thor opens, the guide every 12 hours.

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

Hold the click on a show in the guide and choose **Record**, or choose **Record** in the player. **Settings > TV Guide > Recordings** has what was recorded, what is still to come, how many minutes to add before and after, and when old recordings are deleted. They also show on Home: click a recording to play it, and **View all** there opens the page with the ones that are running or still to come.

- Thor has to be open. tvOS stops an app that isn't on screen, so going to the home screen, or switching the Apple TV off along with the TV, interrupts a recording. When Thor comes back before the show is over, it goes on in the same file.
- On a plan with one stream, you can watch the channel that is being recorded, and no other. If a planned recording needs the stream you're using, Thor asks first and starts by itself after 30 seconds.
- tvOS may delete recordings when the Apple TV runs out of space, and Thor stops recording before it gets that far.
- Channels that only come in parts (HLS) can't be recorded.

## Playback

**Settings > Menus and Home** can open Thor on the last channel, and **Settings > Picture and Sound** can match the TV to each stream's frame rate. Both start switched off. For the second one, also turn on **Match Content > Match Frame Rate** in the Apple TV's own **Settings > Video and Audio**.

With **VLC** picked for live channels, **Settings > Picture and Sound > Picture > True HDR and Dolby Vision** plays live channels that broadcast in HDR10, HLG or Dolby Vision with Apple's own decoders, so the TV gets the real thing. It starts switched off. Turn on **Match Content > Match Dynamic Range** in the Apple TV's settings too. Everything else keeps playing with VLC. It has no effect on AetherEngine, which does this by itself. Subtitles and picture looks aren't available on those channels.

**Settings > Player > Connection > Engine for live channels** picks what plays them, always inside Thor. **AetherEngine** is the default: it shows HDR and Dolby Vision, passes Dolby Atmos on, and keeps 1080i sports smooth. If it can't play a channel, VLC takes over. After the second time that channel goes straight to VLC. Picking an engine again gives every channel a fresh start. AetherEngine has no picture looks. With a picture look, brightness, contrast or color set, Thor plays on VLC by itself, but stays on AetherEngine for HDR and Dolby Vision, and where pass-through, lossless surround or Atmos speakers are on. It plays the guide's small picture and Multiview too. A channel goes on as it is between the guide and the player; with **Match Content** switched on in the Apple TV's settings, it is opened anew, so that the TV can switch its picture mode. If Thor closes by itself while it plays, Thor goes back to VLC; after a crash in Multiview, only Multiview does. To compare the two, turn on **Stream info** in the player, under **More** on live TV and under **Info** in a movie.

**Settings > Player > Connection > Engine for movies and episodes** picks what plays those. **AetherEngine** is the default: it plays 5.1, Dolby TrueHD and DTS as surround, and HDR and Dolby Vision as they are, with volume boost and tone. If it can't play a title, VLC goes on from the same place, and after the second time that source goes straight to VLC. **VLC** plays them in stereo, with picture looks. Recordings and past shows always play with VLC. If Thor closes by itself while AetherEngine plays a title, movies and episodes go back to VLC, and channels stay as they are.

**Settings > Picture and Sound** and **Settings > Player > Connection** also have:

- **Picture:** aspect ratio, smooth motion for 1080i, and **Upscale**. Full Dolby Vision layer adds the second layer of 4K Blu-ray rips that have one (Profile 7 FEL, up to 30 frames a second); Dolby Digital Plus Atmos then plays as ordinary surround. Lossless surround keeps TrueHD, DTS-HD and DTS in movies as they were made, up to 7.1, for a receiver or an eARC soundbar. Atmos speakers places the height effects of TrueHD Atmos and DTS:X on your speakers. Pass-through (experimental) sends Dolby Digital, Dolby Digital Plus, DTS and DTS-HD to the receiver as they are: turn the volume down first, and switch Continuous Audio Connection off on the Apple TV. Clearer voices, volume leveling and other speeds play decoded as usual. Look, brightness, contrast and color work with VLC, which Thor then picks by itself.
- **Upscale** (off at first) makes soft channels look better on a 4K TV: the Apple TV enlarges the picture itself, sharper than it does by default. Before that it takes away grain in brightness and color, the edges of compression blocks and some of the ripples around letters, and then sharpens edges, not grain. Thor measures how grainy a channel is and cleans it accordingly, so a clean one keeps its detail. **Light** does a little, **Balanced** is the one for grainy sports channels, and **Strong** does the most, for the worst ones. What stands still is cleaned the most; a ball or a player is left sharp, with a little more grain. It is for live channels up to 1080p that play with AetherEngine. Movies, episodes, recordings and past shows are never touched. HDR, Dolby Vision and 4K stay as they are, and so do channels on VLC, Multiview, the guide's small picture, and a channel with Dolby Atmos that would lose it. To compare, open **More > Picture > Upscale** while you watch: the picture changes as you click. The first time, from Off, the channel starts again for a moment, and what you could go back in is gone. Where the Apple TV can't keep up, Thor goes down a level for that channel, or leaves the picture alone; that row and **Stream info** say what it really runs at. While Upscale is on, Thor doesn't check whether a 1080p channel is a stretched one.
- **Home theater** (under Picture and Sound): Atmos speakers, pass-through, lossless surround, audio delay and the full Dolby Vision layer are on this page of their own.
- **Sound:** the preferred language, 5.1 by default where a channel has stereo too, clearer voices, and an audio delay for every channel. Volume leveling needs AetherEngine. **Even** brings quiet channels up, **Night** also brings loud moments down. Tone and volume boost work on both players. On AetherEngine these all turn Dolby Atmos into ordinary surround.
- **Subtitles:** on by default or not, the preferred language, size and style. **Softer subtitles in HDR** turns them down over an HDR picture. **Read subtitles aloud** has the Apple TV's own voice speak them over a movie or episode, with the film turned down meanwhile; it needs subtitles that are text, not pictures. **Line up with the speech**, in the player's subtitle settings, listens for a minute and moves subtitles that run early or late, by up to ten seconds. More subtitles come from your Jellyfin server, where it has a source of them. With them off, AetherEngine still shows those for a few foreign words, where a title marks them. If a stream has none in that language, none come on.
- **Real or stretched 4K and HD:** with AetherEngine, Thor looks into the picture of a 4K or 1080p channel every now and then while you watch it. Real 4K has detail that HD can't hold, and real 1080p has more than 720p; a stretched picture doesn't. Once several scenes agree, a 4K channel shows as **True 4K** or **Upscaled**, and a stretched 1080p one as **Upscaled** too. The player says so for a few seconds in the top right corner. That takes a minute or so for real 4K and at least four for a stretched one, as it may have been an advertisement. Until then it says 4K or 1080p. When Thor picks, an upscaled channel counts as what it was made from: 1080p or 720p for 4K, and 720p or SD for 1080p. To go through all the 4K channels at once, use **Settings > Picture and Sound > Picture > Check 4K channels**. **Check all channels**, right below it, notes the true resolution of every channel, and looks closer at the 4K ones. It never opens more of a playlist's channels at once than your plan allows, checks two playlists side by side (or just the one you pick with **Playlist** before starting), you can stop it and go on later, and what it found is kept when your playlist or Thor is updated. **Checked channels**, on the same page, lists what each one really holds and the categories still to go. Once a channel turned out to hold less than its name says, the name shows what it holds: "ABC 4K" becomes "ABC FHD". To ask about the channel you are watching, open **Info** in the player and choose **Check resolution**: it takes a few seconds to half a minute, and replaces what was on record. Thor can't tell with Dolby Vision or on VLC, and a broadcaster may have stretched the picture before it got to your provider. For games, channels that were seen to hold 1080p or more come before those that only say so. To switch it off: **Find stretched 4K and HD**, on the same page.
- **A 4K channel that only stretches HD:** if Thor hasn't noticed, mark it **Not real 4K**, under **More** in the player or under **Edit channel** when you hold it in the guide. It shows as HD, and Thor stops picking it first. A 4K channel that played at less counts as not 4K by itself, and where most of a category turns out that way, the rest are no longer shown as 4K until they have played.
- **Connection:** the engines, the buffer (longer is steadier), and the User-Agent, for providers that only let certain apps in. Reconnecting and the stream format look after themselves.
- **Ask before leaving**, in **Settings > Player**: a question before Back closes a movie or an episode, and a paused channel too if you like.

These start switched off or on automatic, and take effect when the next channel opens.

## The first start

After the launch animation Thor asks what to add: a TV provider, your own [Jellyfin](#jellyfin) server, or both. Scan the code in the shield to paste the logins on your phone, or type them with the remote. Either one alone is enough: choose **Continue without Jellyfin** or **Continue without live TV**, and add the other later in Settings.

Without Jellyfin, the movies and TV shows come from your provider, if it has any. Without a provider, Live TV and Recordings are left out of the menu until you add one in **Settings > Connections**.

After a first start, a guided tour greys the screen and lights up what is easy to miss, with **Next** and **Back**. The Back button leaves it, and **Settings > Profiles and Help > Tutorial** runs it again.

## Playlists

Sign in with an Xtream login, or put a plain M3U link in the server box on its own. For an M3U list, Thor reads the groups, logos and the guide it names. To look around without a provider, type `demo` in the server box: it adds a few free films, a guide and made-up games in Sports.

With more than one playlist, **Settings > Connections > Use all playlists as one** gives one guide, one search and one set of favorites. It is on by default. Switched off, the menu lists the playlists and uses one at a time.

Used as one, the guide's list of groups has a button at the top that names the playlist on show. Click it and pick **All** or one playlist. All lists each playlist's groups under its name. Favorites, search and games still use all of them.

**Default playlist** picks which one comes first, and the one Thor starts with when they are used one at a time. Holding the click on a playlist in the guide's menu does the same. Under **Playlist details** each playlist can be given a name, which shows in place of its address. There are buttons under each one to make it the primary (default) one, change its login, move it up or down, and remove it. Each playlist there also shows how many live categories and channels it has, while it is in use.

Copies of a channel, such as "ABC HD" and "ABC FHD", are listed as one. It plays the sharpest, or the version you pick: hold the click on it in the guide and choose **Versions**, or use **More > Version** in the player, or the **Sources** button in a movie. If a version stops working, Thor tries the next. Channels that only look alike, such as two cities' ABC, stay apart. **Settings > TV Guide > One entry per channel** switches this off, and **Split this channel** undoes a single one.

**Settings > Picture and Sound > Channel check** goes through your sports channels, your 4K channels or everything, and can be stopped and picked up later. **Checked channels** lists what was found: click one to watch it or check it again. Results are checked again after a month.

A game's page lists your channels with the sharpest first. **Find the best picture** plays each of them, looks whether a 1080p picture is a stretched 720p one, and among those of the same resolution puts the smoothest and fullest first, marked **Best**. Channels you watch for a while are measured too.

If a channel shows no guide or the wrong one, hold the click on it in the guide and choose **Fix the guide**.

## Sports

**Sports** shows live scores, schedules and tables for the big leagues and dozens more, and finds the channels in your playlist that carry each game. It looks for both teams in your guide and in channel names ("Showing it"), then for the networks listed for the game ("Maybe"). If a channel dies during a game, the next one takes over. **Teams** picks the teams and leagues you follow. **Settings > Sports > Scores > Hidden** hides them everywhere, and Thor then stops checking for them. **Leagues** picks which ones show.

Scores come from TheSportsDB. When live scores are down, a line on the Sports page says so. Games, channels and reminders go on without them. Team names belong to their owners.

## Movies and series

Thor switches them on when you connect [Jellyfin](#jellyfin), or when your provider has some. **Settings** has a switch for each, which adds it to the sidebar, Home, search and Favorites.

To search in Movies and TV, press up from the first row. The search keeps looking while you type or speak, and the results are there when you close the keyboard.

**Movies & TV** shows the highlighted title over the whole screen, then what you are watching, the genres and your rows. A genre's page starts with its new releases, what is trending and what is popular, from Trakt's public lists, and then everything you have of it. Anime counts as Animation only: it stays out of the other genres, the New and Best rated rows and the full grid. You find it under Animation, in your server's or playlist's anime categories and with search.

**Settings > Movies and TV > Lists** picks the rows on Home and Movies & TV. Trending, popular and anime lists from Trakt are there from the start and update by themselves, and your Trakt watchlist and your own Trakt lists once you connect Trakt. With Simkl connected, what you plan to watch there gets rows too. You can also add a link from a list service, which ends in `manifest.json`: type it, or scan the code there and paste it on your phone. Thor shows its lists, and reads nothing else there. Lists show only what your playlist or server has. A Jellyfin server made of catalogs shows its own rows, without Trakt's public lists, and is asked for a title when you click it.


A title's page shows what your provider sends: plot, cast, director, age rating, and the file's quality where it is known. Cast who come without a picture get one from Trakt or [TVmaze](https://www.tvmaze.com), where there is one. Where your provider or Jellyfin server names a trailer, **Trailer** opens it in the YouTube app, which needs to be on the Apple TV. YouTube can't send you back by itself: open Thor again and the title is still there, without the intro. **More like this** comes from your own playlist. **Calendar**, on Movies & TV, shows the next episodes of your favorite and half-watched shows, from TVmaze, the next seven days side by side. With Jellyfin, a face in the cast or the studio's name shows what else the server has of theirs. With [Jellyfin](#jellyfin) it all comes from your server, which usually knows more.

Back asks before it closes a movie or an episode, which waits meanwhile. Your place is saved either way. **Settings > Player > Ask before leaving** switches the question off.

**Settings > Player > Skip intros and recaps** shows a button during an intro or recap, or jumps over it by itself. **Play the next episode** counts down during the credits. Press the button to go on at once, or Back to watch the credits. When they start comes from [TheIntroDB](https://theintrodb.org), which its users fill in, or from chapters in the file. It needs the show's number from your provider, so not every episode has it. Without it, the next episode starts at the very end.

**Settings > Connections > Trakt and Simkl** adds what you watch to your profile there. Pick a service, scan the code with your phone and allow Thor. From then on it shows what you're playing, and marks it as watched once you stop after 80 percent. Nothing is sent in the first 20 seconds. Each of Thor's profiles connects its own accounts. Live TV is never sent.

Films are recognized by the number your provider sends along, or else by name and year. When neither is clear, Thor leaves it out rather than add the wrong one, and the line under the service says so.

Thor uses Trakt but is not endorsed or certified by Trakt.

## Jellyfin

On a server made of catalogs, a catalog that asks for a genre or a year gets a row for each of its first twenty.

If you have a [Jellyfin](https://jellyfin.org) server, its movies and TV shows can take the place of your provider's. Live TV and sports stay with your provider. Without a server, nothing changes.

**Settings > Connections > Jellyfin** signs in, for the profile you're using:

1. Type the server's address, such as `jellyfin.example.com` or `mynas.local:8096`. For a long one, scan the code and paste it on your phone.
2. Pick your name and type your password. If your server uses a PIN, type it as the password. Or choose **Quick Connect** and type the code in a Jellyfin app that is signed in already.

Each profile signs in by itself. A kids profile doesn't, because it has no movies and shows.

- Favorites, **Continue watching** and what you've watched are the server's own, the same as in your other Jellyfin apps. Thor brings them in every time it opens, along with what the server knows from Trakt, Simkl and the like. **Not watched** on the Movies and TV page then leaves out what you've seen.
- The search also asks the server. Where it is made of catalogs rather than files, the page shows the first hundred titles of each, and the search finds the rest.
- Where the server goes looking for streams, Play opens a list of every source it found: click one to watch it. The buttons above the list narrow it down, and **Look again** has the server search anew. The next episodes stay with the same kind of source. **Settings > Movies and TV > Auto play source** can instead take the server's first choice, or the one you used last for that movie or show. A source that Thor took by itself and that shows no picture within 15 seconds makes way for the next one; one you pick from the list is left alone. An episode that the server has no picture of gets one from [TVmaze](https://www.tvmaze.com), where it has one.
- Where it has files, Play starts at once. To pick a different source, hold the click on **Play** and choose **Choose a source**.
- With a Jellyfin server, hold the click on an episode for **Watched up to here**, **Season watched** and **Season unwatched**.
- To change the source while you watch, open the player's options and choose **Source**. It goes on from the same place.
- If a source doesn't start, Thor tries the next one.
- Thor plays files as they are. If one won't play, it asks the server to convert it, where the server can.
- If your server reports to Trakt or Simkl itself, don't connect them in Thor as well, or everything is counted twice.
- The server's address and its key stay on this Apple TV, in no backup and no sync. **Sign out** on the same page goes back to your provider's movies and shows.

## Look, storage and updates

**Settings > Appearance** has how Thor looks and moves:

- **Colors:** accent colors for the highlight and the marker on the timeline, filling the selection or outlining it, and a rainbow outline.
- **Animations:** on or off.
- **Launch animation:** off, on, or on with sound.
- **Left menu:** out of the way until you go left, or its icons always on screen.
- **24-hour clock:** times as 19:30. Off, they are written as the Apple TV writes them.

**Settings > Menus and Home** has what is shown where: the pages in the left menu and their order, movies and TV shows on or off, the rows on Home, the big picture, what Thor opens with, search, and the Apple TV's home screen.

**Settings** has a search at the top. It also knows other words for a setting, such as "sidebar" for the menu.

The left menu opens when you press left at the edge of a page, or Back. All but the icon strip leave the whole screen to the page.

**Settings > Connections > Update** fetches the channels and the guide again. Thor keeps both on the Apple TV, so it starts with them and refreshes behind the scenes. **Settings > Connections > Storage** shows how much that takes and deletes it.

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

A sync code from an earlier version still works, without an account:

1. On the Apple TV that already syncs with a code, open the same page. It shows the code.
2. On the other one, type that code in the same place. On a new Apple TV, you can also type it as the server on the first screen. With an iPhone nearby, scan the code and paste it with the phone's keyboard.

A device that joins takes over the look of the others and adds its own favorites to theirs. After that, changes arrive as soon as Thor is opened, or within half an hour while it is open. If two devices change the same thing, the one that syncs last wins.

- **Sync the TV login too** signs new devices in by themselves. It is off at first.
- Recordings, the PIN, Trakt and Simkl, Jellyfin, and settings that depend on the TV or the network stay on each device: engine, buffer, HDR, frame rate, sound delay and the like. A moving profile picture arrives as a still one.
- Everything is encrypted before it leaves the Apple TV, and the server never gets the code. That also means that nobody can recover it: if you lose your password or code and all your devices, what was synced is lost.
- **Delete my account and synced data** removes it from the server for good. What is on each device stays.

## Test log

**Settings > Profiles and Help > Report a problem** lists what Thor did, for finding out why something didn't work. Its code opens the log on your phone, to copy and to report a problem with. It stays on the Apple TV otherwise. It clears itself: the newest 600 lines stay, for three days at most. Addresses, links and logins are left out, channel names are not.

## Home

The big picture on Home goes on by itself. Anime isn't in it, only in its own rows and the lists. Press left on its first button or right on its last one to change it yourself. On the first pick, left opens the menu. **Settings > Menus and Home** has how many seconds it waits, whether games are in it, whether artwork stays behind the rows, and the order of the rows on Home.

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

In a movie or an episode, press down for square buttons over the time bar: **Info** (speed, sleep timer, picture, stream info), **Chapters**, **Episodes**, **Sources** and **Audio & Subtitles**. A click opens that one's card. **Settings > Player > Show what's playing** names resolution, HDR and sound as it starts. With Jellyfin, **Sources first** picks which sharpness Play takes, and a film that keeps stopping offers a less sharp one. The time bar names the chapters, with intro, recap and credits striped. Pause and wait a moment for what it is about and who is in it.

Live scores show with the controls, always, or never: see **Settings**.

**Multiview** shows up to four channels. Click one to hear it, click it again to fill the screen, hold for more. It needs a plan that allows as many streams at once.

## In the guide

Back jumps to the top of the category. Play/Pause opens the category list from anywhere. Hold the click on a channel for favorites, multiview, arranging and hiding.
