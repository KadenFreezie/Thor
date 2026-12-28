# App Store listing

Everything App Store Connect asks for, ready to paste. Nothing here is part of the app.

## Not before all of this is true

- [x] ESPN and theScore are out of the app
- [ ] The scores server has a paid key and answers through its tunnel
- [ ] The Discord invite is in `Community`, or stays empty, which hides the page in Apple's builds
- [ ] The steps in `GOING_PRIVATE.md` are done, and the addresses below lead to the public repository
- [ ] The App Group `group.com.kadenfreezie.odintv` is on for both app IDs, and the home screen row shows in TestFlight
- [ ] The demo playlist plays on a real Apple TV
- [ ] Pause and rewind, HDR, and backup and restore were tried on a real Apple TV
- [ ] The privacy policy names a contact that isn't public

## Uploading

`.github/workflows/apple.yml` takes a published version, takes the GPL part out of VLC, signs it and uploads it to TestFlight.
It has no Mac or certificate to look after: Apple holds the certificate, and the key below lets the workflow use it.

Once, after the developer account is active:

1. On developer.apple.com, under Identifiers, add the App Group `group.com.kadenfreezie.odintv`.
2. Add the App IDs `com.kadenfreezie.odintv` and `com.kadenfreezie.odintv.homerow`, and switch on that App Group for both.
   The first one can't be changed anymore after the first upload.
3. In App Store Connect, add a new app for tvOS with `com.kadenfreezie.odintv`.
4. In App Store Connect, under Users and Access > Integrations, make a team key with the role Admin. A lower role can't sign.
   Its file can be downloaded only once.
5. Here on GitHub, under Settings > Secrets and variables > Actions > Secrets, add `ASC_KEY_ID`, `ASC_ISSUER_ID`,
   `ASC_KEY` (everything in the .p8 file) and `APPLE_TEAM_ID`. They never go in a file or a chat.

Then, for each version: Actions > Apple > Run workflow, branch `dev`, and the version you tried on the TV.
The button is there once this workflow has reached stable.

## Names

**Name** (30 at most): `Thor`
If that is taken: `Thor: Live TV Player`

**Subtitle** (30 at most): `Live TV from your playlist`

**Keywords** (100 at most): `iptv,m3u,xtream,playlist,player,epg,tv guide,sports,scores,multiview,rewind,hdr,xmltv,channels`

**Category:** Entertainment, then Sports

**Price:** Free

**Copyright:** `2026 Kaden Ward`

**Support address:** https://github.com/KadenFreezie/Thor/issues

**Privacy policy address:** https://github.com/KadenFreezie/Thor/blob/stable/docs/PRIVACY.md

**Apple TV privacy policy:** the text of `docs/PRIVACY.md`

## Description

Thor plays the live TV you already have. Add your own Xtream login or M3U playlist and it becomes a fast, clean TV app made for Apple TV.

Thor comes with no channels, playlists or subscriptions. You need your own from a provider that has the rights to what it shows.

A GUIDE THAT KEEPS UP
See every channel on one timeline, with a preview of the one you're on. Copies of a channel are folded into one entry that plays the sharpest version. Hide what you don't watch, put groups in your own order and search by channel or by what's on.

FIND THE GAME
Follow your teams and see their games, with scores for the big leagues. Thor looks through your own guide for the channel that has the game and takes you there. Set reminders, or hide scores until you've watched.

A PLAYER THAT STAYS OUT OF THE WAY
Pause and rewind live TV. Watch up to four channels at once. HDR10, HLG and Dolby Vision for channels that have them, and frame rate matching.

FOR THE WHOLE HOUSE
Everyone gets a profile with their own favorites and teams. A kids profile shows only what you allow, with a PIN.

EASY TO SET UP
Scan a code and type your login on your phone.

No accounts, no ads and no tracking.

Schedules and scores by TheSportsDB. Team names belong to their owners. Thor isn't connected to any league, team or TV provider.

## App privacy

**Do you or your third-party partners collect data from this app?** No.

Apple means by "collect" that data is sent off the device and kept for longer than it takes to answer. Thor's maker keeps nothing: the scores server logs no viewers. Look at this again whenever Thor starts talking to something new.

## Age rating

Answer No to every question about content: Thor has none of its own. No to social media, messaging, user-generated content, gambling, loot boxes and advertising. Yes to parental controls: a kids profile with a PIN.

Then set the higher rating **16+** yourself. A playlist can hold anything, much as a web browser can, and that is what Apple gives browsers.

## Encryption

Only the encryption that is part of tvOS. The build answers this question by itself.

## Content rights

**Does your app contain, show, or access third-party content?** Yes. **Do you have the rights?** Answer this one for the scores and schedules, with TheSportsDB's terms and the receipt at hand. The playlist is the user's own.

## Notes for the reviewer

> Thor is a player for the user's own live TV playlist. It contains no channels, and has no list of providers, links to any or way to buy one.
>
> TO TRY IT: On the first screen, put this address in the Server box and leave the other two empty:
> https://github.com/KadenFreezie/Thor/releases/download/demo/thor.m3u
> It has a few channels of films by Blender Studio under Creative Commons, and a TV guide. No account is needed.
> You can also scan the code on that screen and paste the address on a phone on the same network.
>
> SCORES: Schedules and scores come from TheSportsDB under a paid plan that allows use in App Store apps. Proof is attached. We show no team or league logos.
>
> CONNECTIONS WITHOUT ENCRYPTION: Thor allows them because users enter the address of their own TV server, and many of those only offer HTTP. Our own server uses HTTPS.
>
> LOCAL NETWORK: Some users have a TV server at home. Setup from a phone also runs over the local network, only while its code is on screen.
>
> OPEN SOURCE: Playback uses VLCKit (LGPL 2.1) and AetherEngine (LGPL 3 with an app store exception). Texts and source are listed under Settings, About, Licenses.

Attach: TheSportsDB's terms as a PDF, and the receipt.

If Apple asks who provides channels to Thor's users, or whether you have anything to do with one, answer truthfully. Wrong answers to App Review cost the developer account.

## Pictures

3840 x 2160 or 1920 x 1080, up to ten. `docs/tv/` has some by the Pictures job. Make them again once the team badges are final, and leave out the leagues that go.
