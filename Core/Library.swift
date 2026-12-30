import Foundation

struct ResumePoint: Codable, Identifiable, Hashable {
    let item: Playable
    var seconds: Int
    var duration: Int
    var id: String { item.id }
    var fraction: Double { duration > 0 ? min(1, Double(seconds) / Double(duration)) : 0 }
}

/// A name of the viewer's own, and the provider's one, for going back.
struct Renamed: Codable, Hashable {
    let name: String
    let was: String
}

/// Favourites, recent channels and resume points. Kept small on purpose:
/// tvOS limits how much an app may keep permanently.
struct Library: Codable, Equatable {
    private(set) var favourites: [Playable] = []
    private(set) var recentChannels: [Playable] = []
    private(set) var resume: [ResumePoint] = []
    /// Movies and shows that were finished, or of which an episode was. The latest come first.
    private(set) var watched: [String] = []
    /// Hidden categories, as "live|12": the same number means different things for channels and movies.
    private(set) var hiddenGroups: Set<String> = []
    private(set) var hiddenChannels: [Playable] = []
    /// Names given from the phone: groups by their key, as above, and channels by their ID.
    private(set) var groupNames: [String: Renamed] = [:]
    private(set) var channelNames: [String: Renamed] = [:]
    /// For a kids profile: the only categories it sees. A category the provider adds later stays out until it is picked.
    private(set) var allowedGroups: Set<String>?
    /// The user's own order: categories by page, and channels by category. Only the rearranged start is kept.
    private(set) var groupOrder: [String: [String]] = [:]
    private(set) var channelOrder: [String: [String]] = [:]
    private(set) var reminders: [Reminder] = []
    /// Guide channels chosen by hand, by channel.
    private(set) var guides: [String: String] = [:]
    /// Versions chosen by hand where copies of a channel are folded into one, and channels that never fold.
    private(set) var picks: [Playable] = []
    private(set) var splits: Set<String> = []
    /// Marks of the other playlists whose favourites have been taken in.
    private(set) var joined: Set<String> = []

    init() {}

    init(from decoder: Decoder) throws {
        // Each part on its own, and each entry too, so one that can't be read never costs the rest.
        let c = try decoder.container(keyedBy: CodingKeys.self)
        favourites = (try? c.decode(LossyList<Playable>.self, forKey: .favourites))?.items ?? []
        recentChannels = (try? c.decode(LossyList<Playable>.self, forKey: .recentChannels))?.items ?? []
        resume = (try? c.decode(LossyList<ResumePoint>.self, forKey: .resume))?.items ?? []
        watched = (try? c.decode([String].self, forKey: .watched)) ?? []
        hiddenGroups = (try? c.decode(Set<String>.self, forKey: .hiddenGroups)) ?? []
        hiddenChannels = (try? c.decode(LossyList<Playable>.self, forKey: .hiddenChannels))?.items ?? []
        groupNames = (try? c.decode([String: Renamed].self, forKey: .groupNames)) ?? [:]
        channelNames = (try? c.decode([String: Renamed].self, forKey: .channelNames)) ?? [:]
        allowedGroups = try? c.decode(Set<String>.self, forKey: .allowedGroups)
        groupOrder = (try? c.decode([String: [String]].self, forKey: .groupOrder)) ?? [:]
        channelOrder = (try? c.decode([String: [String]].self, forKey: .channelOrder)) ?? [:]
        reminders = (try? c.decode(LossyList<Reminder>.self, forKey: .reminders))?.items ?? []
        guides = (try? c.decode([String: String].self, forKey: .guides)) ?? [:]
        picks = (try? c.decode(LossyList<Playable>.self, forKey: .picks))?.items ?? []
        splits = (try? c.decode(Set<String>.self, forKey: .splits)) ?? []
        joined = (try? c.decode(Set<String>.self, forKey: .joined)) ?? []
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
        guard hidden else { return }
        // Only what the list of hidden channels needs: tvOS allows little to be kept.
        var slim = channel
        (slim.art, slim.guideID, slim.link, slim.catchup, slim.also) = (nil, nil, nil, nil, nil)
        hiddenChannels = Array((hiddenChannels + [slim]).suffix(Self.mostHidden))
    }

    static let mostHidden = 1500

    // MARK: Names

    /// An empty name, or the provider's own, goes back to the provider's.
    mutating func rename(_ section: Catalogue, group id: String, was: String, to name: String) {
        let key = Self.groupKey(section, id), was = groupNames[key]?.was ?? was
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        groupNames[key] = name.isEmpty || name == was ? nil : Renamed(name: name, was: was)
    }

    mutating func rename(channel: Playable, to name: String) {
        let id = channel.id, was = channelNames[id]?.was ?? channel.title
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        channelNames[id] = name.isEmpty || name == was ? nil : Renamed(name: name, was: was)
        // What was saved under it is called the same.
        let title = channelNames[id]?.name ?? was
        func fix(_ item: Playable) -> Playable {
            guard item.id == id else { return item }
            var copy = item
            copy.title = title
            return copy
        }
        favourites = favourites.map(fix)
        recentChannels = recentChannels.map(fix)
        picks = picks.map(fix)
        hiddenChannels = hiddenChannels.map(fix)
    }

    func name(_ section: Catalogue, _ group: Category) -> Category {
        groupNames[Self.groupKey(section, group.id)].map { Category(id: group.id, name: $0.name) } ?? group
    }

    /// A provider's list with the viewer's own names.
    func renamed(_ list: [Playable]) -> [Playable] {
        guard !channelNames.isEmpty else { return list }
        return list.map { item in
            guard let own = channelNames[item.id] else { return item }
            var copy = item
            copy.title = own.name
            return copy
        }
    }

    /// Hides and names from another login at the same provider, for a playlist that is new here.
    mutating func takeEdits(from other: Library) {
        hiddenGroups = other.hiddenGroups.filter { !$0.contains("~") }
        hiddenChannels = other.hiddenChannels.filter { $0.source == nil }
        groupNames = other.groupNames.filter { !$0.key.contains("~") }
        channelNames = other.channelNames.filter { !$0.key.contains("@") }
    }

    // MARK: Copies of a channel

    /// Nil goes back to the sharpest.
    mutating func pick(_ version: Playable?, among copies: [Playable]) {
        let ids = Set(copies.map(\.id))
        picks.removeAll { ids.contains($0.id) }
        if let version { picks = Array((picks + [version]).suffix(300)) }
    }

    mutating func split(_ copies: [Playable]) {
        pick(nil, among: copies)
        splits.formUnion(copies.map(\.id))
    }

    mutating func unsplit(_ copies: [Playable]) { splits.subtract(copies.map(\.id)) }

    // MARK: Guide

    /// Nil goes back to finding the guide automatically.
    mutating func setGuide(_ id: String?, for channel: Playable) { guides[channel.id] = id }

    // MARK: Several playlists

    /// Addresses in M3U lists change from time to time. Everything saved gets the ones from a list just read.
    var savedIDs: Set<String> {
        Set((favourites + recentChannels + picks + resume.map(\.item) + reminders.compactMap(\.channel)).map(\.id))
    }

    mutating func relink(from list: [Playable]) {
        // Only what was saved is looked for: this runs on the main thread, with lists of tens of thousands.
        let wanted = savedIDs
        guard !wanted.isEmpty else { return }
        var all: [String: Playable] = [:]
        for item in list { let id = item.id; if wanted.contains(id) { all[id] = item } }
        func fresh(_ item: Playable) -> Playable {
            guard let now = all[item.id], now.link != item.link || now.archive != item.archive || now.catchup != item.catchup else { return item }
            var copy = item
            copy.link = now.link
            copy.archive = now.archive
            copy.catchup = now.catchup
            return copy
        }
        favourites = favourites.map(fresh)
        recentChannels = recentChannels.map(fresh)
        picks = picks.map(fresh)
        resume = resume.map { ResumePoint(item: fresh($0.item), seconds: $0.seconds, duration: $0.duration) }
        reminders = reminders.map { var r = $0; r.channel = r.channel.map(fresh); return r }
    }

    /// For a backup: addresses in M3U lists can hold a login. They are looked up again by ID.
    func withoutLinks() -> Library {
        func bare(_ item: Playable) -> Playable { var copy = item; copy.link = nil; copy.catchup = nil; return copy }
        var copy = self
        copy.favourites = favourites.map(bare)
        copy.recentChannels = recentChannels.map(bare)
        copy.picks = picks.map(bare)
        copy.hiddenChannels = hiddenChannels.map(bare)
        copy.resume = resume.map { ResumePoint(item: bare($0.item), seconds: $0.seconds, duration: $0.duration) }
        copy.reminders = reminders.map { var r = $0; r.channel = r.channel.map(bare); return r }
        return copy
    }

    /// For other devices: nothing that only this one has, such as a recording.
    var forSync: Library {
        var copy = withoutLinks()
        copy.resume = resume.isEmpty ? [] : copy.resume.filter { !$0.item.isRecording && $0.item.past == nil }
        return copy
    }

    /// Every address that is known here, for things that came from another device without one.
    var linked: [Playable] { (favourites + recentChannels + picks + hiddenChannels + resume.map(\.item) + reminders.compactMap(\.channel)).filter { $0.link != nil || $0.archive != nil } }

    /// Recordings that were being watched here stay in the list.
    mutating func keepOwn(from old: Library) {
        let own = old.resume.filter { $0.item.isRecording }
        if !own.isEmpty { resume = Array((own + resume).prefix(40)) }
        if !old.linked.isEmpty { relink(from: old.linked) }
    }

    /// Takes in what was saved for another playlist, once, so that using both together loses nothing.
    mutating func absorb(_ other: Library, from mark: String) {
        guard joined.insert(mark).inserted else { return }
        func key(_ old: String) -> String {
            let parts = old.split(separator: "|", maxSplits: 1).map(String.init)
            return parts.count == 2 ? "\(parts[0])|\(Playlist.wrap(parts[1], mark))" : old
        }
        // What the other playlist had itself taken in stays with it.
        let own = other.favourites.filter { $0.source == nil }.map { $0.from(mark) }
        favourites = Array((favourites + own.filter { !isFavourite($0) }).suffix(300))
        resume = Array((resume + other.resume.filter { $0.item.source == nil }.map { ResumePoint(item: $0.item.from(mark), seconds: $0.seconds, duration: $0.duration) }).prefix(40))
        hiddenChannels = Array((hiddenChannels + other.hiddenChannels.filter { $0.source == nil }.map { $0.from(mark) }).suffix(Self.mostHidden))
        for (old, own) in other.groupNames where !old.contains("~") { groupNames[key(old)] = own }
        for (channel, own) in other.channelNames where !channel.contains("@") { channelNames["\(channel)@\(mark)"] = own }
        hiddenGroups.formUnion(other.hiddenGroups.filter { !$0.contains("~") }.map(key))
        picks = Array((picks + other.picks.filter { $0.source == nil }.map { $0.from(mark) }).suffix(300))
        splits.formUnion(other.splits.filter { !$0.contains("@") }.map { "\($0)@\(mark)" })
        for (channel, guide) in other.guides where !channel.contains("@") { guides["\(channel)@\(mark)"] = guide }
        if allowedGroups != nil, let theirs = other.allowedGroups { allowedGroups?.formUnion(theirs.filter { !$0.contains("~") }.map(key)) }
    }

    /// Forgets everything from a playlist that was removed.
    mutating func drop(_ mark: String) { keep { $0 == mark ? nil : .some($0) } }

    /// A playlist's login was changed, and with it its mark.
    mutating func remark(_ old: String, to new: String) { keep { $0 == old ? .some(new) : .some($0) } }

    /// The main playlist was removed and the one with this mark takes its place.
    mutating func promote(_ mark: String) { keep { $0 == nil ? nil : $0 == mark ? .some(nil) : .some($0) } }

    /// `rule` gets the mark of each thing and returns the one it should have from now on, or nothing at all to let it go.
    private mutating func keep(_ rule: (String?) -> String??) {
        func item(_ old: Playable) -> Playable? { rule(old.source).map { old.source == $0 ? old : old.from($0) } }
        func group(_ old: String) -> String? {
            let (mark, id) = Playlist.split(old)
            return rule(mark).map { Playlist.wrap(id, $0) }
        }
        func key(_ old: String) -> String? {
            let parts = old.split(separator: "|", maxSplits: 1).map(String.init)
            return parts.count == 2 ? group(parts[1]).map { "\(parts[0])|\($0)" } : old
        }
        func channel(_ old: String) -> String? {
            let parts = old.split(separator: "@", maxSplits: 1).map(String.init)
            return rule(parts.count == 2 ? parts[1] : nil).map { $0.map { "\(parts[0])@\($0)" } ?? parts[0] }
        }
        favourites = favourites.compactMap(item)
        recentChannels = recentChannels.compactMap(item)
        resume = resume.compactMap { point in item(point.item).map { ResumePoint(item: $0, seconds: point.seconds, duration: point.duration) } }
        hiddenChannels = hiddenChannels.compactMap(item)
        picks = picks.compactMap(item)
        splits = Set(splits.compactMap(channel))
        hiddenGroups = Set(hiddenGroups.compactMap(key))
        groupNames = Dictionary(groupNames.compactMap { old, own in key(old).map { ($0, own) } }) { a, _ in a }
        channelNames = Dictionary(channelNames.compactMap { old, own in channel(old).map { ($0, own) } }) { a, _ in a }
        allowedGroups = allowedGroups.map { Set($0.compactMap(key)) }
        groupOrder = groupOrder.mapValues { $0.compactMap(group) }
        channelOrder = Dictionary(channelOrder.compactMap { id, list in group(id).map { ($0, list.compactMap(channel)) } }) { a, _ in a }
        guides = Dictionary(guides.compactMap { id, guide in channel(id).map { ($0, guide) } }) { a, _ in a }
        reminders = reminders.compactMap { old in
            guard let own = old.channel else { return old }
            return item(own).map { $0.id == own.id ? old : old.moved(to: $0) }
        }
        joined = Set(joined.compactMap { rule($0).flatMap { $0 } })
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

    mutating func unwatched(channel: Playable) { recentChannels.removeAll { $0.id == channel.id } }

    /// Keeps a resume point between the first minute and the last 5%; otherwise clears it.
    mutating func progress(_ item: Playable, seconds: Int, duration: Int) {
        guard !item.isLive, duration > 0 else { return }
        // The next episode, waiting for its turn, stays even if it was only looked into.
        if seconds < 60, resume.contains(where: { $0.id == item.id && $0.seconds == 0 }) { return }
        resume.removeAll { $0.id == item.id }
        guard seconds >= 60, Double(seconds) < Double(duration) * 0.95 else { return }
        // A show stands there once: this episode takes the place of the one before.
        resume.removeAll { Self.watchedID($0.item) == Self.watchedID(item) }
        resume = Array(([ResumePoint(item: item, seconds: seconds, duration: duration)] + resume).prefix(40))
    }

    mutating func forget(_ item: Playable) { resume.removeAll { $0.id == item.id } }

    /// For a library that a server keeps: what it says takes the place of what is here. Nil leaves a part as it is.
    mutating func take(favourites: [Playable]? = nil, resume: [ResumePoint]? = nil) {
        if let favourites { self.favourites = favourites }
        if let resume { self.resume = resume }
    }

    /// Watched to the end. The next episode takes the place of this one.
    mutating func finish(_ item: Playable, next: Playable?) {
        guard !item.isLive, !item.isRecording, item.past == nil else { forget(item); return }
        let id = Self.watchedID(item)
        watched = Array(([id] + watched.filter { $0 != id }).prefix(600))
        forget(item)
        guard let next, !resume.contains(where: { $0.id == next.id }) else { return }
        resume.removeAll { Self.watchedID($0.item) == Self.watchedID(next) }
        resume = Array(([ResumePoint(item: next, seconds: 0, duration: 0)] + resume).prefix(40))
    }

    /// What it is called in a list of titles: a movie by itself, an episode by its show.
    static func watchedID(_ item: Playable) -> String {
        guard item.kind == .episode, let series = item.series else { return item.id }
        return "series-\(series)" + (item.source.map { "@\($0)" } ?? "")
    }

    /// Everything that was finished or started.
    var seen: Set<String> { Set(watched).union(resume.filter { $0.seconds > 0 }.map { Self.watchedID($0.item) }) }

    func resumeSeconds(_ item: Playable) -> Int? { resume.first { $0.id == item.id && $0.seconds > 0 }?.seconds }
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
