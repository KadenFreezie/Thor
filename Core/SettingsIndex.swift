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
        Entry("Pause and rewind live TV", "playback", "Playback", "recording record dvr timeshift buffer back"),
        Entry("Big plays on the timeline", "playback", "Playback", "scores goals touchdowns marks highlights"),
        Entry("Ask before leaving a pause", "playback", "Playback", "back exit confirm paused"),
        Entry("Aspect ratio", "picture", "Playback", "shape fill stretch zoom black bars 4:3 16:9 picture"),
        Entry("Smooth motion", "picture", "Playback", "deinterlace deinterlacing interlaced 1080i 50 60 frames sports"),
        Entry("Upscaling", "picture", "Playback", "upscale sharper sharpness sd 720p 4k super resolution"),
        Entry("Look", "picture", "Playback", "vivid cinema bright picture mode colors"),
        Entry("Brightness", "picture", "Playback", "picture darker lighter"),
        Entry("Contrast", "picture", "Playback", "picture black white"),
        Entry("Color", "picture", "Playback", "colour saturation picture"),
        Entry("Reset picture", "picture", "Playback", "default undo brightness contrast color"),
        Entry("Match the frame rate", "picture", "Playback", "fps hz refresh judder stutter smooth motion"),
        Entry("True HDR and Dolby Vision", "picture", "Playback", "hdr10 hlg dynamic range picture colors"),
        Entry("Audio language", "sound", "Playback", "preferred sound track english spanish"),
        Entry("Surround by default", "sound", "Playback", "5.1 dolby digital audio sound channels speakers"),
        Entry("Clearer voices", "sound", "Playback", "dialogue speech audio loud understand"),
        Entry("Tone", "sound", "Playback", "bass equalizer audio sound"),
        Entry("Volume boost", "sound", "Playback", "louder audio sound quiet"),
        Entry("Volume leveling", "sound", "Playback", "levelling normalize loudness night mode audio sound quiet", row: PlayerSettings.Leveling.off.name),
        Entry("Audio delay", "sound", "Playback", "lip sync audio video later earlier soundbar receiver", row: "Sound earlier"),
        Entry("Subtitles", "subtitles", "Playback", "captions cc closed text", row: "Switch on by themselves"),
        Entry("Subtitle language", "subtitles", "Playback", "captions cc text"),
        Entry("Subtitle size", "subtitles", "Playback", "captions cc text larger smaller font"),
        Entry("Subtitle style", "subtitles", "Playback", "captions cc text white yellow bold color font"),
        Entry("Engine for live channels", "playback", "Playback", "player vlc aether aetherengine atmos", row: "AetherEngine"),
        Entry("Buffer", "connection", "Playback", "buffering loading stutter slow internet lag", row: Buffer.short.name),
        Entry("Live stream format", "connection", "Playback", "hls ts mpeg m3u8", row: "MPEG-TS"),
        Entry("HLS quality", "connection", "Playback", "resolution data saver 720p 1080p size limit"),
        Entry("Reconnect", "connection", "Playback", "stream fails freeze frozen retry seconds"),
        Entry("Clear failovers", "connection", "Playback", "vlc aetherengine fallback forget reset"),
        Entry("User-Agent", "connection", "Playback", "provider blocked browser app name", row: "Default"),

        Entry("Controls stay up for", "player", "Player", "hide seconds time buttons bar overlay", row: "3 seconds"),
        Entry("Leaving a channel goes to", "player", "Player", "back exit guide page", row: "The guide, at that channel"),
        Entry("Stop when nobody presses anything", "player", "Player", "sleep timer idle hours asleep off", row: "Never stop"),

        Entry("Play channels as you highlight them", "guide", "TV Guide", "preview autoplay video picture epg"),
        Entry("Wait before a channel plays", "guide", "TV Guide", "channel switch delay preview autoplay seconds"),
        Entry("Preview sound", "guide", "TV Guide", "audio mute volume epg", row: "Sound for every channel"),
        Entry("Update TV guide", "guide", "TV Guide", "epg automatic auto refresh reload schedule hours interval"),
        Entry("Update playlists", "guide", "TV Guide", "automatic auto refresh reload channels lists m3u xtream hours interval"),
        Entry("Update TV guide now", "guide", "TV Guide", "epg refresh reload schedule"),
        Entry("Time offset", "guide", "TV Guide", "epg guide times off shift hours earlier later wrong zone correction"),
        Entry("Past shows", "guide", "TV Guide", "epg days back history earlier programmes programs"),
        Entry("Upcoming shows", "guide", "TV Guide", "epg days ahead future later programmes programs"),
        Entry("Extra guide link", "guide", "TV Guide", "xmltv epg url source", row: "Update TV guide now"),
        Entry("Reminders change the channel", "guide", "TV Guide", "notification alert switch automatic by themselves autotune"),

        Entry("Hide all scores", "scores", "Live Scores", "spoilers eye sports results games off"),
        Entry("Live scores in the player", "scores", "Live Scores", "sports game overlay show hide", row: ScoresBar.off.title),
        Entry("When reminders come", "reminders", "Reminders", "notify notification alert minutes before", row: "When it starts"),
        Entry("Test a game reminder", "reminders", "Reminders", "notification alert try"),

        Entry("Order of the groups", "order", "Channels", "sort move rearrange reorder categories"),
        Entry("Hide groups and channels", "groups", "Channels", "remove show categories filter"),
        Entry("Show movies", "titles", "Movies and Series", "films vod"),
        Entry("Show series", "titles", "Movies and Series", "shows tv vod"),
        Entry("Trakt and Simkl", "tracking", "Movies and Series", "scrobble scrobbling sync watched history track tracker tracking connect account", row: "Trakt"),

        Entry("Always ask who's watching", "start", "Starting Up", "profiles account choose picker"),
        Entry("Open on the last channel", "start", "Starting Up", "startup resume autoplay"),
        Entry("Start with", "start", "Starting Up", "first page home opens startup launch", row: StartPage.home.name),

        Entry("Accent color", "accent", "Look and Feel", "color colour theme highlight red blue green purple", row: "Fill"),
        Entry("Accent fill or outline", "accent", "Look and Feel", "color colour border theme highlight selection", row: "Fill"),
        Entry("Rainbow outline", "accent", "Look and Feel", "rgb border color colour highlight selection"),
        Entry("Launch animation", "launch", "Look and Feel", "intro start opening splash"),
        Entry("Which launch animation", "launch", "Look and Feel", "intro start opening splash style choose", row: LaunchLook.behind.name),
        Entry("Launch sound", "launch", "Look and Feel", "intro audio start opening"),
        Entry("Shield in the left menu", "menu", "Look and Feel", "logo icon name title sidebar picture half", row: ShieldLook.behind.name),
        Entry("Thor's name in the menu", "menu", "Look and Feel", "logo title word sidebar color colour white fill outline rainbow rgb", row: NameLook.white.row),
        Entry("How the left menu opens and closes", "menu", "Look and Feel", "sidebar bar style animation drop slide pill strip icons hide", row: MenuStyle.drop.name),
        Entry("Pages in the left menu", "menu", "Look and Feel", "sidebar show hide sports favorites search movies series", row: "Sports"),
        Entry("Animations", "motion", "Look and Feel", "motion moving effects off"),
        Entry("Changing pages", "motion", "Look and Feel", "animation motion transition tabs menu slide zoom", row: PageMotion.follow.name),
        Entry("Moving the highlight", "motion", "Look and Feel", "animation motion cards selection focus glide lean light lift", row: HighlightMotion.lift.name),
        Entry("Moving icons", "motion", "Look and Feel", "animation motion heart bell shield loading hammer lively", row: IconMotion.still.name),
        Entry("Compact guide", "look", "Look and Feel", "epg rows smaller size more channels"),
        Entry("Leagues in Sports", "look", "Look and Feel", "columns tiles layout", row: LeagueLook.columns.name),

        Entry("What Home shows", "homePage", "Home Page", "games favorites favourites recent channels rows", row: "Games"),
        Entry("Apple TV home screen row", "home", "Home Page", "top shelf above apps channels", row: "Channels and games above your apps"),

        Entry("Profiles", "people", "Profiles and Phone", "people users accounts kids family pin photo picture gif avatar name"),
        Entry("Phone setup", "people", "Profiles and Phone", "qr code scan iphone web"),
        Entry("Backup and restore", "people", "Profiles and Phone", "save export import copy"),

        Entry("Reload channels and titles", "playlist", "Playlist", "refresh update xtream m3u provider"),
        Entry("Add another playlist", "playlist", "Playlist", "xtream m3u login provider account server"),
        Entry("Remove a playlist", "playlist", "Playlist", "delete logout sign out login account provider", row: "Remove this playlist"),
        Entry("When the subscription ends", "playlist", "Playlist", "expires expiry status connections streams username", row: "Reload channels and titles"),
        Entry("Storage", "storage", "Storage", "cache delete clear space size logos", row: "Delete all of it"),

        Entry("Community", "community", "Community", "discord chat help support join"),
        Entry("Report a problem", "log", "Help", "bug crash issue support broken", row: "Refresh"),
        Entry("Test log", "log", "Help", "logs debug clear delete", row: "Clear the log"),
        Entry("What's New", "news", "About", "update version changes release notes"),
        Entry("Version", "about", "About", "update number thor"),
        Entry("Privacy", "privacy", "About", "policy data tracking legal"),
        Entry("Licenses", "licenses", "About", "legal open source software credits"),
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
