import Foundation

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
    static func fold(_ list: [Playable], picks: [Playable] = [], splits: Set<String> = [], sharpest: Bool = true) -> [Entry] {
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
            let copies = group.map { all[$0] }, sorted = byQuality(copies)
            let best = sharpest ? byQuality(copies.filter { own.contains($0.id) })[0] : copies[0]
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

    static func byQuality(_ list: [Playable]) -> [Playable] {
        // Most channels have no copies, and reading the sharpness out of a name isn't free.
        if list.count < 2 { return list }
        return list.enumerated().map { (rank: rank($0.element.title), at: $0.offset, item: $0.element) }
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
