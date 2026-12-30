#if os(tvOS)
import TVVLCKit
#else
import MobileVLCKit
#endif

extension VLCMedia {
    /// What Settings says about languages and the connection. VLC takes these only before a channel starts.
    func follow(_ preferences: Preferences) {
        let player = preferences.player
        if let codes = player.language.codes { addOption(":audio-language=\(codes)") }
        // Told a language, VLC switches subtitles on by itself.
        if preferences.captions, let codes = player.textLanguage.codes ?? player.language.codes { addOption(":sub-language=\(codes)") }
        if player.pieces.height > 0 { addOption(":adaptive-maxheight=\(player.pieces.height)") }
        if !preferences.agent.isEmpty { addOption(":http-user-agent=\(Agent.current)") }
    }
}
