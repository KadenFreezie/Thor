import Foundation

/// How a channel's picture moves, and how much of it arrives: what tells two of the same sharpness apart.
struct Flow: Codable, Equatable, Sendable {
    /// Pictures a second, as sent.
    let frames: Int
    /// Megabits a second.
    let rate: Double
    var hevc = false
    var interlaced = false
    /// The codec as it was sent ("h264", "mpeg2video"), and "HDR10", "HLG" or "Dolby Vision" when the picture carries it. Nil for
    /// pictures measured before these were kept: every new line here is optional, or the saved ones could no longer be read.
    var codec: String?
    var range: String?
    /// The lines a game's check found in a 1080p picture: 1080, or fewer where it was stretched. Nil when it wasn't looked into.
    var holds: Int?
    /// The channel's playlist and name, scrambled, and the lines it was sent in: how it is known again once renumbered.
    var name: String?
    var sent: Int?

    var upscaled: Bool { holds.map { $0 < 1080 } ?? false }

    /// Nil when either number is missing.
    init?(frames: Double?, rate: Double?, codec: String? = nil, interlaced: Bool = false, range: String? = nil) {
        guard let frames, let rate, frames >= 10, frames <= 240, rate > 0.1, rate < 500 else { return nil }
        self.frames = Int(frames.rounded())
        self.rate = (rate * 10).rounded() / 10
        let codec = codec?.lowercased() ?? ""
        self.hevc = codec.contains("hevc") || codec.contains("265")
        self.codec = codec.isEmpty ? nil : codec
        self.interlaced = interlaced
        self.range = range
    }

    /// An interlaced picture is shown at twice its rate, a field at a time.
    var shown: Int { interlaced ? frames * 2 : frames }

    /// Whether the TV can show HDR, set by the app. HLG only counts for a channel where it can.
    nonisolated(unsafe) static var screenHDR = false

    /// How much picture a megabit holds, against H.264 as 1. A bitrate only means something within one codec: the same picture
    /// takes about two thirds of the data in HEVC, and twice as much in MPEG-2, so each is weighed by its own codec.
    var efficiency: Double {
        let name = codec ?? (hevc ? "hevc" : "")
        if name.contains("av1") { return 1.8 }
        if name.contains("hevc") || name.contains("265") { return 1.5 }
        if name.contains("mpeg2") { return 0.6 }
        return 1
    }

    /// Higher looks better: smooth before not, then the fuller picture, by what each codec does with its data. HLG was made for
    /// live sport: with a real bitrate behind it and a TV that shows it, it is a good sign, so it counts a quarter more.
    var score: Int {
        let hlg = range == "HLG" && Self.screenHDR ? 1.25 : 1
        return (shown >= 48 ? 20_000 : 0) + min(9_999, Int(rate * 10 * efficiency * hlg))
    }

    /// "H.264", "HEVC", "MPEG-2" or "AV1", when the codec is known and one of those.
    var codecName: String? {
        let name = codec ?? (hevc ? "hevc" : "")
        if name.contains("av1") { return "AV1" }
        if name.contains("hevc") || name.contains("265") { return "HEVC" }
        if name.contains("264") || name.contains("avc") { return "H.264" }
        if name.contains("mpeg2") { return "MPEG-2" }
        return nil
    }

    var words: String {
        let rate = self.rate < 10 ? String(format: "%.1f", self.rate) : String(Int(self.rate.rounded()))
        return ["\(shown) fps", "\(rate) Mbps", codecName, range].compactMap { $0 }.joined(separator: " · ")
    }
}

/// What channels turned out to hold once they played. A name that says 4K counts for less where the picture, or most of its category, said otherwise.
struct Measured: Sendable {
    /// Lines of picture, by channel.
    private(set) var lines: [String: Int]
    /// The category of each measured channel whose name says 4K.
    private(set) var claims: [String: String]
    /// Categories where most of those weren't 4K.
    private(set) var lying: Set<String> = []
    /// Channels the viewer says only stretch a smaller picture to 4K.
    private(set) var stretched: Set<String>
    /// What looking into the picture of 4K and 1080p channels came to.
    private(set) var detail: [String: FineDetail.Evidence]
    /// The lines each picture turned out to hold. Small, so it stays when the looks it came from have made room.
    private(set) var found: [String: Int]
    /// Frames and data, for the channels they were measured on.
    private(set) var flows: [String: Flow]
    /// The day each channel's size was last seen, counted from 1970.
    private(set) var days: [String: Int]
    /// As many channels as fit in what tvOS lets an app keep: whole playlists get checked.
    static let room = 24_000

    init(lines: [String: Int] = [:], claims: [String: String] = [:], stretched: Set<String> = [], detail: [String: FineDetail.Evidence] = [:],
         found: [String: Int] = [:], flows: [String: Flow] = [:], days: [String: Int] = [:]) {
        self.days = days
        self.flows = flows
        self.detail = detail
        self.found = found
        self.lines = lines
        self.claims = claims
        self.stretched = stretched
        judge()
    }

    /// Returns whether that was news.
    @discardableResult
    mutating func note(_ item: Playable, lines count: Int, at now: Date = Date()) -> Bool {
        guard item.isLive, count > 200 else { return false }
        let today = Self.day(now), newDay = days[item.id] != today
        days[item.id] = today
        // A category is judged by a few of its channels, and these take more room than a number.
        let claim = Quality.of(item.title) == "4K" && (claims.count < 1500 || claims[item.id] != nil) ? Self.category(item) : nil
        guard newDay || lines[item.id] != count || claim != nil && claims[item.id] != claim else { return false }
        // tvOS limits what an app may keep. Some make room, not all.
        if lines.count >= Self.room, lines[item.id] == nil {
            for id in Array(lines.keys.prefix(1000)) { lines[id] = nil; claims[id] = nil; found[id] = nil; days[id] = nil }
        }
        // It is sent in another size now, so what was found is about another picture.
        if let old = lines[item.id], Self.size(old) != Self.size(count) { found[item.id] = nil }
        lines[item.id] = count
        if let claim { claims[item.id] = claim }
        judge()
        return true
    }

    /// Returns whether that was news.
    @discardableResult
    mutating func note(_ item: Playable, flow new: Flow) -> Bool {
        var flow = new
        // Watching measures it again without looking into the picture.
        flow.holds = flow.holds ?? flows[item.id]?.holds
        flow.name = Self.name(of: item)
        flow.sent = lines[item.id]
        guard item.isLive, flows[item.id] != flow else { return false }
        // The ones seen longest ago make room.
        if flows.count >= 2000, flows[item.id] == nil {
            for id in flows.keys.sorted(by: { (days[$0] ?? 0) < (days[$1] ?? 0) }).prefix(200) { flows[id] = nil }
        }
        flows[item.id] = flow
        return true
    }

    private static func name(of item: Playable) -> String { Backup.fingerprint("\(item.source ?? "")|\(item.title)") }

    /// A playlist update may number channels anew. What was measured moves along with the name, where only one channel
    /// has that name. Returns whether anything moved.
    mutating func adopt(_ items: [Playable]) -> Bool {
        var old: [String: [String]] = [:], here: [String: Int] = [:]
        for (id, flow) in flows { if let name = flow.name { old[name, default: []].append(id) } }
        for item in items { here[Self.name(of: item), default: 0] += 1 }
        // All taken out before any is put back, for two channels may have swapped numbers.
        let moves = items.compactMap { item -> (to: String, from: String, flow: Flow, day: Int?)? in
            let name = Self.name(of: item)
            guard flows[item.id]?.name != name, here[name] == 1, let ids = old[name], ids.count == 1, let flow = flows[ids[0]] else { return nil }
            return (item.id, ids[0], flow, days[ids[0]])
        }
        for move in moves { flows[move.from] = nil }
        for move in moves {
            flows[move.to] = move.flow
            lines[move.to] = move.flow.sent ?? lines[move.to]
            days[move.to] = move.day ?? days[move.to]
            // Whatever else was known by that number was about another channel.
            found[move.to] = nil
            detail[move.to] = nil
        }
        if !moves.isEmpty { judge() }
        return !moves.isEmpty
    }

    /// For choosing between channels of the same sharpness. One that wasn't measured stands between the smooth and the rest.
    func looks(_ id: String) -> Int { flows[id]?.score ?? 10_000 }

    /// Adds a look into a channel's picture. Returns whether it changed what the channel counts as.
    @discardableResult
    mutating func note(_ item: Playable, _ look: FineDetail.Look, at now: Date = Date()) -> Bool {
        guard item.isLive else { return false }
        if detail.count >= 600, detail[item.id] == nil {
            for (id, _) in detail.sorted(by: { $0.value.last < $1.value.last }).prefix(100) { detail[id] = nil }
        }
        let was = truth(item.id)
        detail[item.id, default: FineDetail.Evidence(at: now)].add(look, at: now)
        if let held = detail[item.id]?.lines { found[item.id] = held }
        guard truth(item.id) != was else { return false }
        judge()
        return true
    }

    static func day(_ date: Date) -> Int { Int(date.timeIntervalSince1970 / 86400) }

    /// Days since a channel's size was seen. Nil when it never was.
    func age(_ id: String, at now: Date = Date()) -> Int? { days[id].map { max(0, Self.day(now) - $0) } }

    /// Providers swap what is behind a channel, so after a month it is looked at again.
    func isStale(_ id: String, at now: Date = Date()) -> Bool { age(id, at: now).map { $0 > 30 } ?? false }

    /// The lines there really are in a picture, as far as looking into it told. Only for the size it is sent in now.
    func truth(_ id: String) -> Int? {
        if let one = detail[id], let held = one.lines {
            if let sent = lines[id], one.isHD ? !(1000..<2000).contains(sent) : sent < 2000 { return nil }
            return held
        }
        // Without its size, there is no telling whether 1080 is real or stretched.
        guard let sent = lines[id], sent >= 1000, let held = found[id], sent >= 2000 || held <= 1080 else { return nil }
        return held
    }

    /// Whether a channel has the detail of the size it is sent in. Nil when that isn't known.
    func isReal(_ id: String) -> Bool? { truth(id).map { $0 == (isHD(id) ? 1080 : 2160) } }

    /// Whether a check has something left to find out about the detail of a 4K channel.
    func isOpen(_ id: String, at now: Date = Date()) -> Bool { detail[id]?.isOpen(at: now) ?? (found[id] == nil) }

    /// What a check the viewer asked for came to. It takes the place of what was on record, a mark included.
    mutating func settle(_ item: Playable, lines count: Int, holds: Int) {
        guard item.isLive else { return }
        note(item, lines: count)
        stretched.remove(item.id)
        detail[item.id] = nil
        found[item.id] = holds
        judge()
    }

    private static func size(_ lines: Int) -> Int { lines >= 2000 ? 2 : lines >= 1000 ? 1 : 0 }

    /// Sent as 1080p, rather than as 4K.
    func isHD(_ id: String) -> Bool { lines[id].map { $0 < 2000 } ?? detail[id]?.isHD ?? false }

    /// Counts as less than it is sent as, by the viewer's word or by its picture.
    func isDenied(_ id: String) -> Bool { stretched.contains(id) || isReal(id) == false }

    /// Its size is known to be good, rather than promised by its name.
    func isChecked(_ item: Playable) -> Bool { held(item.id).map { $0 >= 1000 } ?? false }

    /// Marks a channel as not real 4K, or takes that back.
    mutating func toggle(_ item: Playable) {
        if isReal(item.id) == false {
            stretched.remove(item.id)
            found[item.id] = isHD(item.id) ? 1080 : 2160
            detail[item.id] = .real(isHD(item.id) ? 1080 : 2160)
        } else if stretched.remove(item.id) == nil {
            stretched.insert(item.id)
            if !isHD(item.id) { claims[item.id] = Self.category(item) }
        }
        judge()
    }

    /// The lines a checked channel really holds. Nil while it isn't checked.
    func holds(_ id: String) -> Int? { held(id) }

    /// The channel's name, with "4K", "FHD" or "HD" changed once it turned out to hold less. Never to more.
    func name(_ item: Playable) -> String {
        guard item.isLive, let claim = Quality.of(item.title), let real = held(item.id) else { return item.title }
        let claimed = claim == "4K" ? 3 : claim == "720p" ? 1 : 2, size = real >= 2000 ? 3 : real >= 1000 ? 2 : real >= 700 ? 1 : 0
        // A marked one is only known not to be 4K.
        let word = stretched.contains(item.id) ? "HD" : ["SD", "720p", "FHD", "4K"][size]
        guard stretched.contains(item.id) ? claim == "4K" : size < claimed else { return item.title }
        let marker = "(?<![\\p{L}\\p{N}])(?:4K|UHD|FHD|1080P|HD|720P)(?![\\p{L}\\p{N}])"
        return item.title.replacingOccurrences(of: marker, with: word, options: [.regularExpression, .caseInsensitive])
            // "4K UHD" says it twice.
            .replacingOccurrences(of: "\(word)(?: \(word))+", with: word, options: .regularExpression)
    }

    /// "True 4K" or "Upscaled" once its picture was looked into, "4K", "1080p", or what the name says. Nil when neither tells, or the name isn't to be believed.
    func label(_ item: Playable) -> String? {
        if stretched.contains(item.id) { return "HD" }
        if let real = isReal(item.id) { return !real ? "Upscaled" : isHD(item.id) ? "1080p" : "True 4K" }
        switch lines[item.id] {
        case let count? where count >= 2000: return "4K"
        case let count? where count >= 1000: return "1080p"
        case let count? where count >= 700: return "720p"
        case .some: return "SD"
        case nil:
            let name = Quality.of(item.title)
            return name == "4K" && doubts(item) ? nil : name
        }
    }

    /// Higher is sharper, for choosing between channels.
    func rank(_ item: Playable) -> Int {
        let claims = Quality.of(item.title) == "4K" || stretched.contains(item.id)
        if let count = held(item.id) {
            // One that said 4K and wasn't comes after one that never claimed it.
            let real = isReal(item.id)
            // Stretched is as good as what it was stretched from, and mostly sent with more care than one that only says 4K.
            return ChannelFold.rank(item.title, lines: count) + (real == true && count >= 2000 ? 1 : 0) - (claims && count < 2000 && real != false ? 1 : 0)
        }
        // Most likely 1080p: after a real FHD, before HD.
        return ChannelFold.rank(item.title) - (claims && doubts(item) ? 3 : 0)
    }

    /// A game's check found a 1080p picture to be stretched, and nothing surer says otherwise. It orders a game's channels,
    /// and doesn't rename one: an advertisement can look like that too.
    func upscaled(_ id: String) -> Bool {
        guard truth(id) == nil, let holds = flows[id]?.holds, let sent = lines[id] else { return false }
        return (1000..<2000).contains(sent) && holds < 1080
    }

    /// The resolution alone, once the size is known, so that the name doesn't settle between two of the same. Else as `rank`.
    func tier(_ item: Playable) -> Int {
        guard var count = held(item.id) else { return rank(item) }
        if upscaled(item.id) { count = flows[item.id]?.holds ?? count }
        return ChannelFold.rank("", lines: count) + (isReal(item.id) == true && count >= 2000 ? 1 : 0)
    }

    /// A marked one counts as plain HD, however many lines it has.
    private func held(_ id: String) -> Int? { stretched.contains(id) ? 720 : truth(id) ?? lines[id] }

    private func doubts(_ item: Playable) -> Bool { lying.contains(Self.category(item) ?? "") }

    private static func category(_ item: Playable) -> String? { item.group.map { "\(item.source ?? "")|\($0)" } }

    /// Three checked at least, so that one bad channel doesn't speak for the rest.
    private mutating func judge() {
        var checked: [String: (all: Int, fake: Int)] = [:]
        for (id, category) in claims {
            guard let count = held(id) else { continue }
            checked[category, default: (0, 0)].all += 1
            if count < 2000 { checked[category, default: (0, 0)].fake += 1 }
        }
        lying = Set(checked.filter { $0.value.all >= 3 && $0.value.fake * 2 > $0.value.all }.keys)
    }
}

/// Whether a channel is likely one for sports, by its name or its category's.
enum SportsChannel {
    private static let words: Set<String> = [
        "nfl", "nba", "mlb", "nhl", "mls", "ncaa", "ncaaf", "ncaab", "ufc", "wwe", "golf", "tennis", "racing", "motorsport", "f1", "fs1", "fs2",
        "tsn", "dazn", "btn", "secn", "accn", "bein", "soccer", "football", "basketball", "baseball", "hockey", "boxing", "redzone", "nbatv", "deportes",
    ]

    static func fits(_ title: String, group: String? = nil) -> Bool {
        [title, group ?? ""].contains { text in
            GuideFile.plain(text).lowercased().split { !$0.isLetter && !$0.isNumber }
                .contains { $0.contains("sport") || $0.hasPrefix("espn") || words.contains(String($0)) }
        }
    }
}

/// What is known about channels' pictures, packed small enough to keep all of it: 13 bytes a channel, by playlist.
enum Packed {
    private static let bytes = 13
    private static let sizes = [0, 2160, 1080, 720, 480]

    static func pack(lines: [String: Int], found: [String: Int], days: [String: Int] = [:]) -> [String: Data] {
        var all: [String: Data] = [:]
        for (id, count) in lines {
            let mark = id.firstIndex(of: "@") ?? id.endIndex
            guard id.hasPrefix("live-"), var number = UInt64(id[..<mark].dropFirst(5)) else { continue }
            var record = [UInt8]()
            for _ in 0..<8 { record.append(UInt8(truncatingIfNeeded: number)); number >>= 8 }
            let sent = min(max(count, 0), Int(UInt16.max))
            record += [UInt8(sent & 255), UInt8(sent >> 8), UInt8(found[id].flatMap { sizes.firstIndex(of: $0) } ?? 0)]
            let day = min(max(days[id] ?? 0, 0), Int(UInt16.max))
            record += [UInt8(day & 255), UInt8(day >> 8)]
            all[String(id[mark...]), default: Data()].append(contentsOf: record)
        }
        return all
    }

    /// `bytes` is 11 for what was kept before days were.
    static func unpack(_ all: [String: Data], bytes: Int = 13) -> (lines: [String: Int], found: [String: Int], days: [String: Int]) {
        var lines: [String: Int] = [:], found: [String: Int] = [:], days: [String: Int] = [:]
        for (playlist, data) in all {
            let raw = [UInt8](data)
            for start in stride(from: 0, to: raw.count - bytes + 1, by: bytes) {
                let number = (0..<8).reversed().reduce(UInt64(0)) { $0 << 8 | UInt64(raw[start + $1]) }
                let id = "live-\(number)\(playlist)"
                lines[id] = Int(raw[start + 8]) | Int(raw[start + 9]) << 8
                let size = Int(raw[start + 10])
                if size > 0, size < sizes.count { found[id] = sizes[size] }
                if bytes >= 13 {
                    let day = Int(raw[start + 11]) | Int(raw[start + 12]) << 8
                    if day > 0 { days[id] = day }
                }
            }
        }
        return (lines, found, days)
    }
}

/// Copies of the same channel as one entry: "US: ABC HD" and "ABC FHD", but never ABC Atlanta and ABC Cincinnati.
/// Where it isn't clear that two are the same, they stay apart.
enum ChannelFold {
    struct Entry: Equatable {
        /// The one that is listed and played.
        let shown: Playable
        /// All copies, sharpest first.
        let versions: [Playable]
    }

    /// `picks` are versions chosen by hand; they count even when they are from another list. `splits` never fold.
    /// Without `sharpest`, the first copy is shown, as with favorites, where it was chosen for a reason.
    static func fold(_ list: [Playable], picks: [Playable] = [], splits: Set<String> = [], sharpest: Bool = true, measured: Measured = Measured()) -> [Entry] {
        let own = Set(list.map(\.id)), all = list + picks.filter { !own.contains($0.id) }
        let chosen = Set(picks.map(\.id))
        let marks = all.map { splits.contains($0.id) ? nil : Mark($0) }
        var named: [String: [Int]] = [:]
        for (i, mark) in marks.enumerated() { if let mark { named[mark.name, default: []].append(i) } }

        var groups: [Int: [Int]] = [:]
        for members in named.values {
            for part in apart(members, { marks[$0]?.region }) {
                for group in apart(part, { marks[$0]?.guide }) { groups[group[0]] = group }
            }
        }
        // Each group stands where its first copy was.
        return all.indices.compactMap { i -> Entry? in
            guard marks[i] != nil else { return i < list.count ? Entry(shown: all[i], versions: [all[i]]) : nil }
            guard let group = groups[i], i < list.count else { return nil }
            let copies = group.map { all[$0] }, sorted = byQuality(copies, measured: measured)
            let best = sharpest ? byQuality(copies.filter { own.contains($0.id) }, measured: measured)[0] : copies[0]
            return Entry(shown: copies.first { chosen.contains($0.id) } ?? best, versions: sorted)
        }
    }

    /// Divides copies by a mark some may lack. One without joins the others only when they all agree.
    private static func apart(_ members: [Int], _ mark: (Int) -> String?) -> [[Int]] {
        guard members.count > 1 else { return [members] }
        guard Set(members.compactMap(mark)).count > 1 else { return [members] }
        var parts: [String: [Int]] = [:]
        for i in members { parts[mark(i) ?? "", default: []].append(i) }
        return parts.values.sorted { $0[0] < $1[0] }
    }

    static func byQuality(_ list: [Playable], measured: Measured = Measured()) -> [Playable] {
        // Most channels have no copies, and reading the sharpness out of a name isn't free.
        if list.count < 2 { return list }
        return list.enumerated().map { (rank: measured.rank($0.element), at: $0.offset, item: $0.element) }
            .sorted { ($1.rank, $0.at) < ($0.rank, $1.at) }.map(\.item)
    }

    /// Higher is sharper. `lines` is how many the picture had when it was last seen, which counts for more than the name.
    static func rank(_ title: String, lines: Int? = nil) -> Int {
        let words = Set(words(GuideFile.plain(title)))
        if let lines { return (lines >= 2000 ? 8 : lines >= 1000 ? 6 : lines >= 700 ? 4 : 0) - (words.contains("backup") ? 1 : 0) }
        let base = Quality.of(title) == "4K" ? 8 : Quality.of(title) == "FHD" ? 6 : Quality.of(title) == "HD" ? 4 : 2
        // Between two of the same sharpness, a spare one comes last.
        return base - (words.isDisjoint(with: ["sd", "lq", "low"]) ? 0 : 2) - (words.contains("backup") ? 1 : 0)
    }

    /// What tells channels apart.
    struct Mark: Equatable {
        /// The name without quality, region and decoration.
        let name: String
        /// "us", or another short marker in front. Nil when there is none.
        let region: String?
        /// The guide ID, when it says anything. Nil when it doesn't.
        let guide: String?

        /// Nil for what isn't a channel, such as "##### USA #####".
        init?(_ channel: Playable) {
            guard channel.isLive else { return nil }
            let plain = GuideFile.plain(channel.title)
            guard !plain.hasPrefix("#"), !plain.hasPrefix("="), !plain.hasPrefix("*") else { return nil }
            var body = Substring(plain), region: String?
            if let cut = plain.firstIndex(where: { $0 == ":" || $0 == "|" }), plain.distance(from: plain.startIndex, to: cut) <= 6 {
                let front = ChannelFold.words(String(plain[..<cut]))
                body = plain[plain.index(after: cut)...]
                // "VIP: ABC" says nothing about where it is from.
                region = front.first { !ChannelFold.noise.contains($0) }
            }
            var words = ChannelFold.words(String(body)).filter { !ChannelFold.noise.contains($0) }
            if region == nil, words.count > 1, let first = words.first, ChannelFold.countries[first] != nil { region = words.removeFirst() }
            if region == nil, words.count > 1, let last = words.last, last != "us", ChannelFold.countries[last] != nil { region = words.removeLast() }
            name = words.joined()
            guard !name.isEmpty else { return nil }
            self.region = region.map { ChannelFold.countries[$0] ?? $0 }
            guide = channel.guideID.flatMap(Self.guide)
        }

        /// "ESPN.HD.us" and "espnhd.us" both become "espn". Bare numbers say nothing.
        private static func guide(_ id: String) -> String? {
            var words = ChannelFold.words(GuideFile.plain(id)).filter { !ChannelFold.noise.contains($0) }
            if words.count > 1, let last = words.last, ChannelFold.countries[last] != nil { words.removeLast() }
            var text = words.joined()
            for ending in ["uhd", "fhd", "hd", "sd", "4k"] where text.count > ending.count + 1 && text.hasSuffix(ending) { text.removeLast(ending.count); break }
            return text.isEmpty || text.filter(\.isNumber).count > 3 ? nil : text
        }
    }

    private static func words(_ text: String) -> [String] { text.split { !$0.isLetter && !$0.isNumber && $0 != "+" && $0 != "&" }.map(String.init) }

    private static let noise: Set<String> = ["hd", "fhd", "uhd", "sd", "4k", "8k", "hq", "lq", "hevc", "h264", "h265", "x264", "x265", "avc", "raw", "hdr", "vip",
                                             "1080p", "1080i", "720p", "2160p", "480p", "576p", "50fps", "60fps", "30fps", "fps", "backup"]
    private static let countries = ["us": "us", "usa": "us", "uk": "uk", "gb": "uk", "ca": "ca", "can": "ca", "au": "au", "aus": "au", "nz": "nz", "ie": "ie", "de": "de",
                                    "fr": "fr", "es": "es", "it": "it", "pt": "pt", "br": "br", "mx": "mx", "nl": "nl", "be": "be", "in": "in", "pk": "pk"]
}
