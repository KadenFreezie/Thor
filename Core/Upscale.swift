import Foundation

extension PlayerSettings {
    /// How much the Apple TV does to a soft live channel before it fills the TV with it. The work itself is in
    /// Packages/AetherEngine, Video/PictureEnhancement.swift.
    enum Upscale: String, Codable, CaseIterable, Comparable {
        case off, light, balanced, strong

        var name: String { rawValue.capitalized }
        var note: String {
            switch self {
            case .off: return "As it is sent"
            case .light: return "A little cleaner and sharper"
            case .balanced: return "For grainy sports channels"
            case .strong: return "For the worst channels"
            }
        }

        /// The number the engine knows a level by.
        var step: Int { Self.allCases.firstIndex(of: self) ?? 0 }
        init(step: Int) { self = Self.allCases.indices.contains(step) ? Self.allCases[step] : .off }
        var lower: Self { Self(step: step - 1) }

        static func < (a: Self, b: Self) -> Bool { a.step < b.step }

        /// Why a picture is left as it is, in the player's own words. Nil where there is something to gain, or while nothing is known of it.
        /// `lines` is 0 until then. `atmos` is a channel whose Dolby Atmos would be lost.
        static func refusal(onAether: Bool, range: String?, width: Int, lines: Int, atmos: Bool = false) -> String? {
            guard onAether else { return "Only with AetherEngine" }
            if let range { return "Not for \(range), which is left as it is" }
            if width > 1920 || lines > 1080 { return "This channel is 4K already" }
            return atmos ? "Not here, it would cost the Dolby Atmos" : nil
        }

        /// What came of it, for the row in the player. `running` is the engine's own number, nil while it does nothing.
        /// `settled` means it had time enough to begin, and `restarts` that the channel has to be opened again for it.
        static func words(asked: Self, running: Int?, refusal: String?, settled: Bool, restarts: Bool = false) -> String {
            if let refusal { return refusal }
            guard asked != .off else { return restarts ? "Less grain. Starts the channel again, once" : "Less grain, sharper edges" }
            guard let running else { return settled ? "Can't be done on this channel" : "Starts in a moment" }
            let now = Self(step: running)
            guard now < asked else { return "On for every channel up to 1080p" }
            return now == .off ? "Only scaled up. The rest is too much work here" : "\(now.name) here. More is too much work"
        }
    }
}

extension Playable {
    /// Upscale is for live channels alone. Movies, episodes, recordings and shows from a provider's archive play as if it weren't there.
    var takesUpscale: Bool { kind == .live && past == nil && !isRecording }

    /// What Upscale is to do for this, whatever Settings says.
    func upscale(_ set: PlayerSettings.Upscale) -> PlayerSettings.Upscale { takesUpscale ? set : .off }
}

/// Notices that pictures keep being left out while a channel is upscaled. The engine watches the GPU by itself; this is for
/// everything else that has to keep up, such as the decoder. Three times five seconds in a row, as with VLC's deinterlacer.
struct UpscalePace {
    private var since: (at: Double, dropped: Int)?
    private var slips = 0

    /// True once it is time to do with less. `at` is any clock in seconds, `dropped` all pictures left out so far, `frames` how many
    /// there are a second.
    mutating func falls(at: Double, dropped: Int?, frames: Double?) -> Bool {
        guard let dropped, let frames, frames > 0 else { self = UpscalePace(); return false }
        // The first look, or the count began anew with another channel.
        guard let before = since, dropped >= before.dropped else { since = (at, dropped); slips = 0; return false }
        let gone = at - before.at
        guard gone >= 5 else { return false }
        since = (at, dropped)
        slips = Double(dropped - before.dropped) > max(10, gone * frames * 0.06) ? slips + 1 : 0
        guard slips >= 3 else { return false }
        slips = 0
        return true
    }
}
