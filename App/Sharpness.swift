import Foundation

/// How sharp channels turned out to be once they played. Names promise more than some of them hold, and many say nothing.
@MainActor
enum Sharpness {
    private static let key = "sharpness", claimsKey = "sharpness.claims", detailKey = "sharpness.detail", packedKey = "sharpness.all2", undatedKey = "sharpness.all"
    private static let flowKey = "sharpness.flow"
    private(set) static var measured = read()

    /// Kept in the app's settings, which a new playlist, a reload and an update all leave alone.
    private static func read() -> Measured {
        let store = UserDefaults.standard
        var lines = store.dictionary(forKey: key) as? [String: Int] ?? [:], found: [String: Int] = [:]
        var days: [String: Int] = [:]
        if let packed = store.dictionary(forKey: packedKey) as? [String: Data] {
            (lines, found, days) = Packed.unpack(packed)
        } else if let packed = store.dictionary(forKey: undatedKey) as? [String: Data] {
            (lines, found, _) = Packed.unpack(packed, bytes: 11)
        }
        // What was kept without a day counts from today, rather than all being looked at again at once.
        let today = Measured.day(Date())
        for id in lines.keys where days[id] == nil { days[id] = today }
        let detail: [String: FineDetail.Evidence] = unpacked(store.data(forKey: detailKey)) ?? [:]
        // What was found before there was a place of its own for it.
        for (id, one) in detail where found[id] == nil { found[id] = one.lines }
        let flows: [String: Flow] = unpacked(store.data(forKey: flowKey)) ?? [:]
        return Measured(lines: lines, claims: store.dictionary(forKey: claimsKey) as? [String: String] ?? [:],
                        stretched: Set(store.stringArray(forKey: "notReal4K") ?? []), detail: detail, found: found, flows: flows, days: days)
    }

    /// tvOS closes an app that keeps more than about a megabyte in its settings, so what can be long is squeezed.
    private static func packed(_ value: some Encodable) -> Data? {
        guard let plain = try? JSONEncoder().encode(value) else { return nil }
        return (try? (plain as NSData).compressed(using: .zlib) as Data) ?? plain
    }

    /// Also reads what was kept before it was squeezed.
    private static func unpacked<T: Decodable>(_ data: Data?) -> T? {
        guard let data else { return nil }
        if let plain = try? JSONDecoder().decode(T.self, from: data) { return plain }
        return (try? (data as NSData).decompressed(using: .zlib)).flatMap { try? JSONDecoder().decode(T.self, from: $0 as Data) }
    }

    private static func saveLines() {
        UserDefaults.standard.set(Packed.pack(lines: measured.lines, found: measured.found, days: measured.days), forKey: packedKey)
        UserDefaults.standard.removeObject(forKey: key)
        UserDefaults.standard.removeObject(forKey: undatedKey)
        UserDefaults.standard.set(measured.claims, forKey: claimsKey)
    }
    /// Goes up when what was measured changes which copy comes first.
    private(set) static var turn = 0

    /// Channels a check got no picture from. They count as gone through, and the next check tries them again.
    private(set) static var silent = Set(UserDefaults.standard.stringArray(forKey: "sharpness.dead") ?? [])

    static func noPicture(_ item: Playable) {
        guard silent.count < 3000, silent.insert(item.id).inserted else { return }
        UserDefaults.standard.set(Array(silent), forKey: "sharpness.dead")
    }

    /// The channel's name, with its 4K or HD corrected where the picture said otherwise.
    static func title(_ item: Playable) -> String { measured.name(item) }

    /// Channels the viewer says only stretch a smaller picture to 4K. Most of the time Thor finds out by itself, see FineDetail.
    static var stretched: Set<String> { measured.stretched }

    static func toggleStretched(_ item: Playable) {
        measured.toggle(item)
        turn += 1
        UserDefaults.standard.set(Array(measured.stretched), forKey: "notReal4K")
        saveLines()
        saveDetail()
    }

    /// What a check the viewer asked for came to.
    static func settle(_ item: Playable, lines: Int, holds: Int) {
        measured.settle(item, lines: lines, holds: holds)
        turn += 1
        UserDefaults.standard.set(Array(measured.stretched), forKey: "notReal4K")
        saveLines()
        saveDetail()
    }

    /// A look into the picture of a channel. Returns whether the channel now counts as something else.
    static func note(_ item: Playable, _ look: FineDetail.Look) -> Bool {
        let changed = measured.note(item, look)
        if changed { turn += 1; saveLines() }
        saveDetail()
        return changed
    }

    private static func saveDetail() { UserDefaults.standard.set(packed(measured.detail), forKey: detailKey) }

    /// Whether a channel counts as less than it is sent as, by the viewer's word or by its picture.
    static func isDenied(_ item: Playable) -> Bool { measured.isDenied(item.id) }

    /// What marking a channel would say: "Not real 4K", or the way back from that.
    static func mark(_ item: Playable) -> String {
        let size = measured.isHD(item.id) ? "HD" : "4K"
        return isDenied(item) ? "Real \(size) after all" : "Not real \(size)"
    }

    /// Whether there is a 4K claim to take back, or one that was taken back.
    static func canMark(_ item: Playable) -> Bool { item.isLive && (isDenied(item) || ["4K", "True 4K"].contains(label(item))) }

    /// Returns whether that was news.
    @discardableResult
    static func note(_ item: Playable, lines: Int) -> Bool {
        let rank = measured.rank(item), lying = measured.lying
        guard measured.note(item, lines: lines) else { return false }
        if measured.rank(item) != rank || measured.lying != lying { turn += 1 }
        saveLines()
        return true
    }

    static func note(_ item: Playable, flow: Flow) -> Bool {
        guard measured.note(item, flow: flow) else { return false }
        UserDefaults.standard.set(packed(measured.flows), forKey: flowKey)
        return true
    }

    static func flow(_ item: Playable) -> Flow? { measured.flows[item.id] }

    /// Brings results along to channels a playlist update gave new numbers. Returns whether there were any.
    static func adopt(_ items: [Playable]) -> Bool {
        guard measured.adopt(items) else { return false }
        turn += 1
        saveLines()
        saveDetail()
        UserDefaults.standard.set(packed(measured.flows), forKey: flowKey)
        return true
    }

    /// "True 4K", "Upscaled", "4K", "1080p", or what the name says. Nil when neither tells.
    static func label(_ item: Playable) -> String? { measured.label(item) }
}
