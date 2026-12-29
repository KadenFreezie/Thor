import Foundation

/// How one page makes way for the next.
enum PageMotion: String, Codable, CaseIterable {
    case follow, parts, through, side
    var name: String {
        switch self {
        case .follow: return "Follows your direction"
        case .parts: return "One after another"
        case .through: return "Through"
        case .side: return "Sideways"
        }
    }
    var note: String {
        switch self {
        case .follow: return "From below going down the menu, from above going up"
        case .parts: return "The page builds itself up, piece by piece"
        case .through: return "The old page sinks back and the new one settles in front"
        case .side: return "The new page slides in from the right"
        }
    }
}

/// How the highlight gets from one card to the next.
enum HighlightMotion: String, Codable, CaseIterable {
    case lift, glide, lean, light, room
    var name: String {
        switch self {
        case .lift: return "Lift"
        case .glide: return "Glide"
        case .lean: return "Lean"
        case .light: return "Light"
        case .room: return "Make room"
        }
    }
    var note: String {
        switch self {
        case .lift: return "The card grows a little"
        case .glide: return "One line travels from card to card"
        case .lean: return "The card tips the way you're going"
        case .light: return "The others dim, and light runs over the card"
        case .room: return "Its neighbors step aside"
        }
    }
}

enum IconMotion: String, Codable, CaseIterable {
    case still, quiet, lively
    var name: String {
        switch self {
        case .still: return "Still"
        case .quiet: return "Quiet"
        case .lively: return "Lively"
        }
    }
    var note: String {
        switch self {
        case .still: return "Icons only change, and the shield fades while Thor loads"
        case .quiet: return "A small bounce, and the shield rocks while Thor loads"
        case .lively: return "Hearts beat, bells ring, and the shield turns while Thor loads"
        }
    }
}

/// Everything that moves in Thor, as picked in Settings.
struct Motion: Equatable {
    var page = PageMotion.follow
    var highlight = HighlightMotion.lift
    var icons = IconMotion.quiet
    /// Animations are off, or Reduce Motion is on.
    static let none = Motion(icons: .still)
}
