import Foundation

/// Someone who watches. Favorites, order, hidden groups and teams belong to a profile.
struct Profile: Codable, Identifiable, Equatable {
    let id: String
    var name: String
    /// Which of the app's colours stands behind the initial.
    var color = 0
    /// Sees only the groups that were picked for it.
    var kids = false
    /// A small square JPEG. Kept with the profile, because tvOS may clear an app's files at any time.
    var photo: Data?
    /// Seconds each picture of a moving photo stays up. The pictures themselves are in a file.
    var step: Double?
    /// Changes with every new photo.
    var stamp = 0

    init(id: String, name: String, color: Int = 0, kids: Bool = false) {
        self.id = id
        self.name = name
        self.color = color
        self.kids = kids
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        color = (try? c.decode(Int.self, forKey: .color)) ?? 0
        kids = (try? c.decode(Bool.self, forKey: .kids)) ?? false
        photo = try? c.decode(Data.self, forKey: .photo)
        step = try? c.decode(Double.self, forKey: .step)
        stamp = (try? c.decode(Int.self, forKey: .stamp)) ?? 0
    }
}

/// Everyone on this Apple TV. There is always at least one profile.
struct Household: Codable, Equatable {
    static let most = 6
    /// The profile that took over what the app had saved before there were profiles.
    static let first = "main"

    private(set) var profiles = [Profile(id: Household.first, name: "Main")]
    private(set) var activeID = Household.first
    /// Four digits that keep kids in their own profile. Nil when not in use.
    private(set) var pin: String?

    var active: Profile { profiles.first { $0.id == activeID } ?? profiles[0] }
    var isFull: Bool { profiles.count >= Self.most }

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let list = (try? c.decode([Profile].self, forKey: .profiles)) ?? []
        if !list.isEmpty { profiles = list }
        activeID = (try? c.decode(String.self, forKey: .activeID)) ?? profiles[0].id
        pin = try? c.decode(String.self, forKey: .pin)
    }

    /// From a backup: only what is sound is taken over, and the PIN on this Apple TV stays.
    init(restoring other: Household, over current: Household) {
        var seen = Set<String>()
        let sound = other.profiles.filter { p in
            // IDs end up in file names.
            !p.id.isEmpty && p.id.count < 64 && p.id.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }
                && !Self.tidy(p.name).isEmpty && seen.insert(p.id).inserted
        }.prefix(Self.most)
        profiles = sound.map { old in
            var p = old
            p.name = Self.tidy(p.name)
            if let photo = p.photo, photo.count > 300_000 { p.photo = nil; p.step = nil }
            if let step = p.step, !(step > 0.01 && step < 10) { p.step = nil }
            // A new number, so the picture on screen changes too.
            p.stamp = max(0, current.profiles.first { $0.id == p.id }?.stamp ?? 0) + 1
            return p
        }
        if profiles.isEmpty { profiles = current.profiles }
        if !profiles.contains(where: { !$0.kids }) { profiles[0].kids = false }
        activeID = profiles.contains { $0.id == other.activeID } ? other.activeID : profiles[0].id
        pin = current.pin
    }

    /// The profiles as another device has them. Who is watching here, the PIN and moving pictures stay.
    mutating func take(_ list: [Profile]) {
        var other = Household()
        other.profiles = list
        let sound = Household(restoring: other, over: self).profiles
        guard !list.isEmpty, !sound.isEmpty else { return }
        profiles = sound.map { new in
            var one = new
            let old = profiles.first { $0.id == new.id }
            let same = old?.photo == new.photo
            one.step = same ? old?.step : nil
            one.stamp = same ? old?.stamp ?? 0 : (old?.stamp ?? 0) + 1
            return one
        }
        if !profiles.contains(where: { $0.id == activeID }) { activeID = profiles.first { !$0.kids }?.id ?? profiles[0].id }
    }

    /// The default "Main" isn't needed once someone has made a profile of their own. Only if nobody used or changed it.
    /// `blank` says whether Main has nothing kept (favorites, history) on any playlist.
    @discardableResult
    mutating func dropUnusedMain(blank: () -> Bool) -> Bool {
        guard profiles.count > 1, activeID != Self.first,
              let main = profiles.first(where: { $0.id == Self.first }),
              main.name == "Main", main.photo == nil, !main.kids,
              profiles.contains(where: { $0.id != Self.first && !$0.kids }),
              blank() else { return false }
        profiles.removeAll { $0.id == Self.first }
        return true
    }

    mutating func activate(_ id: String) { if profiles.contains(where: { $0.id == id }) { activeID = id } }

    @discardableResult
    mutating func add(name: String, color: Int? = nil, kids: Bool = false, id: String = UUID().uuidString) -> Profile? {
        let name = Self.tidy(name)
        guard !isFull, !name.isEmpty else { return nil }
        let profile = Profile(id: id, name: name, color: color ?? profiles.count, kids: kids)
        profiles.append(profile)
        return profile
    }

    mutating func edit(_ id: String, _ change: (inout Profile) -> Void) {
        guard let i = profiles.firstIndex(where: { $0.id == id }) else { return }
        let old = profiles[i]
        change(&profiles[i])
        profiles[i].name = Self.tidy(profiles[i].name)
        if profiles[i].name.isEmpty { profiles[i].name = old.name }
        // Someone has to be able to reach the settings.
        if !profiles.contains(where: { !$0.kids }) { profiles[i].kids = false }
    }

    /// The last profile, and the last one that isn't for kids, stay.
    mutating func remove(_ id: String) -> Bool {
        let left = profiles.filter { $0.id != id }
        guard left.count < profiles.count, left.contains(where: { !$0.kids }) else { return false }
        profiles = left
        if activeID == id { activeID = left.first { !$0.kids }!.id }
        return true
    }

    /// Anything but four digits switches the PIN off.
    mutating func setPin(_ text: String?) {
        let digits = (text ?? "").filter { "0123456789".contains($0) }
        pin = digits.count == 4 && digits.count == text?.count ? digits : nil
    }

    static func tidy(_ name: String) -> String {
        String(name.split(whereSeparator: \.isWhitespace).joined(separator: " ").prefix(20))
    }

    /// Group names that are most likely meant for children: a starting point for a new kids profile.
    static func looksForKids(_ group: String) -> Bool {
        let words = GuideFile.plain(group).split { !$0.isLetter }.map(String.init)
        return words.contains { ["kids", "kid", "children", "childrens", "cartoon", "cartoons", "junior", "enfants", "infantil", "kinder", "disney", "nickelodeon"].contains($0) }
    }
}

/// Chooses which pictures of an animation to keep: evenly spaced in time, short, and few enough to hold in memory.
enum MovingPhoto {
    static func plan(delays: [Double], most: Int = 96, longest: Double = 8) -> (frames: [Int], step: Double) {
        // Browsers play very short delays at a tenth of a second, and animations are made with that in mind.
        let delays = delays.map { $0 < 0.011 ? 0.1 : min($0, 5) }
        let total = min(longest, delays.reduce(0, +))
        guard delays.count > 1, total > 0 else { return ([0], 0) }
        let count = max(2, min(most, Int((total / 0.05).rounded(.down))))
        let step = total / Double(count)
        var frames: [Int] = [], frame = 0, ends = delays[0]
        for i in 0..<count {
            let at = Double(i) * step
            while at >= ends - 1e-9, frame < delays.count - 1 { frame += 1; ends += delays[frame] }
            frames.append(frame)
        }
        return (frames, step)
    }
}
