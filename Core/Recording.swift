import Foundation

/// A show that was recorded, is being recorded or will be.
struct Recording: Codable, Identifiable, Equatable {
    enum State: String, Codable { case planned, running, done, failed }

    let id: String
    var channel: Playable
    var title: String
    /// When the show is on.
    var start: Date
    var end: Date
    /// Minutes more before and after it.
    var lead = 0
    var tail = 0
    var state = State.planned
    var began: Date?
    var ended: Date?
    /// How often it was interrupted.
    var gaps = 0
    /// Why there is nothing to watch.
    var why: String?

    init(id: String = UUID().uuidString, channel: Playable, title: String, start: Date, end: Date, lead: Int = 0, tail: Int = 0) {
        self.id = id
        self.channel = channel
        self.title = title
        self.start = start
        self.end = end
        self.lead = lead
        self.tail = tail
    }

    /// The name only: the folder's address changes with every installed version.
    var file: String { "\(id).ts" }
    var from: Date { start.addingTimeInterval(Double(lead) * -60) }
    var until: Date { end.addingTimeInterval(Double(tail) * 60) }
    var isOpen: Bool { state == .planned || state == .running }

    func isDue(_ now: Date) -> Bool { isOpen && from <= now && now < until }
    func isOver(_ now: Date) -> Bool { isOpen && until <= now }
    /// Watched or not, once it is older than Settings allows. 0 keeps everything.
    func isExpired(days: Int, _ now: Date) -> Bool {
        guard days > 0, !isOpen else { return false }
        return now.timeIntervalSince(ended ?? until) > Double(days) * 86_400
    }

    static let mark = "recording"

    /// What the player opens. `isRecording` tells it from everything a provider has.
    var playable: Playable {
        Playable(kind: .movie, streamID: Self.number(id), title: title, subtitle: channel.title, art: channel.art, fileExtension: "ts", rating: nil, source: Self.mark)
    }

    var programme: Programme { Programme(title: title, summary: nil, start: start, end: end) }

    /// The same number for the same recording, always.
    static func number(_ id: String) -> Int { Int((UInt64(Backup.fingerprint(id), radix: 16) ?? 0) & 0x1F_FFFF_FFFF_FFFF) }
}

extension Playable {
    var isRecording: Bool { source == Recording.mark }
    /// Comes from the provider, so it takes up one of the plan's streams.
    var isStream: Bool { !isRecording && remote == nil }
}
