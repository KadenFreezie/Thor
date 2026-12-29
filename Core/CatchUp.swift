import Foundation

/// When a show from the provider's archive was on.
struct Past: Codable, Hashable {
    let start: Date
    let end: Date
    var length: Int { max(60, Int(end.timeIntervalSince(start))) }
}

/// Playing what has already been on, where the provider keeps it.
enum CatchUp {
    /// Whether a show that began then can still be had.
    static func reaches(_ channel: Playable, _ start: Date, now: Date = Date()) -> Bool {
        guard channel.isLive, let days = channel.archive, days > 0 else { return false }
        return start < now && now.timeIntervalSince(start) < Double(days) * 86_400
    }

    /// A past show as something the player can open. One that is still on goes up to now.
    static func show(_ programme: Programme, on channel: Playable) -> Playable {
        Playable(kind: .movie, streamID: channel.streamID, title: programme.title, subtitle: channel.title, art: channel.art, fileExtension: "ts",
                 rating: nil, source: channel.source, link: channel.link, archive: channel.archive, catchup: channel.catchup,
                 past: Past(start: programme.start, end: programme.end))
    }

    // MARK: Xtream

    /// These servers want the time on their own clock, to the minute, and the length in minutes.
    static func xtream(_ account: Account, id: Int, from start: Date, minutes: Int, zone: TimeZone, ending: String) -> URL? {
        let user = XtreamClient.escape(account.username), pass = XtreamClient.escape(account.password)
        return URL(string: "\(account.server)/timeshift/\(user)/\(pass)/\(max(1, minutes))/\(stamp(start, "yyyy-MM-dd:HH-mm", zone))/\(id).\(ending)")
    }

    private static func stamp(_ date: Date, _ format: String, _ zone: TimeZone) -> String {
        let writer = DateFormatter()
        writer.locale = Locale(identifier: "en_US_POSIX")
        writer.calendar = Calendar(identifier: .gregorian)
        writer.timeZone = zone
        writer.dateFormat = format
        return writer.string(from: date)
    }

    // MARK: M3U

    /// The archive a list gives a channel: how many days, and how to ask for it. `head` holds what the list's first line says for all of them.
    static func marks(_ own: [String: String], _ head: [String: String]) -> (days: Int, way: String)? {
        func mark(_ names: String...) -> String? {
            names.lazy.compactMap { own[$0] ?? head[$0] }.first { !$0.isEmpty }
        }
        let source = mark("catchup-source") ?? ""
        let kind = (mark("catchup", "catchup-type") ?? (source.isEmpty ? own["tvg-rec"] == nil && own["timeshift"] == nil ? "" : "shift" : "default")).lowercased()
        guard !kind.isEmpty, !["0", "no", "false", "none", "disabled"].contains(kind) else { return nil }
        let days = mark("catchup-days", "tvg-rec", "timeshift").flatMap { Int($0) } ?? 7
        return days > 0 ? (days, "\(kind)|\(source)") : nil
    }

    /// The address of a stretch of a channel from an M3U list.
    static func link(_ item: Playable, from start: Date, until end: Date, now: Date = Date(), zone: TimeZone = .current) -> URL? {
        guard let link = item.link, let way = item.catchup else { return nil }
        let parts = way.split(separator: "|", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
        let kind = parts[0], source = parts.count > 1 ? parts[1] : ""
        let from = Int(start.timeIntervalSince1970), length = max(60, Int(end.timeIntervalSince(start)))
        func filled(_ text: String) -> String { fill(text, start: start, end: end, now: now, zone: zone) }
        switch kind {
        case "append": return URL(string: link + filled(source))
        case "shift", "timeshift":
            return URL(string: link + (link.contains("?") ? "&" : "?") + "utc=\(from)&lutc=\(Int(now.timeIntervalSince1970))")
        case "xc": return code(link, start, length, zone)
        case _ where kind.hasPrefix("fs") || kind.hasPrefix("flussonic"):
            guard var address = URLComponents(string: link), let slash = address.path.lastIndex(of: "/") else { return nil }
            let last = address.path[address.path.index(after: slash)...]
            // "…/channel/index.m3u8" or "…/channel/mpegts"
            address.path = String(address.path[...slash]) + "archive-\(from)-\(length)." + (last.hasSuffix("m3u8") ? "m3u8" : "ts")
            return address.url
        default:
            guard !source.isEmpty else { return nil }
            let text = filled(source)
            return URL(string: text.lowercased().hasPrefix("http") ? text : link + text)
        }
    }

    /// An Xtream address that came in a list: "server/live/user/pass/123.ts", or without the "live".
    private static func code(_ link: String, _ start: Date, _ length: Int, _ zone: TimeZone) -> URL? {
        guard let address = URLComponents(string: link) else { return nil }
        var steps = address.path.split(separator: "/").map(String.init)
        guard steps.count >= 3 else { return nil }
        let last = steps.removeLast(), pass = steps.removeLast(), user = steps.removeLast()
        if steps.last == "live" { steps.removeLast() }
        let id = last.split(separator: ".").first.map(String.init) ?? last
        let ending = last.hasSuffix(".m3u8") ? "m3u8" : "ts"
        var next = address
        next.query = nil
        next.path = "/" + (steps + ["timeshift", user, pass, "\((length + 59) / 60)", stamp(start, "yyyy-MM-dd:HH-mm", zone), "\(id).\(ending)"]).joined(separator: "/")
        return next.url
    }

    /// Fills in "${start}", "{utc}", "{duration:60}", "{utc:Y-m-d}" and the like. What isn't known stays as it is.
    static func fill(_ text: String, start: Date, end: Date, now: Date, zone: TimeZone) -> String {
        var out = "", rest = Substring(text)
        while let open = rest.firstIndex(of: "{"), let close = rest[open...].firstIndex(of: "}") {
            let inside = rest[rest.index(after: open)..<close].split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
            var before = rest[..<open]
            if let found = value(inside.first ?? "", inside.count > 1 ? inside[1] : nil, start, end, now, zone) {
                if before.last == "$" { before.removeLast() }
                out += String(before) + found
            } else { out += String(rest[...close]) }
            rest = rest[rest.index(after: close)...]
        }
        return out + String(rest)
    }

    private static func value(_ name: String, _ form: String?, _ start: Date, _ end: Date, _ now: Date, _ zone: TimeZone) -> String? {
        func moment(_ date: Date) -> String {
            guard let form, !form.isEmpty else { return String(Int(date.timeIntervalSince1970)) }
            let letters: [Character: String] = ["Y": "yyyy", "m": "MM", "d": "dd", "H": "HH", "M": "mm", "S": "ss"]
            return form.map { letter in letters[letter].map { stamp(date, $0, zone) } ?? String(letter) }.joined()
        }
        func seconds(_ from: Date, _ to: Date) -> String {
            String(max(0, Int(to.timeIntervalSince(from))) / max(1, form.flatMap { Int($0) } ?? 1))
        }
        switch name {
        case "start", "utc": return moment(start)
        case "end", "utcend": return moment(end)
        case "lutc", "now", "timestamp": return moment(now)
        case "duration": return seconds(start, end)
        case "offset": return seconds(start, now)
        case "Y": return stamp(start, "yyyy", zone)
        case "m": return stamp(start, "MM", zone)
        case "d": return stamp(start, "dd", zone)
        case "H": return stamp(start, "HH", zone)
        case "M": return stamp(start, "mm", zone)
        case "S": return stamp(start, "ss", zone)
        default: return nil
        }
    }
}
