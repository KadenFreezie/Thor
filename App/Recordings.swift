import SwiftUI

/// What was recorded, what is being recorded, and what is still to come. Goes on for as long as Thor is on screen:
/// tvOS stops everything an app does once it isn't.
@MainActor @Observable
final class Recordings {
    private(set) var list: [Recording]
    /// The recording whose turn it is while something else is being watched, on a plan with too few streams.
    var asking: Recording?
    /// What somebody wants to watch, and the recording that stands in its way.
    var blocked: (recording: Recording, then: () -> Void)?

    /// One download for each channel, however many recordings want it.
    @ObservationIgnored private var feeds: [String: LiveRecorder] = [:]
    @ObservationIgnored private var retried: [String: Date] = [:]
    @ObservationIgnored private var askedAt = Date.distantPast
    /// The Apple TV is kept awake for a recording.
    @ObservationIgnored private var awake = false
    /// Those that were allowed to change the channel, or not.
    @ObservationIgnored private var allowed: Set<String> = []

#if os(tvOS)
    private static let device = "The Apple TV"
#else
    private static let device = "This device"
#endif
    static let folder: URL = {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first ?? FileManager.default.temporaryDirectory
        return caches.appendingPathComponent("recordings", isDirectory: true)
    }()
    private static let key = "recordings"
    /// Left free, or the Apple TV starts deleting things by itself.
    private static let spare: Int64 = 2 << 30

    init() {
        let saved = UserDefaults.standard.data(forKey: Self.key).flatMap { try? JSONDecoder().decode([Recording].self, from: $0) } ?? []
        list = saved.map { one in
            guard one.state == .done, Self.size(of: one) == 0 else { return one }
            var gone = one
            gone.state = .failed
            gone.why = "\(Recordings.device) needed the space and deleted it"
            return gone
        }
    }

    // MARK: Looking

    static func url(of one: Recording) -> URL { folder.appendingPathComponent(one.file) }
    static func size(of one: Recording) -> Int64 {
        ((try? FileManager.default.attributesOfItem(atPath: url(of: one).path))?[.size] as? NSNumber)?.int64Value ?? 0
    }
    static var free: Int64 {
        ((try? FileManager.default.attributesOfFileSystem(forPath: NSHomeDirectory()))?[.systemFreeSize] as? NSNumber)?.int64Value ?? 0
    }

    var running: [Recording] { list.filter { $0.state == .running } }
    var planned: [Recording] { list.filter { $0.state == .planned }.sorted { $0.from < $1.from } }
    var finished: [Recording] { list.filter { !$0.isOpen }.sorted { $0.start > $1.start } }
    var watchable: [Recording] { finished.filter { $0.state == .done } }
    var isBusy: Bool { !feeds.isEmpty }

    /// The one of this show, if it is planned or running.
    func open(_ channel: Playable, _ start: Date) -> Recording? { list.first { $0.isOpen && $0.channel.id == channel.id && $0.start == start } }
    func running(on channel: Playable) -> Recording? { list.first { $0.state == .running && $0.channel.id == channel.id } }

    /// How many of a playlist's streams go to recordings.
    func streams(of source: String?) -> Int { list.reduce(into: Set<String>()) { if $1.channel.source == source, feeds[$1.channel.id] != nil { $0.insert($1.channel.id) } }.count }
    /// The download of a channel, for watching along.
    func feed(of channel: Playable) -> LiveRecorder? { feeds[channel.id].flatMap { $0.state == .failed || $0.state == .unsuited ? nil : $0 } }

    func file(for item: Playable) -> URL? {
        list.first { $0.playable.streamID == item.streamID }.map(Self.url)
    }

    // MARK: Commands

    func record(_ channel: Playable, _ programme: Programme?, _ app: AppModel) {
        let now = Date()
        if let programme, open(channel, programme.start) != nil { return }
        if programme == nil, running(on: channel) != nil { return }
        let early = app.preferences.recordEarly, late = app.preferences.recordLate
        // Without a guide nobody knows when it ends, so it stops after three hours.
        let one = programme.map { Recording(channel: channel, title: $0.title, start: $0.start, end: $0.end, lead: early, tail: late) }
            ?? Recording(channel: channel, title: channel.title, start: now, end: now.addingTimeInterval(3 * 3600))
        list.append(one)
        // Asked for just now, so there is nothing to ask about.
        if one.from <= now { allowed.insert(one.id) }
        save()
        testLog("Recording: \(one.from <= now ? "now" : "planned"), \(Int(one.until.timeIntervalSince(max(now, one.from)) / 60)) minutes")
        check(app)
    }

    /// Ends one that is running and keeps what there is, or calls off one that is planned.
    func stop(_ id: String) {
        guard let one = list.first(where: { $0.id == id }) else { return }
        if one.state == .running { finish(id) } else if one.state == .planned { list.removeAll { $0.id == id }; save() }
    }

    func delete(_ id: String) {
        guard let one = list.first(where: { $0.id == id }) else { return }
        if one.state == .running { finish(id) }
        try? FileManager.default.removeItem(at: Self.url(of: one))
        list.removeAll { $0.id == id }
        save()
    }

    func deleteAll() { for one in finished { delete(one.id) } }

    func answer(_ record: Bool, _ app: AppModel) {
        guard let one = asking else { return }
        asking = nil
        if record { allowed.insert(one.id); check(app) } else { stop(one.id) }
    }

    // MARK: Keeping on

    /// Asked every few seconds while Thor is on screen.
    func check(_ app: AppModel) {
        guard !Demo.isOn else { return }
        let now = Date()
        for one in list where one.isExpired(days: app.preferences.recordKeep, now) { delete(one.id) }
        for one in list where one.isOver(now) {
            if one.state == .running { finish(one.id) } else { fail(one.id, "Thor wasn't open at the time, or something else was using your plan's stream") }
        }
        if asking.map({ mine in !list.contains { $0.id == mine.id && $0.isOpen } }) ?? false { asking = nil }
        if asking != nil, now.timeIntervalSince(askedAt) > 30 { answer(true, app) }
        for one in list where one.isDue(now) { tend(one, app, now) }
        // An Apple TV that goes to sleep stops recording.
        if isBusy { UIApplication.shared.isIdleTimerDisabled = true } else if awake, app.playing == nil { UIApplication.shared.isIdleTimerDisabled = false }
        awake = isBusy
    }

    private func tend(_ one: Recording, _ app: AppModel, _ now: Date) {
        if let feed = feeds[one.channel.id] {
            if feed.isSpoiled(one.id) { finish(one.id, why: "\(Recordings.device) is full"); return }
            switch feed.state {
            case .unsuited:
                fail(one.id, "This channel comes in a form Thor can't record")
                return
            case .failed:
                feeds[one.channel.id] = nil
                feed.endCopy(for: one.id)
            case .opening, .recording:
                if one.state == .planned { begin(one, feed) }
                if Self.free < Self.spare / 2 { finish(one.id, why: "\(Recordings.device) is full") }
                return
            }
        }
        // One that hangs up is asked again, but not all the time.
        if let last = retried[one.channel.id], now.timeIntervalSince(last) < 12 { return }
        guard Self.free > Self.spare else { fail(one.id, "\(Recordings.device) is too full to record"); return }
        guard app.canRecord(one.channel) else {
            // Other recordings have all the streams there are. This one starts when they end.
            if let most = app.streamLimit(one.channel), most > 0, streams(of: one.channel.source) >= most { return }
            // The small picture in the guide is nobody's evening.
            guard !allowed.contains(one.id), app.playing != nil else { makeWay(one, app); return }
            if asking == nil { asking = one; askedAt = now }
            return
        }
        start(one, app)
    }

    /// Opens the channel for a recording.
    private func start(_ one: Recording, _ app: AppModel) {
        retried[one.channel.id] = Date()
        guard let url = app.recordURL(one.channel) else { fail(one.id, "This channel comes in a form Thor can't record"); return }
        guard let feed = LiveRecorder(url, watched: false, limit: min(512 << 20, LiveRecorder.room())) else { fail(one.id, "\(Recordings.device) is too full to record"); return }
        feeds[one.channel.id] = feed
        begin(one, feed)
    }

    private func begin(_ one: Recording, _ feed: LiveRecorder) {
        try? FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
        feed.copy(to: Self.url(of: one), for: one.id)
        change(one.id) {
            if $0.state == .running { $0.gaps += 1 } else { $0.began = Date() }
            $0.state = .running
        }
    }

    /// Whoever is watching gets the picture from the recording from now on, or has to change to its channel.
    private func makeWay(_ one: Recording, _ app: AppModel) {
        let channel = one.channel
        if let player = app.player, player.item.isStream, player.item.source == channel.source {
            let same = player.item.id == channel.id
            if same, let feed = player.lend() {
                // It is being kept for going back in already, so nothing has to stop.
                feeds[channel.id] = feed
                begin(one, feed)
                return
            }
            player.makeWay()
            open(one, app) { if same { player.goOn() } else { app.play([channel], at: 0) } }
            return
        }
        // Several pictures at once: there is no telling which of them should go.
        if app.playing?.multi == true { fail(one.id, "Multiview was using all of your plan's streams"); return }
        let shown = app.preview?.entry
        app.dropCarried()
        app.preview?.end()
        open(one, app) { if let shown, shown.id == channel.id, app.playing == nil { app.preview?.play(shown, app: app) } }
    }

    /// Opens the channel once the provider has noticed that the last stream ended. `then` finds it running.
    private func open(_ one: Recording, _ app: AppModel, then: @escaping () -> Void) {
        retried[one.channel.id] = Date()
        Task {
            try? await Task.sleep(for: .seconds(1.2))
            if list.contains(where: { $0.id == one.id && $0.isOpen }), feeds[one.channel.id] == nil { start(one, app) }
            then()
        }
    }

    private func finish(_ id: String, why: String? = nil) {
        guard let one = list.first(where: { $0.id == id }) else { return }
        release(one)
        let empty = Self.size(of: one) < 1 << 20
        change(id) {
            $0.state = empty ? .failed : .done
            $0.ended = Date()
            $0.why = empty ? why ?? "Nothing came from the channel" : why
        }
        if empty { try? FileManager.default.removeItem(at: Self.url(of: one)) }
        testLog("Recording: ended, \(Self.size(of: one) >> 20) MB, \(one.gaps) gaps\(why.map { ", " + $0 } ?? "")")
    }

    private func fail(_ id: String, _ why: String) {
        guard let one = list.first(where: { $0.id == id }) else { return }
        if one.state == .running { finish(id, why: why); return }
        release(one)
        change(id) { $0.state = .failed; $0.ended = Date(); $0.why = why }
        testLog("Recording: failed, \(why)")
    }

    /// The channel goes on if somebody is watching it, or if another recording needs it.
    private func release(_ one: Recording) {
        feeds[one.channel.id]?.endCopy(for: one.id)
        if !list.contains(where: { $0.id != one.id && $0.state == .running && $0.channel.id == one.channel.id }) { feeds[one.channel.id] = nil }
        allowed.remove(one.id)
        if asking?.id == one.id { asking = nil }
    }

    private func change(_ id: String, _ edit: (inout Recording) -> Void) {
        guard let i = list.firstIndex(where: { $0.id == id }) else { return }
        edit(&list[i])
        save()
    }

    private func save() {
        guard !Demo.isOn, let data = try? JSONEncoder().encode(list) else { return }
        UserDefaults.standard.set(data, forKey: Self.key)
    }
}

extension AppModel {
    /// What a playlist's plan has left beside its recordings. Where nobody says how many streams there are, one is assumed.
    func streamsLeft(_ item: Playable) -> Int { (streamLimit(item) ?? 1) - recordings.streams(of: item.source) }

    /// Whether a recording can open its channel without getting in the way of what is on.
    func canRecord(_ channel: Playable) -> Bool {
        func same(_ item: Playable?) -> Bool { item.map { $0.isStream && $0.source == channel.source } ?? false }
        let watching = playing?.multi == true ? 2 : same(player?.item) || same(carried?.item) || same(preview?.entry) ? 1 : 0
        return streamsLeft(channel) > watching
    }

    /// The recording that keeps something from being watched.
    func recordingInTheWay(of item: Playable) -> Recording? {
        guard item.isStream, let most = streamLimit(item), most > 0, recordings.streams(of: item.source) >= most, recordings.feed(of: item) == nil else { return nil }
        return recordings.running.first { $0.channel.source == item.source }
    }
}

/// The two questions that come with recording on a plan with one stream.
struct RecordingAlerts: ViewModifier {
    let active: Bool
    @Environment(AppModel.self) private var model

    func body(content: Content) -> some View {
        let recordings = model.recordings
        content
            .alert("Record \(recordings.asking?.title ?? "")?", isPresented: Binding(get: { active && recordings.asking != nil }, set: { _ in })) {
                Button("Record") { recordings.answer(true, model) }
                Button("Don't record", role: .cancel) { recordings.answer(false, model) }
            } message: {
                Text("Your plan has no stream to spare, so this changes to \(recordings.asking?.channel.title ?? "its channel"). It starts by itself in 30 seconds.")
            }
            .alert("Stop recording?", isPresented: Binding(get: { active && recordings.blocked != nil }, set: { if !$0 { recordings.blocked = nil } })) {
                Button("Stop and watch", role: .destructive) {
                    guard let (recording, then) = recordings.blocked else { return }
                    recordings.stop(recording.id)
                    Task {
                        // The alert has to be gone before the player can open.
                        try? await Task.sleep(for: .seconds(0.6))
                        then()
                    }
                }
                Button("Keep recording", role: .cancel) {}
            } message: {
                Text("\(recordings.blocked?.recording.title ?? "") is using your plan's only free stream. What was recorded so far is kept.")
            }
    }
}
