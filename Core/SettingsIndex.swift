import Foundation

/// Every setting by name, and other words people use for it, for the search in Settings.
enum SettingsIndex {
    struct Entry: Identifiable, Equatable {
        let title: String
        /// The section's name in the app's code, and what the viewer calls it.
        let section: String
        let place: String
        /// The row to highlight there, if it isn't called the same.
        let row: String?
        fileprivate let named: [String]
        fileprivate let all: [String]
        var id: String { section + "|" + title }
        var target: String { row ?? title }

        fileprivate init(_ title: String, _ section: String, _ place: String, _ also: String = "", row: String? = nil) {
            self.title = title
            self.section = section
            self.place = place
            self.row = row
            named = SettingsIndex.words(title)
            all = named + SettingsIndex.words(place + " " + also)
        }
    }

    static let all: [Entry] = [
        Entry("Pause and rewind live TV", "player", "Player", "record dvr timeshift buffer back"),
        Entry("Ask before leaving a pause", "player", "Player", "back exit confirm paused"),
        Entry("Start over and past shows", "player", "Player", "catch-up catchup archive replay timeshift restart beginning"),
        Entry("Controls stay up for", "player", "Player", "hide seconds time buttons bar overlay"),
        Entry("Leaving a channel goes to", "player", "Player", "back exit guide page"),
        Entry("Stop when nobody presses anything", "player", "Player", "sleep timer idle hours asleep off"),
        Entry("Engine for live channels", "connection", "Player", "vlc aether aetherengine atmos playback"),
        Entry("Engine for movies and episodes", "connection", "Player", "vlc aether aetherengine truehd dts surround hdr playback films shows series"),
        Entry("Buffer", "connection", "Player", "buffering loading stutter slow internet lag"),
        Entry("Reconnect", "connection", "Player", "stream fails freeze frozen retry seconds failover"),
        Entry("Live stream format", "connection", "Player", "hls ts mpeg m3u8"),
        Entry("HLS quality", "connection", "Player", "resolution data saver 720p 1080p size limit"),
        Entry("User-Agent", "connection", "Player", "provider blocked browser app name"),
        Entry("Clear failovers", "connection", "Player", "vlc aetherengine fallback forget reset"),

        Entry("Your recordings", "recordings", "TV Guide", "recorded shows play delete planned dvr record", row: "Space left"),
        Entry("Start early", "recordings", "TV Guide", "record minutes before padding"),
        Entry("End late", "recordings", "TV Guide", "record minutes after overtime padding"),
        Entry("Delete old recordings", "recordings", "TV Guide", "record days clean remove space automatic"),

        Entry("Aspect ratio", "media", "Picture and Sound", "shape fill stretch zoom black bars 4:3 16:9"),
        Entry("Smooth motion", "media", "Picture and Sound", "deinterlace deinterlacing interlaced 1080i 50 60 frames sports"),
        Entry("Upscaling", "media", "Picture and Sound", "upscale sharper sharpness sd 720p 4k super resolution"),
        Entry("Home theater", "media", "Picture and Sound", "receiver soundbar avr atmos surround earc"),
        Entry("Lossless surround", "theater", "Picture and Sound", "truehd dts-hd master audio dts:x atmos pcm 7.1 receiver earc"),
        Entry("Atmos speakers", "theater", "Picture and Sound", "truehd dts:x height overhead ceiling 5.1.4 7.1.4 object audio"),
        Entry("Pass-through", "theater", "Picture and Sound", "passthrough bitstream receiver avr soundbar direct dolby digital dts-hd"),
        Entry("Full Dolby Vision layer", "theater", "Picture and Sound", "fel profile 7 enhancement layer blu-ray remux rip"),
        Entry("Match the frame rate", "media", "Picture and Sound", "fps hz refresh judder stutter smooth motion"),
        Entry("True HDR and Dolby Vision", "media", "Picture and Sound", "hdr10 hlg dynamic range colors"),
        Entry("Look", "colors", "Picture and Sound", "vivid cinema bright mode colors"),
        Entry("Brightness", "colors", "Picture and Sound", "darker lighter"),
        Entry("Contrast", "colors", "Picture and Sound", "black white"),
        Entry("Color", "colors", "Picture and Sound", "colour saturation"),
        Entry("Reset picture", "colors", "Picture and Sound", "default undo brightness contrast color"),
        Entry("Preferred audio language", "media", "Picture and Sound", "default sound track english spanish dub"),
        Entry("Surround by default", "media", "Picture and Sound", "5.1 dolby digital audio channels speakers"),
        Entry("Clearer voices", "media", "Picture and Sound", "dialogue speech audio loud understand"),
        Entry("Volume leveling", "media", "Picture and Sound", "levelling normalize loudness night mode audio quiet"),
        Entry("Volume boost", "media", "Picture and Sound", "louder audio quiet"),
        Entry("Tone", "media", "Picture and Sound", "bass equalizer audio"),
        Entry("Audio delay", "theater", "Picture and Sound", "lip sync audio video later earlier soundbar receiver"),
        Entry("Subtitles by default", "media", "Picture and Sound", "captions cc closed text on automatic"),
        Entry("Preferred subtitle language", "media", "Picture and Sound", "captions cc text default track"),
        Entry("Subtitle size", "media", "Picture and Sound", "captions cc text larger smaller font"),
        Entry("Subtitle style", "media", "Picture and Sound", "captions cc text white yellow bold color font"),
        Entry("Softer subtitles in HDR", "media", "Picture and Sound", "captions dim brightness too bright"),
        Entry("Read subtitles aloud", "media", "Picture and Sound", "voice over narrator lector speak captions"),
        Entry("OpenSubtitles key", "media", "Picture and Sound", "captions download search online find"),

        Entry("Order of the groups", "order", "TV Guide", "sort move rearrange reorder categories channels"),
        Entry("Hide groups and channels", "groups", "TV Guide", "remove show categories filter", row: "Show all"),
        Entry("One entry per channel", "guide", "TV Guide", "fold copies versions duplicates hd fhd"),
        Entry("Play channels as you highlight them", "guide", "TV Guide", "preview autoplay video picture epg"),
        Entry("Wait before a channel plays", "guide", "TV Guide", "channel switch delay preview autoplay seconds"),
        Entry("Sound for every channel", "guide", "TV Guide", "preview audio mute volume epg"),
        Entry("Sections in the guide", "sections", "Appearance", "groups categories switcher list open left column unfold slide logos drop", row: SectionStyle.unfold.name),
        Entry("Compact guide", "look", "Appearance", "epg rows smaller size more channels"),
        Entry("Past shows", "guide", "TV Guide", "epg days back history earlier programmes programs"),
        Entry("Upcoming shows", "guide", "TV Guide", "epg days ahead future later programmes programs"),
        Entry("Time offset", "guide", "TV Guide", "epg guide times off shift hours earlier later wrong zone correction"),
        Entry("Past shows time correction", "guide", "TV Guide", "catch-up catchup archive start over offset hours wrong"),
        Entry("Remind me", "guide", "TV Guide", "reminders notify notification alert minutes before"),
        Entry("Reminders change the channel", "guide", "TV Guide", "notification alert switch automatic by themselves autotune"),
        Entry("Test a game reminder", "reminders", "TV Guide", "notification alert try"),

        Entry("Hide all scores", "sports", "Sports", "spoilers eye results games off"),
        Entry("Live scores in the player", "sports", "Sports", "game overlay show hide"),
        Entry("Big plays on the timeline", "sports", "Sports", "scores goals touchdowns marks highlights"),
        Entry("Calendar layout", "look", "Appearance", "week days upcoming new episodes schedule"),
        Entry("Player menu", "look", "Appearance", "movie episode buttons side panel audio subtitles chapters episodes sources drawer tabs"),
        Entry("Leagues in Sports", "look", "Appearance", "columns tiles layout"),

        Entry("Accent color", "accent", "Appearance", "color colour theme highlight red blue green purple", row: "Fill"),
        Entry("Accent fill or outline", "accent", "Appearance", "color colour border theme highlight selection", row: "Fill"),
        Entry("Rainbow outline", "accent", "Appearance", "rgb border color colour highlight selection"),
        Entry("24-hour clock", "look", "Appearance", "time format military am pm hour"),
        Entry("Animations", "motion", "Appearance", "motion moving effects off"),
        Entry("Changing pages", "motion", "Appearance", "animation motion transition tabs menu slide zoom", row: PageMotion.follow.name),
        Entry("Moving the highlight", "motion", "Appearance", "animation motion cards selection focus glide lean light lift", row: HighlightMotion.lift.name),
        Entry("Moving icons", "motion", "Appearance", "animation motion heart bell loading lively quiet still draw fill coin turn light", row: IconMotion.still.name),
        Entry("Shield in the left menu", "menu", "Appearance", "logo icon name title sidebar picture half", row: ShieldLook.behind.name),
        Entry("Thor's name in the menu", "menu", "Appearance", "logo title word sidebar color colour white fill outline rainbow rgb", row: NameLook.white.row),
        Entry("How the left menu opens and closes", "menuMotion", "Appearance", "sidebar bar style animation drop slide pill strip icons hide", row: MenuStyle.drop.name),
        Entry("Pages in the left menu", "shown", "Menus and Home", "sidebar show hide sports favorites search movies series tv shows", row: "Sports"),
        Entry("Order of the left menu", "menuOrder", "Menus and Home", "sidebar pages sort reorder rearrange move top bottom", row: "Home"),
        Entry("Discover in the left menu", "shown", "Menus and Home", "sidebar page show hide browse genres", row: "Discover"),
        Entry("Recordings in the left menu", "shown", "Menus and Home", "sidebar page show hide recorded dvr", row: "Recordings"),
        Entry("Launch animation", "launch", "Appearance", "intro start opening splash"),
        Entry("Which launch animation", "launch", "Appearance", "intro start opening splash style choose", row: LaunchLook.behind.name),
        Entry("Launch sound", "launch", "Appearance", "intro audio start opening"),
        Entry("Games", "shown", "Menus and Home", "home page rows show sports"),
        Entry("Favorite channels", "shown", "Menus and Home", "home page rows show favourites"),
        Entry("Recent channels", "shown", "Menus and Home", "home page rows show history"),
        Entry("Recorded shows", "shown", "Menus and Home", "home page rows show recordings"),
        Entry("Order of the rows on Home", "homeRows", "Menus and Home", "home page sort reorder move channels favorites top bottom", row: "Continue watching"),
        Entry("Change every", "shown", "Menus and Home", "hero big picture seconds time automatic home discover slideshow"),
        Entry("Games in the big picture", "shown", "Menus and Home", "hero home sports show hide"),
        Entry("Artwork behind rows", "shown", "Menus and Home", "background backdrop hover movie poster home discover"),
        Entry("Apple TV home screen row", "home", "Menus and Home", "top shelf above apps channels", row: "Channels and games above your apps"),
        Entry("Search in", "search", "Menus and Home", "find live tv channels movies shows only everything default", row: "Everything"),
        Entry("Order of the search results", "search", "Menus and Home", "sort first live tv movies shows top", row: "First"),
        Entry("Start with", "shown", "Menus and Home", "first page home opens startup launch"),
        Entry("Open on the last channel", "shown", "Menus and Home", "startup resume autoplay start"),
        Entry("Always ask who's watching", "shown", "Menus and Home", "profiles account choose picker start"),

        Entry("Add another playlist", "lists", "Playlists", "xtream m3u login provider account server"),
        Entry("Remove a playlist", "playlist", "Playlists", "delete logout sign out login account provider", row: "Remove this playlist"),
        Entry("When the subscription ends", "playlist", "Playlists", "expires expiry status connections streams username", row: "Remove this playlist"),
        Entry("Use all playlists as one", "lists", "Playlists", "together combine several"),
        Entry("Default playlist", "lists", "Playlists", "first main start primary favorite"),
        Entry("Name a playlist", "playlist", "Playlists", "rename title label address hide", row: "Remove this playlist"),
        Entry("Update playlists", "lists", "Playlists", "automatic auto refresh reload channels lists m3u xtream hours interval"),
        Entry("Update TV guide", "lists", "Playlists", "epg automatic auto refresh reload schedule hours interval"),
        Entry("Update everything now", "lists", "Playlists", "refresh reload channels titles guide epg provider"),
        Entry("Extra guide link", "lists", "Playlists", "xmltv epg url source"),
        Entry("Storage", "storage", "Playlists", "cache delete clear space size logos", row: "Delete all of it"),

        Entry("Lists", "titles", "Movies and TV", "trending popular anime trakt watchlist catalogs rows home discover link manifest add"),
        Entry("Show movies", "shown", "Menus and Home", "films vod"),
        Entry("Show TV shows", "shown", "Menus and Home", "series vod"),
        Entry("Movies & TV layout", "layout", "Appearance", "movies series shelves filter bar side genre tiles style design", row: TitleLook.shelves.name),
        Entry("Order of the movie categories", "titles", "Movies and TV", "sort move rearrange reorder"),
        Entry("Order of the TV show categories", "titles", "Movies and TV", "series sort move rearrange reorder"),
        Entry("Ask before leaving a movie or show", "player", "Player", "back exit confirm stop watching player prompt question"),
        Entry("Show what's playing", "player", "Player", "badges format 4k hdr atmos resolution"),
        Entry("Play the next episode", "player", "Player", "autoplay automatic series binge credits up next"),
        Entry("Skip intros and recaps", "player", "Player", "intro recap opening credits introdb automatic button"),
        Entry("Jellyfin", "titles", "Movies and TV", "server own library login sign in media home nas films quick connect"),
        Entry("Auto play first source", "titles", "Movies and TV", "jellyfin sources versions streams pick select quality list ask choose"),
        Entry("Auto play previous source", "titles", "Movies and TV", "jellyfin sources versions streams last same remember resume"),
        Entry("Sources first", "titles", "Movies and TV", "quality 4k 1080p priority version"),
        Entry("Trakt and Simkl", "tracking", "Movies and TV", "scrobble scrobbling sync watched history track tracker tracking connect account", row: "Trakt"),

        Entry("Profiles", "people", "Profiles and Help", "people users accounts kids family pin photo picture gif avatar name"),
        Entry("Phone setup", "people", "Profiles and Help", "qr code scan iphone web"),
        Entry("Backup and restore", "people", "Profiles and Help", "save export import copy"),
        Entry("Thor account", "sync", "Profiles and Help", "create sync across devices syncing account username password log in sign in out delete cloud icloud code share several second apple tv same", row: "Make a sync code"),
        Entry("Tutorial", "help", "Profiles and Help", "walkthrough tour tips how to guide intro first start explain"),
        Entry("Report a problem", "log", "Profiles and Help", "bug crash issue support broken", row: "Refresh"),
        Entry("Test log", "log", "Profiles and Help", "logs debug clear delete", row: "Clear the log"),
        Entry("Community", "community", "Profiles and Help", "discord chat support join"),
        Entry("What's New", "news", "Profiles and Help", "update version changes release notes"),
        Entry("Version", "about", "Profiles and Help", "update number thor about"),
        Entry("Privacy", "privacy", "Profiles and Help", "policy data tracking legal"),
        Entry("Licenses", "licenses", "Profiles and Help", "legal open source software credits"),
    ]

    fileprivate static func words(_ text: String) -> [String] {
        GuideFile.plain(text.replacingOccurrences(of: "'", with: "").replacingOccurrences(of: "\u{2019}", with: "")).split { !$0.isLetter && !$0.isNumber }.map(String.init)
    }

    /// Everything that has a word starting with each of those asked for. Names that match come before other words that do.
    static func find(_ query: String) -> [Entry] {
        let asked = words(query)
        guard !asked.isEmpty else { return [] }
        func has(_ words: [String]) -> Bool { asked.allSatisfy { one in words.contains { $0.hasPrefix(one) } } }
        let first = all.filter { has($0.named) }
        return first + all.filter { !has($0.named) && has($0.all) }
    }
}
