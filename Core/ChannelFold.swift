import Foundation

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

    init(lines: [String: Int] = [:], claims: [String: String] = [:], stretched: Set<String> = [], detail: [String: FineDetail.Evidence] = [:]) {
        self.detail = detail
        self.lines = lines
        self.claims = claims
        self.stretched = stretched
        judge()
    }

    /// Returns whether that was news.
    @discardableResult
    mutating func note(_ item: Playable, lines count: Int) -> Bool {
        guard item.isLive, count > 200 else { return false }
        let claim = Quality.of(item.title) == "4K" ? Self.category(item) : nil
        guard lines[item.id] != count || claim != nil && claims[item.id] != claim else { return false }
        // Small on purpose: tvOS limits what an app may keep. Some make room, not all.
        if lines.count >= 600, lines[item.id] == nil {
            for id in Array(lines.keys.prefix(100)) { lines[id] = nil; claims[id] = nil }
        }
        lines[item.id] = count
        if let claim { claims[item.id] = claim }
        judge()
        return true
    }

    /// Adds a look into a channel's picture. Returns whether it changed what the channel counts as.
    @discardableResult
    mutating func note(_ item: Playable, _ look: FineDetail.Look, at now: Date = Date()) -> Bool {
        guard item.isLive else { return false }
        if detail.count >= 600, detail[item.id] == nil {
            for (id, _) in detail.sorted(by: { $0.value.last < $1.value.last }).prefix(100) { detail[id] = nil }
        }
        let was = truth(item.id)
        detail[item.id, default: FineDetail.Evidence(at: now)].add(look, at: now)
        guard truth(item.id) != was else { return false }
        judge()
        return true
    }

    /// The lines there really are in a picture, as far as looking into it told. Only for the size it is sent in now.
    private func truth(_ id: String) -> Int? {
        guard let one = detail[id] else { return nil }
        if let sent = lines[id], one.isHD ? !(1000..<2000).contains(sent) : sent < 2000 { return nil }
        return one.lines
    }

    /// Whether a channel has the detail of the size it is sent in. Nil when that isn't known.
    func isReal(_ id: String) -> Bool? { truth(id) == nil ? nil : detail[id]?.isReal }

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
            detail[item.id] = .real(isHD(item.id) ? 1080 : 2160)
        } else if stretched.remove(item.id) == nil {
            stretched.insert(item.id)
            if !isHD(item.id) { claims[item.id] = Self.category(item) }
        }
        judge()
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
