import Foundation

/// Any JSON, for comparing and joining what two devices have saved without knowing every part of it.
/// So a device with an older version keeps what a newer one added.
enum Json: Codable, Equatable {
    case null
    case flag(Bool)
    case number(Double)
    case text(String)
    case list([Json])
    case object([String: Json])

    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .null }
        else if let v = try? c.decode(Bool.self) { self = .flag(v) }
        else if let v = try? c.decode(Double.self) { self = .number(v) }
        else if let v = try? c.decode(String.self) { self = .text(v) }
        else if let v = try? c.decode([Json].self) { self = .list(v) }
        else { self = .object(try c.decode([String: Json].self)) }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .null: try c.encodeNil()
        case .flag(let v): try c.encode(v)
        // Whole numbers stay whole, or nothing that expects one could read it back.
        case .number(let v): if v.rounded() == v, abs(v) < 9_007_199_254_740_992 { try c.encode(Int64(v)) } else { try c.encode(v) }
        case .text(let v): try c.encode(v)
        case .list(let v): try c.encode(v)
        case .object(let v): try c.encode(v)
        }
    }

    init?<T: Encodable>(_ value: T) {
        guard let data = try? JSONEncoder().encode(value), let read = try? JSONDecoder().decode(Json.self, from: data) else { return nil }
        self = read
    }

    func read<T: Decodable>(_ type: T.Type = T.self) -> T? {
        (try? JSONEncoder().encode(self)).flatMap { try? JSONDecoder().decode(T.self, from: $0) }
    }

    subscript(_ key: String) -> Json? {
        get { if case .object(let all) = self { return all[key] } else { return nil } }
        set {
            var all: [String: Json] = [:]
            if case .object(let old) = self { all = old }
            all[key] = newValue
            self = .object(all)
        }
    }

    var keys: [String] { if case .object(let all) = self { return Array(all.keys) } else { return [] } }
    var items: [Json] { if case .list(let all) = self { return all } else { return [] } }

    /// Sets come out in a different order every time, which would look like a change.
    func sorted(_ names: Set<String>) -> Json {
        guard case .object(var all) = self else { return self }
        for (key, value) in all where names.contains(key) {
            all[key] = .list(value.items.sorted { ($0.words ?? "") < ($1.words ?? "") })
        }
        return .object(all)
    }

    private var words: String? { if case .text(let v) = self { return v } else { return nil } }

    // MARK: Joining

    /// What tells one entry of a list from another, however much else about it has changed.
    fileprivate var identity: String {
        switch self {
        case .text(let v): return v
        case .object(let all):
            if let item = all["item"] { return item.identity }
            if let stream = all["streamID"] {
                return [all["kind"], stream, all["source"], all["past"]?["start"]].map { $0?.identity ?? "" }.joined(separator: "|")
            }
            if let id = all["id"] { return id.identity }
            if let id = all["gameID"] { return id.identity }
            return all.keys.sorted().map { "\($0)=\(all[$0]!.identity)" }.joined(separator: "&")
        case .number(let v): return String(v)
        case .flag(let v): return String(v)
        case .null: return ""
        case .list(let v): return v.map(\.identity).joined(separator: ",")
        }
    }

    /// Joins what this device has with what the others left, knowing what both had before.
    /// Only where both changed the same thing does one of them have to give way: `mine` says which.
    static func join(_ base: Json?, _ mine: Json?, _ theirs: Json?, mine wins: Bool) -> Json? {
        if mine == theirs || theirs == base { return mine }
        if mine == base { return theirs }
        guard let mine else { return theirs }
        // Taken away there and changed here, or the other way round: what is still wanted stays.
        guard let theirs else { return mine }
        switch (mine, theirs) {
        case (.object(let a), .object(let b)):
            var all: [String: Json] = [:]
            for key in Set(a.keys).union(b.keys) { all[key] = join(base?[key], a[key], b[key], mine: wins) }
            return .object(all)
        case (.list(let a), .list(let b)): return .list(join(base?.items ?? [], a, b, mine: wins))
        default: return wins ? mine : theirs
        }
    }

    private static func join(_ base: [Json], _ mine: [Json], _ theirs: [Json], mine wins: Bool) -> [Json] {
        func index(_ list: [Json]) -> [String: Json] { Dictionary(list.map { ($0.identity, $0) }) { a, _ in a } }
        let before = index(base), a = index(mine), b = index(theirs)
        // The order of whoever moved something. If both did, or nothing was shared yet, the winner's.
        let kept = { (list: [Json]) in list.map(\.identity).filter { before[$0] != nil && a[$0] != nil && b[$0] != nil } }
        let moved = kept(theirs) != kept(base), leads = wins && (!moved || kept(mine) != kept(base))
        let first = leads ? mine : theirs, second = leads ? theirs : mine, others = leads ? b : a
        var out: [Json] = [], seen = Set<String>()
        for one in first {
            let id = one.identity
            guard seen.insert(id).inserted else { continue }
            if others[id] != nil { if let both = join(before[id], a[id], b[id], mine: wins) { out.append(both) } }
            // Only on this side: new here, or taken away there.
            else if before[id] == nil { out.append(one) }
        }
        // New ones from the other side go where they were: at the start of a list such as the recent channels, or at the end.
        let fresh = second.filter { before[$0.identity] == nil && !seen.contains($0.identity) }
        let top = second.prefix { one in fresh.contains { $0.identity == one.identity } }.map(\.identity)
        return fresh.filter { top.contains($0.identity) && !out.isEmpty && top.count < second.count } + out
            + fresh.filter { !(top.contains($0.identity) && !out.isEmpty && top.count < second.count) }
    }
}

/// What goes from one device to the others, and what stays.
enum SyncState {
    /// Depends on the TV, the speakers or the network a device is connected to.
    static let local: Set<String> = ["hdr", "matchRate", "checks4K", "engine", "filmEngine", "buffer", "format", "patience", "agent", "extraGuide", "homeRow", "archiveShift"]
    static let localPlayer: Set<String> = ["soundDelay", "upscale", "fullLayer", "lossless", "speakers", "passthrough", "surround", "leveling", "loudness", "pieces"]
    static let sets: Set<String> = ["hiddenGroups", "allowedGroups", "splits", "joined", "hidden", "added"]

    // MARK: Style

    static func style(_ preferences: Preferences) -> Json? {
        guard case .object(var all)? = Json(preferences) else { return nil }
        for key in local { all[key] = nil }
        if case .object(var player)? = all["player"] {
            for key in localPlayer { player[key] = nil }
            all["player"] = .object(player)
        }
        return .object(all)
    }

    /// Everything that came along, on top of what this device keeps to itself.
    static func apply(_ style: Json, to preferences: Preferences) -> Preferences {
        guard case .object(var own)? = Json(preferences), case .object(let new) = style else { return preferences }
        for (key, value) in new where !local.contains(key) && key != "player" { own[key] = value }
        if case .object(let theirs)? = new["player"], case .object(var player)? = own["player"] {
            for (key, value) in theirs where !localPlayer.contains(key) { player[key] = value }
            own["player"] = .object(player)
        }
        return Json.object(own).read() ?? preferences
    }

    // MARK: People

    /// Without the PIN, and without moving pictures: their first one goes along.
    static func people(_ household: Household) -> Json {
        .list(household.profiles.compactMap { one in
            guard case .object(var all)? = Json(one) else { return nil }
            all["step"] = nil
            all["stamp"] = nil
            return .object(all)
        })
    }

    /// Moving profile pictures, small. Apart from `people`, which an older Thor writes as a whole and would drop them from.
    /// What is there for the same still picture stays as it is, so that two devices don't take turns replacing it.
    static func faces(_ old: Json?, _ household: Household, moving: (Profile) -> (strip: Data, step: Double)?) -> Json? {
        var out: [String: Json] = [:], room = 400_000
        for one in household.profiles {
            guard let photo = one.photo else { continue }
            let still = Json.text(stillMark(photo))
            var face = old?[one.id]
            if face?["still"] != still {
                face = moving(one).map { .object(["still": still, "step": .number($0.step), "strip": .text($0.strip.base64EncodedString())]) }
            }
            guard let face, case .text(let strip)? = face["strip"], strip.count <= room else { continue }
            room -= strip.count
            out[one.id] = face
        }
        return out.isEmpty ? nil : .object(out)
    }

    /// Which picture a moving one belongs to.
    static func stillMark(_ photo: Data) -> String { Backup.fingerprint(photo.base64EncodedString()) }

    // MARK: Favorites and the like

    static func shelf(_ library: Library) -> Json? { Json(library.forSync)?.sorted(sets) }
    static func sports(_ choices: SportsChoices) -> Json? { Json(choices)?.sorted(sets) }

    static func key(_ login: String, _ profile: String) -> String { "\(login)|\(profile)" }
}

/// The code that links devices. A hundred bits, so nobody comes across one by trying.
enum SyncCode {
    private static let letters = Array("23456789ABCDEFGHJKLMNPQRSTUVWXYZ")
    static let length = 20

    static func make() -> String { shown(String((0..<length).map { _ in letters.randomElement()! })) }

    /// "K7RM-2QXP-9DHT-WB4N-6EGS"
    private static func shown(_ plain: String) -> String {
        stride(from: 0, to: plain.count, by: 4).map { String(plain.dropFirst($0).prefix(4)) }.joined(separator: "-")
    }

    /// However it was typed. Nil if it can't be one.
    static func read(_ text: String) -> String? {
        let plain = text.uppercased().filter { !$0.isWhitespace && $0 != "-" }
        guard plain.count == length, plain.allSatisfy(letters.contains) else { return nil }
        return shown(plain)
    }
}
