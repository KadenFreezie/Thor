import Foundation

struct ResumePoint: Codable, Identifiable, Hashable {
    let item: Playable
    var seconds: Int
    var duration: Int
    var id: String { item.id }
    var fraction: Double { duration > 0 ? min(1, Double(seconds) / Double(duration)) : 0 }
}

/// Favourites, recent channels and resume points. Kept small on purpose:
/// tvOS limits how much an app may keep permanently.
struct Library: Codable, Equatable {
    private(set) var favourites: [Playable] = []
    private(set) var recentChannels: [Playable] = []
    private(set) var resume: [ResumePoint] = []
    /// Hidden categories, as "live|12": the same number means different things for channels and movies.
    private(set) var hiddenGroups: Set<String> = []
    private(set) var hiddenChannels: [Playable] = []

    init() {}

    init(from decoder: Decoder) throws {
        // Each part on its own, so one from an older version never costs the rest.
        let c = try decoder.container(keyedBy: CodingKeys.self)
        favourites = (try? c.decode([Playable].self, forKey: .favourites)) ?? []
        recentChannels = (try? c.decode([Playable].self, forKey: .recentChannels)) ?? []
        resume = (try? c.decode([ResumePoint].self, forKey: .resume)) ?? []
        hiddenGroups = (try? c.decode(Set<String>.self, forKey: .hiddenGroups)) ?? []
        hiddenChannels = (try? c.decode([Playable].self, forKey: .hiddenChannels)) ?? []
    }

    static func groupKey(_ section: Catalogue, _ id: String) -> String { "\(section.rawValue)|\(id)" }

    func isHidden(_ section: Catalogue, group: String?) -> Bool {
        group.map { hiddenGroups.contains(Self.groupKey(section, $0)) } ?? false
    }

    func isHidden(channel: Playable) -> Bool { hiddenChannels.contains { $0.id == channel.id } }

    mutating func setHidden(_ hidden: Bool, _ section: Catalogue, groups: [String]) {
        let keys = groups.map { Self.groupKey(section, $0) }
        if hidden { hiddenGroups.formUnion(keys) } else { hiddenGroups.subtract(keys) }
    }

    mutating func setHidden(_ hidden: Bool, channel: Playable) {
        hiddenChannels.removeAll { $0.id == channel.id }
        if hidden { hiddenChannels = Array((hiddenChannels + [channel]).suffix(400)) }
    }

    func isFavourite(_ item: Playable) -> Bool { favourites.contains { $0.id == item.id } }

    mutating func toggleFavourite(_ item: Playable) {
        if isFavourite(item) {
            favourites.removeAll { $0.id == item.id }
        } else {
            favourites = Array((favourites + [item]).suffix(300))
        }
    }

    mutating func watched(channel: Playable) {
        guard channel.isLive else { return }
        recentChannels.removeAll { $0.id == channel.id }
        recentChannels = Array(([channel] + recentChannels).prefix(20))
    }

    /// Keeps a resume point between the first minute and the last 5%; otherwise clears it.
    mutating func progress(_ item: Playable, seconds: Int, duration: Int) {
        guard !item.isLive, duration > 0 else { return }
        resume.removeAll { $0.id == item.id }
        guard seconds >= 60, Double(seconds) < Double(duration) * 0.95 else { return }
        resume = Array(([ResumePoint(item: item, seconds: seconds, duration: duration)] + resume).prefix(40))
    }

    mutating func forget(_ item: Playable) { resume.removeAll { $0.id == item.id } }

    func resumeSeconds(_ item: Playable) -> Int? { resume.first { $0.id == item.id }?.seconds }
}

enum Clock {
    static func text(_ seconds: Int) -> String {
        let s = max(0, seconds)
        let tail = String(format: "%02d:%02d", s / 60 % 60, s % 60)
        return s >= 3600 ? "\(s / 3600):\(tail)" : tail
    }
}

/// Wait before reconnecting a dropped live channel: quick at first, then every 8 seconds.
enum Reconnect {
    static let maxAttempts = 8
    static func delay(attempt: Int) -> Double { min(8, pow(2, Double(max(0, attempt - 1)))) }
}
