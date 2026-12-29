import Foundation

/// How often the guide or the playlists are fetched again by themselves.
enum Refresh: String, Codable, CaseIterable, Sendable {
    case opening, fourHours, eightHours, halfDay, daily, never

    var name: String {
        switch self {
        case .opening: return "Every time Thor opens"
        case .fourHours: return "Every 4 hours"
        case .eightHours: return "Every 8 hours"
        case .halfDay: return "Every 12 hours"
        case .daily: return "Every day"
        case .never: return "Only by hand"
        }
    }

    private var hours: Double? {
        switch self {
        case .opening, .never: return nil
        case .fourHours: return 4
        case .eightHours: return 8
        case .halfDay: return 12
        case .daily: return 24
        }
    }

    /// Whether something from `last` is too old. `opened` is when Thor last came on screen.
    func isDue(_ last: Date?, opened: Date, now: Date = Date()) -> Bool {
        // Nothing there at all is fetched whatever is set.
        guard let last else { return true }
        let age = now.timeIntervalSince(last)
        // From the future: the clock was wrong then, or is now.
        if age < -600 { return self != .never }
        switch self {
        case .never: return false
        // Going out and straight back in doesn't count, and a Thor that stays open for days still gets something new.
        case .opening: return last.addingTimeInterval(600) < opened || age >= 86_400
        default: return age >= (hours ?? 24) * 3600
        }
    }

    /// Whether to leave a provider alone that was asked a short while ago. Coming back to Thor shortens the wait.
    static func isResting(_ tried: Date?, opened: Date, now: Date = Date()) -> Bool {
        guard let tried, tried <= now else { return false }
        return now.timeIntervalSince(tried) < (opened > tried ? 600 : 3600)
    }
}

/// How much of the guide is kept, in hours before and after now.
struct GuideSpan: Equatable, Sendable {
    var past: Int
    var ahead: Int

    static let pasts = [0, 12, 24, 48, 72]
    static let aheads = [12, 24, 36, 48, 72]

    /// "None", "½ day", "1 day", "1½ days".
    static func name(_ hours: Int) -> String {
        guard hours > 0 else { return "None" }
        let whole = hours / 24, half = hours % 24 >= 12
        return (whole == 0 ? "½" : "\(whole)" + (half ? "½" : "")) + (hours <= 24 ? " day" : " days")
    }

    /// What to read from a guide file. The past always has a little, for what is still on. The other end has room for the time until it is read again.
    func window(_ now: Date) -> ClosedRange<Date> {
        now.addingTimeInterval(Double(-max(2, past)) * 3600)...now.addingTimeInterval(Double(ahead + 5) * 3600)
    }
}
