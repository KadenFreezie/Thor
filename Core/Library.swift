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
    /// For a kids profile: the only categories it sees. A category the provider adds later stays out until it is picked.
    private(set) var allowedGroups: Set<String>?
    /// The user's own order: categories by page, and channels by category. Only the rearranged start is kept.
    private(set) var groupOrder: [String: [String]] = [:]
    private(set) var channelOrder: [String: [String]] = [:]
    private(set) var reminders: [Reminder] = []

    init() {}

    init(from decoder: Decoder) throws {
        // Each part on its own, so one from an older version never costs the rest.
        let c = try decoder.container(keyedBy: CodingKeys.self)
        favourites = (try? c.decode([Playable].self, forKey: .favourites)) ?? []
        recentChannels = (try? c.decode([Playable].self, forKey: .recentChannels)) ?? []
        resume = (try? c.decode([ResumePoint].self, forKey: .resume)) ?? []
        hiddenGroups = (try? c.decode(Set<String>.self, forKey: .hiddenGroups)) ?? []
        hiddenChannels = (try? c.decode([Playable].self, forKey: .hiddenChannels)) ?? []
        allowedGroups = try? c.decode(Set<String>.self, forKey: .allowedGroups)
        groupOrder = (try? c.decode([String: [String]].self, forKey: .groupOrder)) ?? [:]
        channelOrder = (try? c.decode([String: [String]].self, forKey: .channelOrder)) ?? [:]
        reminders = (try? c.decode([Reminder].self, forKey: .reminders)) ?? []
    }

    static func groupKey(_ section: Catalogue, _ id: String) -> String { "\(section.rawValue)|\(id)" }

    func isHidden(_ section: Catalogue, group: String?) -> Bool {
        if let allowedGroups { return !(group.map { allowedGroups.contains(Self.groupKey(section, $0)) } ?? false) }
        return group.map { hiddenGroups.contains(Self.groupKey(section, $0)) } ?? false
    }

    /// Whether lists that span categories need going through at all.
    var hidesGroups: Bool { allowedGroups != nil || !hiddenGroups.isEmpty }

    /// Nil lifts the limit.
    mutating func allowOnly(live groups: [String]?) { allowedGroups = groups.map { Set($0.map { Self.groupKey(.live, $0) }) } }

    func isHidden(channel: Playable) -> Bool { hiddenChannels.contains { $0.id == channel.id } }

    mutating func setHidden(_ hidden: Bool, _ section: Catalogue, groups: [String]) {
        let keys = groups.map { Self.groupKey(section, $0) }
        if allowedGroups != nil {
            if hidden { allowedGroups?.subtract(keys) } else { allowedGroups?.formUnion(keys) }
        } else if hidden { hiddenGroups.formUnion(keys) } else { hiddenGroups.subtract(keys) }
    }

    mutating func setHidden(_ hidden: Bool, channel: Playable) {
        hiddenChannels.removeAll { $0.id == channel.id }
        if hidden { hiddenChannels = Array((hiddenChannels + [channel]).suffix(400)) }
    }

    // MARK: Reminders

    func reminds(_ id: String) -> Bool { reminders.contains { $0.id == id } }

    mutating func toggle(_ reminder: Reminder) {
        if reminds(reminder.id) { dropReminder(reminder.id) } else {
            reminders = Array((reminders + [reminder]).sorted { $0.start < $1.start }.prefix(60))
        }
    }

    mutating func dropReminder(_ id: String) { reminders.removeAll { $0.id == id } }

    /// Takes out the next one that is due, along with those that are over.
    mutating func takeDue(at now: Date, early: Int) -> Reminder? {
        reminders.removeAll { $0.end <= now }
        guard let due = reminders.first(where: { $0.isDue(at: now, early: early) }) else { return nil }
        dropReminder(due.id)
        return due
    }

    // MARK: Order

    func arranged(_ section: Catalogue, _ groups: [Category]) -> [Category] {
        Self.arranged(groups, groupOrder[section.rawValue], \.id)
    }

    func arranged(channels: [Playable], in group: String) -> [Playable] {
        Self.arranged(channels, channelOrder[group], \.id)
    }

    /// `original` is the provider's order of the same categories.
    mutating func arrange(_ section: Catalogue, groups ids: [String], original: [String]) {
        groupOrder[section.rawValue] = Self.changed(ids, original)
    }

    mutating func arrange(channels ids: [String], in group: String, original: [String]) {
        channelOrder[group] = Self.changed(ids, original)
    }

    mutating func arrange(favouriteChannels ids: [String]) {
        var live = Self.arranged(favourites.filter(\.isLive), ids, \.id)[...]
        favourites = favourites.map { $0.isLive ? live.removeFirst() : $0 }
    }

    /// Arranged ones first, then everything else as it came, so new channels are never lost.
    private static func arranged<T>(_ list: [T], _ order: [String]?, _ id: (T) -> String) -> [T] {
        guard let order, !order.isEmpty else { return list }
        let place = Dictionary(order.enumerated().map { ($1, $0) }, uniquingKeysWith: { a, _ in a })
        let first = list.filter { place[id($0)] != nil }.sorted { place[id($0)]! < place[id($1)]! }
        return first + list.filter { place[id($0)] == nil }
    }

    /// Drops the end that is still in the provider's order. Nil when nothing was moved.
    private static func changed(_ ids: [String], _ original: [String]) -> [String]? {
        guard ids.count == original.count else { return ids }
        var end = ids.count
        while end > 0, ids[end - 1] == original[end - 1] { end -= 1 }
        return end == 0 ? nil : Array(ids[..<end])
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
