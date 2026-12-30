import Foundation

/// A guide file (XMLTV), held ready for lookups by channel.
///
/// It is read with a plain byte scan rather than an XML parser: providers' files are huge and often
/// slightly broken, and a strict parser would throw away everything after the first mistake.
struct GuideFile {
    private(set) var channels: [String: [Programme]] = [:]
    /// Simplified channel names, for channels whose guide ID is missing or wrong.
    private(set) var names: [String: String] = [:]
    /// What the guide calls each channel, for choosing one by hand.
    private(set) var titles: [String: String] = [:]

    init() {}

    /// Keeps only programmes that overlap `window`.
    init(contentsOf file: URL, window: ClosedRange<Date>) throws {
        let data = try Data(contentsOf: file, options: .mappedIfSafe)
        self.init(data: data, window: window)
    }

    init(data: Data, window: ClosedRange<Date>) {
        var found: [String: [Programme]] = [:]
        var names: [String: String] = [:], titles: [String: String] = [:]
        let from = window.lowerBound.timeIntervalSince1970, to = window.upperBound.timeIntervalSince1970
        data.withUnsafeBytes { (all: UnsafeRawBufferPointer) in
            let scan = Scanner(all)
            var at = 0
            while let open = scan.find("<channel ", at, all.count), let close = scan.find("</channel>", open, all.count) {
                at = close + 10
                guard let tagEnd = scan.find(">", open, close), let id = scan.attribute(" id=", open, tagEnd) else { continue }
                var name = tagEnd
                while let text = scan.element("<display-name", "</display-name", &name, close) {
                    if titles[id.lowercased()] == nil, !text.isEmpty { titles[id.lowercased()] = text }
                    let key = Self.simplify(text)
                    if !key.isEmpty, names[key] == nil { names[key] = id.lowercased() }
                }
            }
            // The programmes are most of the file, so it is cut where one begins and the pieces are read at once, one to a core.
            let pieces = max(1, min(ProcessInfo.processInfo.activeProcessorCount - 1, 6, all.count / Self.piece))
            var cuts = [0]
            for i in 1..<pieces {
                if let cut = scan.find("<programme", all.count / pieces * i, all.count), cut > cuts[cuts.count - 1] { cuts.append(cut) }
            }
            cuts.append(all.count)
            var parts = [[String: [Programme]]](repeating: [:], count: cuts.count - 1)
            parts.withUnsafeMutableBufferPointer { slots in
                let slots = slots
                DispatchQueue.concurrentPerform(iterations: slots.count) { i in
                    slots[i] = scan.programmes(cuts[i], cuts[i + 1], from: from, to: to)
                }
            }
            // In the file's order, as if it had been read in one go.
            found = parts[0]
            for part in parts.dropFirst() { found.merge(part) { $0 + $1 } }
        }
        channels = found.mapValues(Programme.tidy)
        self.names = names
        self.titles = titles
    }

    /// A smaller file than twice this is read in one go.
    private static let piece = 1 << 20

    /// Adds what this guide doesn't know yet.
    mutating func fill(from other: GuideFile) {
        channels.merge(other.channels) { own, _ in own }
        names.merge(other.names) { own, _ in own }
        titles.merge(other.titles) { own, _ in own }
    }

    struct Choice: Identifiable, Equatable {
        /// The channel's ID in the guide.
        let id: String
        let name: String
    }

    /// Guide channels with something to show, those most like the name first. With `query`, only those that hold all its words.
    func choices(like name: String, query: String = "", limit: Int = 40) -> [Choice] {
        func words(_ text: String) -> Set<String> { Set(Self.plain(text).split { !$0.isLetter && !$0.isNumber }.map(String.init)) }
        let asked = Self.plain(query).split(separator: " ").map(String.init)
        let noise: Set<String> = ["hd", "fhd", "uhd", "sd", "4k", "us", "usa", "uk", "ca", "tv", "the", "channel", "hevc", "backup"]
        let wanted = words(name).subtracting(noise), simple = Self.simplify(name)
        var found: [(score: Double, choice: Choice)] = []
        for id in channels.keys {
            let title = titles[id] ?? id
            let all = Self.plain(title + " " + id)
            if !asked.isEmpty {
                guard asked.allSatisfy(all.contains) else { continue }
            }
            let own = words(title + " " + id).subtracting(noise), bare = Self.simplify(title)
            let shared = Double(own.intersection(wanted).count)
            // Mostly how much of the name is there, a little how much else there is.
            var score = 0.7 * shared / Double(max(1, wanted.count)) + 0.3 * shared / Double(max(1, own.union(wanted).count))
            if !simple.isEmpty, bare == simple { score += 2 } else if simple.count > 2, bare.hasPrefix(simple) { score += 0.1 }
            guard score > 0 || !asked.isEmpty else { continue }
            found.append((score, Choice(id: id, name: title)))
        }
        return found.sorted { ($1.score, $0.choice.name, $0.choice.id) < ($0.score, $1.choice.name, $1.choice.id) }.prefix(limit).map(\.choice)
    }

    func programmes(id: String?, name: String) -> [Programme]? {
        if let id, let hit = channels[id.lowercased()] { return hit }
        if let id = names[Self.simplify(name)], let hit = channels[id] { return hit }
        return nil
    }

    /// "US: ESPN HD" and "ESPN" both become "espn".
    static func simplify(_ name: String) -> String {
        let text = withoutRegion(plain(name))
        let noise: Set<String> = ["hd", "fhd", "uhd", "sd", "4k", "hevc", "h265", "raw", "1080p", "720p", "60fps", "backup"]
        return text.split { !$0.isLetter && !$0.isNumber && $0 != "+" }.map(String.init).filter { !noise.contains($0) }.joined()
    }

    /// Drops a short marker in front, such as "US:" or "UK |".
    static func withoutRegion(_ text: String) -> String {
        guard let cut = text.firstIndex(where: { $0 == ":" || $0 == "|" }),
              text.distance(from: text.startIndex, to: cut) <= 5, text.index(after: cut) < text.endIndex else { return text }
        return String(text[text.index(after: cut)...])
    }

    /// Lowercase, without accents, and with the decorative letters some providers use ("ᴴᴰ") made ordinary.
    static func plain(_ text: String) -> String {
        if text.utf8.allSatisfy({ $0 < 128 }) { return text.lowercased() }
        return text.decomposedStringWithCompatibilityMapping.unicodeScalars
            .filter { !$0.properties.isDiacritic }
            .reduce(into: "") { $0.unicodeScalars.append($1) }
            .lowercased()
    }

    /// Strips a gzip wrapper, leaving the compressed data itself. Nil when the data isn't gzip.
    static func gzipBody(_ data: Data) -> Data? {
        let b = [UInt8](data.prefix(4096))
        guard b.count > 18, b[0] == 0x1f, b[1] == 0x8b, b[2] == 8 else { return nil }
        let flags = b[3]
        var i = 10
        if flags & 4 != 0 { i += 2 + Int(b[10]) + Int(b[11]) << 8 }
        for flag in [UInt8(8), 16] where flags & flag != 0 {
            while i < b.count, b[i] != 0 { i += 1 }
            i += 1
        }
        if flags & 2 != 0 { i += 2 }
        guard i < b.count, data.count > i + 8 else { return nil }
        return data.subdata(in: data.startIndex + i ..< data.endIndex - 8)
    }

    private struct Scanner {
        let bytes: UnsafeRawBufferPointer
        init(_ bytes: UnsafeRawBufferPointer) { self.bytes = bytes }

        func find(_ needle: StaticString, _ from: Int, _ to: Int) -> Int? {
            guard let base = bytes.baseAddress, from < to,
                  let hit = memmem(base + from, to - from, needle.utf8Start, needle.utf8CodeUnitCount) else { return nil }
            return UnsafeRawPointer(hit) - base
        }

        /// The value of an attribute. `key` is its name with the space before and the sign after.
        private func attributeRange(_ key: StaticString, _ from: Int, _ to: Int) -> Range<Int>? {
            guard let at = find(key, from, to) else { return nil }
            let open = at + key.utf8CodeUnitCount
            guard open < to, bytes[open] == 0x22 || bytes[open] == 0x27 else { return nil }
            var end = open + 1
            while end < to, bytes[end] != bytes[open] { end += 1 }
            return open + 1 ..< end
        }

        func attribute(_ key: StaticString, _ from: Int, _ to: Int) -> String? {
            attributeRange(key, from, to).map(text)
        }

        /// The programmes that begin between `start` and `end`, by channel.
        func programmes(_ start: Int, _ end: Int, from: TimeInterval, to: TimeInterval) -> [String: [Programme]] {
            var found: [String: [Programme]] = [:]
            var at = start
            while let open = find("<programme", at, end), let close = find("</programme>", open, bytes.count) {
                at = close + 12
                guard let tagEnd = find(">", open, close),
                      let begins = time(" start=", open, tagEnd), begins < to else { continue }
                // Without an end time, assume an hour; tidy() trims it to the next programme.
                let ends = time(" stop=", open, tagEnd) ?? begins + 3600
                guard ends > from, ends > begins, let id = attribute(" channel=", open, tagEnd) else { continue }
                var cursor = tagEnd
                guard let title = element("<title", "</title", &cursor, close), !title.isEmpty else { continue }
                cursor = tagEnd
                let summary = element("<desc", "</desc", &cursor, close).flatMap { $0.isEmpty ? nil : String($0.prefix(320)) }
                found[id.lowercased(), default: []].append(
                    Programme(title: title, summary: summary, start: Date(timeIntervalSince1970: begins), end: Date(timeIntervalSince1970: ends)))
            }
            return found
        }

        /// "20261226143000 -0500", with the offset optional.
        func time(_ key: StaticString, _ from: Int, _ to: Int) -> TimeInterval? {
            guard let r = attributeRange(key, from, to), r.count >= 12 else { return nil }
            func number(_ at: Int, _ digits: Int) -> Int? {
                guard at + digits <= r.upperBound else { return nil }
                var n = 0
                for i in at..<at + digits {
                    guard bytes[i] >= 48, bytes[i] <= 57 else { return nil }
                    n = n * 10 + Int(bytes[i] - 48)
                }
                return n
            }
            let s = r.lowerBound
            guard let year = number(s, 4), let month = number(s + 4, 2), let day = number(s + 6, 2),
                  let hour = number(s + 8, 2), let minute = number(s + 10, 2), (1...12).contains(month) else { return nil }
            var seconds = 0, i = s + 12
            if let n = number(i, 2) { seconds = n; i += 2 }
            while i < r.upperBound, bytes[i] == 32 { i += 1 }
            var offset = 0
            if i < r.upperBound, bytes[i] == 43 || bytes[i] == 45, let h = number(i + 1, 2) {
                let colon = i + 3 < r.upperBound && bytes[i + 3] == 58 ? 1 : 0
                offset = (h * 60 + (number(i + 3 + colon, 2) ?? 0)) * (bytes[i] == 45 ? -60 : 60)
            }
            // Days since 1970, by the civil calendar.
            let y = month <= 2 ? year - 1 : year
            let era = y / 400, yoe = y - era * 400
            let doy = (153 * (month + (month > 2 ? -3 : 9)) + 2) / 5 + day - 1
            let days = era * 146097 + yoe * 365 + yoe / 4 - yoe / 100 + doy - 719468
            return TimeInterval(days * 86400 + hour * 3600 + minute * 60 + seconds - offset)
        }

        /// The text of the next `<name …>…</name>`, given as "<name" and "</name"; moves `cursor` past it.
        func element(_ opening: StaticString, _ closing: StaticString, _ cursor: inout Int, _ to: Int) -> String? {
            guard let open = find(opening, cursor, to), let tagEnd = find(">", open, to) else { return nil }
            if bytes[tagEnd - 1] == 0x2f { cursor = tagEnd + 1; return "" }
            guard let close = find(closing, tagEnd, to) else { return nil }
            cursor = close + 2
            return text(tagEnd + 1 ..< close)
        }

        private func text(_ range: Range<Int>) -> String {
            // Most text has nothing around it to trim and no "&" in it, and the bytes show that far quicker than the string does.
            var low = range.lowerBound, high = range.upperBound
            while low < high, bytes[low] == 32 || bytes[low] &- 9 < 5 { low += 1 }
            while high > low, bytes[high - 1] == 32 || bytes[high - 1] &- 9 < 5 { high -= 1 }
            var s = String(decoding: UnsafeRawBufferPointer(rebasing: bytes[low..<high]), as: UTF8.self)
            // Spaces from further up the alphabet, which begin with a byte of their own.
            if low < high, bytes[low] >= 0x80 || bytes[high - 1] >= 0x80 { s = s.trimmingCharacters(in: .whitespacesAndNewlines) }
            if s.hasPrefix("<![CDATA["), s.hasSuffix("]]>") { s = String(s.dropFirst(9).dropLast(3)) }
            guard s.utf8.contains(0x26) else { return s }
            var out = "", rest = Substring(s)
            while let amp = rest.firstIndex(of: "&") {
                out += rest[..<amp]
                rest = rest[amp...]
                guard let semi = rest.prefix(10).firstIndex(of: ";") else { out += "&"; rest = rest.dropFirst(); continue }
                let name = rest[rest.index(after: amp)..<semi]
                let decoded: String?
                switch name {
                case "amp": decoded = "&"
                case "lt": decoded = "<"
                case "gt": decoded = ">"
                case "quot": decoded = "\""
                case "apos": decoded = "'"
                default:
                    let code = name.hasPrefix("#x") || name.hasPrefix("#X") ? UInt32(name.dropFirst(2), radix: 16)
                        : name.hasPrefix("#") ? UInt32(name.dropFirst()) : nil
                    decoded = code.flatMap(Unicode.Scalar.init).map { String(Character($0)) }
                }
                if let decoded { out += decoded; rest = rest[rest.index(after: semi)...] } else { out += "&"; rest = rest.dropFirst() }
            }
            return out + rest
        }
    }
}

/// One block on the guide's timeline. `programme` is nil where nothing is known.
struct GuideCell: Identifiable, Hashable {
    let start: Date
    let end: Date
    let programme: Programme?
    var id: Date { start }

    /// Fills the window edge to edge, so there is always something to move to.
    static func row(_ programmes: [Programme], from: Date, to: Date) -> [GuideCell] {
        var cells: [GuideCell] = []
        var at = from
        for p in programmes where p.end > from && p.start < to {
            var start = max(p.start, at)
            let end = min(p.end, to)
            guard end > start else { continue }
            // A gap of a few minutes would be a sliver nobody can read or aim at.
            if start.timeIntervalSince(at) < 600 { start = at }
            if start > at { cells.append(GuideCell(start: at, end: start, programme: nil)) }
            cells.append(GuideCell(start: start, end: end, programme: p))
            at = end
        }
        if to.timeIntervalSince(at) >= 60 { cells.append(GuideCell(start: at, end: to, programme: nil)) }
        return cells
    }
}
