import Foundation

/// Finds channels by name, and programmes by title across the whole guide.
/// Everything is lowered and laid end to end once, so each search is a plain byte scan.
struct GuideSearch {
    struct Hit: Identifiable, Hashable {
        let channel: Playable
        let programme: Programme
        var id: String { "\(channel.id)|\(programme.start.timeIntervalSince1970)" }
    }

    struct Result: Equatable {
        var channels: [Playable] = []
        var now: [Hit] = []
        var later: [Hit] = []
        var isEmpty: Bool { channels.isEmpty && now.isEmpty && later.isEmpty }
    }

    private struct Listing { let programme: Programme; let from: Int; let to: Int; let owner: Int }

    private let channels: [Playable]
    var isEmpty: Bool { channels.isEmpty }
    private let names: [[UInt8]]
    private let owners: [[Int]]
    private let listings: [Listing]
    private let text: [UInt8]

    /// Earlier guides win where several cover the same channel.
    init(channels: [Playable], guides: [GuideFile]) {
        self.channels = channels
        names = channels.map { Array(GuideFile.plain($0.title).utf8) }
        var holders: [String: [Int]] = [:]
        for (i, channel) in channels.enumerated() {
            let own = channel.guideID?.lowercased(), simple = GuideFile.simplify(channel.title)
            for (g, guide) in guides.enumerated() {
                guard let id = own.flatMap({ guide.channels[$0] == nil ? nil : $0 }) ?? guide.names[simple] else { continue }
                holders["\(g)|\(id)", default: []].append(i)
                break
            }
        }
        var owners: [[Int]] = [], listings: [Listing] = [], text: [UInt8] = []
        for (key, held) in holders {
            let cut = key.firstIndex(of: "|")!
            let guide = guides[Int(key[..<cut])!]
            for p in guide.channels[String(key[key.index(after: cut)...])] ?? [] {
                let from = text.count
                text.append(contentsOf: GuideFile.plain(p.title).utf8)
                listings.append(Listing(programme: p, from: from, to: text.count, owner: owners.count))
            }
            owners.append(held)
        }
        self.owners = owners
        self.listings = listings
        self.text = text
    }

    func find(_ query: String, now: Date = Date(), shift: Int = 0, favourites: Set<String> = [], limit: Int = 40,
              only: ((Playable) -> Bool)? = nil) -> Result {
        let words = GuideFile.plain(query).split(separator: " ").map { Array($0.utf8) }
        guard !words.isEmpty else { return Result() }
        var result = Result()

        let whole = Array(GuideFile.simplify(query).utf8)
        var named: [(rank: Int, index: Int)] = []
        for (i, name) in names.enumerated() where (only?(channels[i]) ?? true) && name.withUnsafeBytes({ Self.has($0, words) }) {
            let simple = Array(GuideFile.simplify(channels[i].title).utf8)
            let rank = (simple == whole ? 0 : simple.starts(with: whole) ? 2 : 4) + (favourites.contains(channels[i].id) ? 0 : 1)
            named.append((rank, i))
        }
        result.channels = named.sorted { ($0.rank, $0.index) < ($1.rank, $1.index) }.prefix(limit).map { channels[$0.index] }

        // Which channels carry each programme, of those that are asked for.
        let owners = only.map { keep in self.owners.map { $0.filter { keep(channels[$0]) } } } ?? self.owners
        // The guide's own clock may run early or late.
        let clock = now.addingTimeInterval(TimeInterval(-shift * 3600))
        var found: [Listing] = []
        text.withUnsafeBytes { all in
            for l in listings where l.programme.end > clock && l.to > l.from && !owners[l.owner].isEmpty {
                if Self.has(UnsafeRawBufferPointer(rebasing: all[l.from..<l.to]), words) { found.append(l) }
            }
        }
        // Of a channel's copies: a favourite first, then the sharpest.
        func score(_ i: Int) -> Int {
            (favourites.contains(channels[i].id) ? 10 : 0) + (["4K": 3, "FHD": 2, "HD": 1][Quality.of(channels[i].title) ?? ""] ?? 0)
        }
        func hit(_ l: Listing) -> Hit? {
            guard let best = owners[l.owner].max(by: { (score($0), -$0) < (score($1), -$1) }) else { return nil }
            return Hit(channel: channels[best], programme: l.programme.shifted(hours: shift))
        }
        // A vague word matches half the guide, so only what will be shown is worked out in full.
        let liked = owners.map { $0.contains { favourites.contains(channels[$0].id) } }
        result.now = found.filter { $0.programme.start <= clock }
            .sorted { a, b in
                if liked[a.owner] != liked[b.owner] { return liked[a.owner] }
                return (a.programme.start, owners[a.owner].first ?? 0) < (b.programme.start, owners[b.owner].first ?? 0)
            }
            .prefix(limit).compactMap(hit)
        var later = found.filter { $0.programme.start > clock }.map { (at: $0.programme.start.timeIntervalSince1970, place: owners[$0.owner].first ?? 0, listing: $0) }
        if later.count > 4000 {
            // Everything beyond the first few hundred by time can go before sorting properly.
            let cut = later.map(\.at).sorted()[400]
            later.removeAll { $0.at > cut }
        }
        result.later = later.sorted {
            if $0.at != $1.at { return $0.at < $1.at }
            return liked[$0.listing.owner] != liked[$1.listing.owner] ? liked[$0.listing.owner] : $0.place < $1.place
        }
        .prefix(limit).compactMap { hit($0.listing) }
        return result
    }

    private static func has(_ text: UnsafeRawBufferPointer, _ words: [[UInt8]]) -> Bool {
        guard let base = text.baseAddress else { return false }
        return words.allSatisfy { memmem(base, text.count, $0, $0.count) != nil }
    }
}
