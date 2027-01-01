# App Store listing

Everything App Store Connect asks for, ready to paste. Nothing here is part of the app.

TestFlight comes first and needs much less: "Uploading", then "TestFlight".

## Before the App Store, not before TestFlight

- [x] ESPN and theScore are out of the app
- [ ] The scores server has a paid key and answers through its tunnel
- [x] The Discord invite is in `Community`, or stays empty, which hides the page in Apple's builds
- [ ] The steps in `GOING_PRIVATE.md` are done, and the addresses below lead to the public repository
- [ ] The App Group `group.com.kadenfreezie.thor` is on for both app IDs, and the home screen row shows in TestFlight
- [ ] The demo playlist plays on a real Apple TV
- [ ] Pause and rewind, HDR, and backup and restore were tried on a real Apple TV
- [ ] The privacy policy names a contact that isn't public

## Uploading

`.github/workflows/apple.yml` takes a published version of the Apple TV app, or of the iPhone and iPad app, takes the GPL part out of VLC, signs it and uploads it to TestFlight.
It has no Mac or certificate to look after: Apple holds the certificate, and the key below lets the workflow use it.

Once, after the developer account is active:

1. On developer.apple.com, under Identifiers, add the App Group `group.com.kadenfreezie.thor`.
2. Add the App IDs `com.kadenfreezie.thor` and `com.kadenfreezie.thor.homerow`, and switch on that App Group for both.
   The first one can't be changed anymore after the first upload.
3. In App Store Connect, add a new app for tvOS with `com.kadenfreezie.thor`. On its page, add the platform iOS too:
   the iPhone and iPad app goes under the same ID.
4. In App Store Connect, under Users and Access > Integrations, make a team key with the role Admin. A lower role can't sign.
   Its file can be downloaded only once.
5. Here on GitHub, under Settings > Secrets and variables > Actions > Secrets, add `ASC_KEY_ID`, `ASC_ISSUER_ID`,
   `ASC_KEY` (everything in the .p8 file) and `APPLE_TEAM_ID`. They never go in a file or a chat.

Until the secrets are there the upload stops at its first step and says which one is missing.

Every push to `dev` that Build publishes (a `v4.0.<number>` pre-release) is then uploaded to TestFlight by itself, for the Apple TV.
The iPhone and iPad app, or an older Apple TV version, is still started by hand: Actions > Apple > Run workflow, branch `dev`, and the version you tried on the TV.
Take 4.0.108 or newer: older ones lack the sample games, or the privacy files Apple wants for the video players.

For iPhone and iPad, choose that under "Which app". The version is the number of a `phone-<number>` release, or empty for the newest.
The texts and the checklist below were written for the Apple TV.

## TestFlight

**Yourself and up to 100 people in your App Store Connect team** can install it as soon as Apple has processed the upload, without a review:
TestFlight > Internal Testing > add a group. Start with only yourself and go through the checklist.

**Everyone else** needs the texts below and Apple's short review of the first build. The repository has to be public or
`GOING_PRIVATE.md` done, because the demo playlist and the privacy policy are read from there.

**Beta app description**

> Thor is a live TV and sports player for Apple TV. It plays your own Xtream login or M3U playlist, with a fast guide, live scores and up to four channels at once. It comes with no channels. To look around without a playlist, type demo in the Server box.

**Feedback email:** an address that isn't public elsewhere. On an Apple TV testers can't send feedback from TestFlight itself, so this is how they reach you.

**Privacy policy:** the address under "Names"

**What to test**

> Sign in with your own playlist, or type demo in the Server box and leave the rest empty.
>
> - Change channels in the guide, open one full screen and go back
> - Pause a live channel, then swipe back on the remote (not with the demo)
> - Open Sports, press Teams and follow a few (with the demo, all games there are made up)
> - Add Thor to the top row of the home screen and highlight it: your favorite channels should show above
>
> If something goes wrong, open Settings > Profiles and Help > Report a problem, scan the code and send the log along. It holds no logins or addresses.

**Beta app review:** your name, phone number and email. Sign-in required: no. If it insists on a login, enter demo as the username and as the password: Thor takes that too. For the notes, use "Notes for the reviewer" below.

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

YOUR OWN MOVIES
Have a Jellyfin server? Sign in, and its movies and shows are in Thor, with your place in each of them.

KEEP TRACK
Connect Trakt or Simkl, and the movies and episodes you watch are added to your profile there.

No account needed, no ads and no tracking. An optional Thor account keeps your Apple TVs the same.

Schedules and scores by TheSportsDB. Team names belong to their owners. Thor isn't connected to any league, team or TV provider, or to the Jellyfin project. Thor uses Trakt but is not endorsed or certified by Trakt.

## App privacy

**Do you or your third-party partners collect data from this app?** Yes, and only this. Product Interaction is there because of the Trakt and Simkl numbers in `project.yml`, User ID because of sync's optional account:

| Data | Used for | Linked to the user | Tracking |
|---|---|---|---|
| Usage Data > Product Interaction | App Functionality | Yes | No |
| Identifiers > User ID (the optional account's username) | App Functionality | Yes | No |

Apple means by "collect" that data is sent off the device and kept for longer than it takes to answer. Thor's maker keeps nothing: the scores server logs no viewers. A Jellyfin server belongs to the viewer, so what it hears stays with them. Trakt and Simkl do keep what a viewer has Thor send them, and Apple counts video views as Product Interaction. Its rules don't say outright whether a service the viewer signs in to counts, so this is the careful answer. `Resources/PrivacyInfo.xcprivacy` says the same. Look at this again whenever Thor starts talking to something new.

## The Movie Database and TheIntroDB

Thor is to earn money. What each service says about that, read on 2026-12-29:

| Service | Apps that earn money |
|---|---|
| [TheSportsDB](https://www.thesportsdb.com/docs_terms_of_use.php) | Allowed with any paid plan, which an app in a store needs anyway |
| [Trakt](https://developer.trakt.tv/docs/api-use-policy) | Allowed, without asking |
| [Simkl](https://api.simkl.org/api-rules.md) | Allowed up to $150 a month, then it needs a license |
| [TheIntroDB](https://theintrodb.org/docs/api-terms) | Needs a written agreement: a flat fee per app, nothing owed before launch. Never part of a paid feature |
| [TMDB](https://www.themoviedb.org/api-terms-of-use) | Needs a written agreement |
| [TVmaze](https://www.tvmaze.com/api) | Allowed, with credit and share-alike (CC BY-SA). Used for missing episode and cast pictures. Who owns a picture is not settled by that |

**TMDB** isn't used. The code is there, but does nothing without a `TMDB_KEY`, and that stays unset until there is an agreement. A Jellyfin server looks titles up itself.

**TheIntroDB** says when intros and credits are, for episodes whose server or file doesn't. Before Thor costs anything: get that agreement, or take it out.

Not used on purpose: Stremio's own server (Cinemeta), which has no terms that allow other apps to use it.

Cast pictures come from Trakt, and from TVmaze where Trakt has none. Trakt asks apps to keep the pictures on the device, which Thor does. Its pictures of people come from TMDB.

Lists on Home and Discover come from Trakt's public lists, which its policy allows in paid apps and without signing in, and from links the viewer adds. Thor comes with no such link, names none, and asks one only for lists of titles, never for streams. What plays comes from the viewer's own playlist or server.

## Jellyfin

Thor is a client for the viewer's own Jellyfin server, like other Jellyfin apps in the App Store. It uses the server's public API and none of Jellyfin's code, comes with no server and suggests none. In every text about Thor:

- Call it "works with your own Jellyfin server". Jellyfin's logo isn't used, and Thor isn't made by or connected to the Jellyfin project.
- Name no particular server, add-on or source of films.
- Take no store pictures with posters from a server.

Apple has to be able to try it. Jellyfin's own public demo server, https://demo.jellyfin.org/stable, works for that: user `demo`, no password. It belongs to the Jellyfin project and starts over from time to time, so check that it answers on the day of the upload.

## Trakt and Simkl

Thor needs a public number (client ID) at each. Neither gives an app like this a secret, and none may ever go in here.
Without its number a service isn't shown, so Apple never sees a page that doesn't work.

1. Trakt: connect GitHub on https://app.trakt.tv/settings/apps/api and create an app called Thor, with `https://github.com/KadenFreezie/Thor` as the redirect URI. It starts as a Development app, for you and 16 people you invite.
2. Simkl: create an app on https://simkl.com/settings/developer/ with the type "TV, devices & command line". The type can't be changed later.
3. Put both client IDs in `project.yml` as `TRAKT_ID` and `SIMKL_ID`. Done, with the Development one for Trakt.
4. Before the App Store, and before TestFlight for more than those 16: choose **Request Production access** at Trakt. It asks for the privacy policy and a page with the line about Trakt, which `docs/GUIDE.md` has. The Production app has a client ID of its own, which replaces the first one. Everyone connects again once.
5. When Thor is live, ask Simkl to verify the app.

Trakt deletes an app that nobody used for 30 days. Simkl is free until Thor earns $150 a month. Trakt doesn't allow apps that promote piracy, so keep it that way in every text about Thor.

## Age rating

Answer No to every question about content: Thor has none of its own. No to social media, messaging, user-generated content, gambling, loot boxes and advertising. Yes to parental controls: a kids profile with a PIN.

Then set the higher rating **16+** yourself. A playlist can hold anything, much as a web browser can, and that is what Apple gives browsers.

## Encryption

The build answers "no non-exempt encryption" (`ITSAppUsesNonExemptEncryption` in `project.yml`), so App Store Connect doesn't ask.

What that rests on: Thor's own connections use the encryption in tvOS, and so do VLC's. VLC also has open-source
encryption libraries inside (libgcrypt, and parts of mbedTLS). Thor offers no encryption of its own, and playing video is all it is for.
The answer is given in your name, so read Apple's "Complying with Encryption Export Regulations" once before the first upload.

## Content rights

**Does your app contain, show, or access third-party content?** Yes. **Do you have the rights?** Answer this one for the scores and schedules, with TheSportsDB's terms and the receipt at hand. The playlist is the user's own.

## Notes for the reviewer

> Thor is a player for the user's own live TV playlist. It contains no channels, and has no list of providers, links to any or way to buy one.
>
> TO TRY IT: On the first screen, type demo in the Server box and choose Sign in. Username and password can stay empty. The screen says so too.
> No account is needed. It adds a few channels of films by Blender Studio under Creative Commons, a TV guide, and sample games in Sports.
> The sample games have made-up teams and scores, and the app says so on Home, in Sports and on each game's page. Their channels play films.
> The same list by its full address: https://github.com/KadenFreezie/Thor/releases/download/demo/thor.m3u
> Pausing and rewinding live TV needs a provider that sends plain MPEG-TS, which these free channels don't.
>
> ACCOUNT: Optional, under Settings, Profiles and Help, Create a Thor account. It keeps a user's own settings and favorites the same on their Apple TVs, and Thor works in full without it. To try it, scan the QR code there with a phone and choose Create an account, with any name and a password of 8 characters. Delete my account and synced data, in the same place, removes it and its data from our server at once.
>
> SCORES: With a real playlist, schedules and scores come from TheSportsDB under a paid plan that allows use in App Store apps. Proof is attached. We show no team or league logos.
>
> CONNECTIONS WITHOUT ENCRYPTION: Thor allows them because users enter the address of their own TV server, and many of those only offer HTTP. Our own server uses HTTPS.
>
> TRAKT AND SIMKL: Optional, under Settings, Movies and TV. The user signs in on the service's own page with a phone, and can disconnect in the same place. Thor then adds the movies and episodes they play to their own profile there. Nothing in Thor needs it. The keys are stored only on the Apple TV.
>
> JELLYFIN: Optional, under Settings, Movies and TV. It signs in to the user's own Jellyfin media server and shows the movies and shows on it. Thor contains no server and suggests none. To try it, use the Jellyfin project's public demo: address https://demo.jellyfin.org/stable, name demo, no password. Signing out is in the same place.
>
> LOCAL NETWORK: Some users have a TV server or a Jellyfin server at home. Setup from a phone also runs over the local network, only while its code is on screen.
>
> OPEN SOURCE: Playback uses VLCKit (LGPL 2.1) and AetherEngine (LGPL 3 with an app store exception). Texts and source are listed under Settings, About, Licenses.

Attach: TheSportsDB's terms as a PDF, and the receipt.

If Apple asks who provides channels to Thor's users, or whether you have anything to do with one, answer truthfully. Wrong answers to App Review cost the developer account.

## Pictures

3840 x 2160 or 1920 x 1080, up to ten. `docs/tv/` has some by the Pictures job. Make them again once the team badges are final, and leave out the leagues that go.
