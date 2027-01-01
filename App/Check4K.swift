import SwiftUI
import ThorEngine

/// Goes through channels and looks what they hold: those that promise 4K, or every one of them.
/// As many at once as the plan allows, up to three, and one by one on a plan that allows no more.
@MainActor @Observable
final class Check4K {
    enum Stage: Equatable { case ready, running, over(String) }
    enum Outcome { case real, stretched, fullHD, smaller, unsure, silent }

    /// One stream of its own, and the channel in it.
    @MainActor @Observable
    final class Lane: Identifiable {
        fileprivate(set) var player: EnginePlayer
        fileprivate(set) var now: Playable?
        fileprivate(set) var showsPicture = false
        @ObservationIgnored fileprivate let watch = DetailWatch()
        init(_ player: EnginePlayer) { self.player = player }
    }

    private(set) var stage = Stage.ready
    /// Nil while the channels are still being gathered.
    private(set) var channels: [Playable]?
    private(set) var outcomes: [String: Outcome] = [:]
    private(set) var again = false
    private(set) var note: String?
    /// Seconds.
    private(set) var left: Double?

    private(set) var lanes: [Lane] = []
    /// How many channels are open at once.
    private(set) var width = 1
    @ObservationIgnored private var work: Task<Void, Never>?
    @ObservationIgnored private var began = Date()
    @ObservationIgnored private var waiting: [Playable] = []
    /// Those without a picture while others were open too: the provider may have refused them.
    @ObservationIgnored private var crowded: [Playable] = []
    @ObservationIgnored private var quiet = 0
    /// Without a picture since the last channel that had one. Not written down as dead until another one answers:
    /// a provider that wants a break refuses good channels too.
    @ObservationIgnored private var doubted: [Playable] = []
    @ObservationIgnored private var retried: Set<String> = []
    @ObservationIgnored private var seen: [String: Date] = [:]
    @ObservationIgnored private var done = 0
    @ObservationIgnored private var all = false

    /// Seconds for a channel, give or take: one that says 4K, and any other.
    private static let each = 12.0, plain = 4.0
    /// A second look comes after any break for advertisements.
    private static let apart: TimeInterval = 250

    private struct Halt: Error { let words: String }

    func count(_ outcome: Outcome) -> Int { outcomes.values.reduce(0) { $0 + ($1 == outcome ? 1 : 0) } }
    private(set) var guess = 0.0

    /// For 4K: those that say so by their name or their group, or were seen to be sent that large.
    /// For all: every channel whose size isn't known yet, and the 4K ones still in doubt. What is known already is left out.
    func gather(_ app: AppModel, all everything: Bool) async {
        guard channels == nil else { return }
        all = everything
        let list = (try? await app.channels(nil)) ?? [], groups = (try? await app.categories(.live)) ?? []
        let liked = Set(app.library.favourites.map(\.id)), measured = Sharpness.measured
        let found = await Task.detached(priority: .userInitiated) { () -> (list: [Playable], promising: Int) in
            let promising = Set(groups.filter { Quality.of($0.name) == "4K" }.map(\.id))
            func says4K(_ one: Playable) -> Bool { Quality.of(one.title) == "4K" || one.group.map(promising.contains) ?? false }
            let open = list.filter { one in
                guard one.isLive, !measured.stretched.contains(one.id) else { return false }
                if let lines = measured.lines[one.id] { return lines >= 2000 && measured.isOpen(one.id) }
                return everything || says4K(one) && measured.isOpen(one.id)
            }
            return (open.filter { liked.contains($0.id) } + open.filter { !liked.contains($0.id) }, open.count(where: says4K))
        }.value
        let usable = found.list.filter { !EngineMemory.needsVLC($0.id) }
        width = Self.room(for: usable, app)
        guess = (Double(found.promising) * Self.each + Double(max(0, usable.count - found.promising)) * Self.plain) / Double(width)
        channels = usable
    }

    /// The fewest streams any of the playlists has to spare, and no more than three: the Apple TV has to decode them all.
    private static func room(for list: [Playable], _ app: AppModel) -> Int {
        var samples: [String: Playable] = [:]
        for one in list where samples[one.source ?? ""] == nil { samples[one.source ?? ""] = one }
        return min(max(samples.values.map { app.streamsLeft($0) }.min() ?? 1, 1), 3)
    }

    func start(_ app: AppModel) {
        guard stage == .ready, let list = channels, !list.isEmpty else { return }
        var made: [Lane] = []
        for _ in 0..<min(width, list.count) { if let player = EnginePlayer() { made.append(Lane(player)) } }
        guard !made.isEmpty else { stage = .over("AetherEngine didn't start."); return }
        lanes = made
        width = made.count
        stage = .running
        began = Date()
        waiting = list
        // Whatever still runs takes up the plan's stream.
        app.preview?.end()
        app.dropCarried()
        StereoSound.use(false)
        for lane in made { lane.player.volume = 0 }
        UIApplication.shared.isIdleTimerDisabled = true
        testLog("Check: \(list.count) channels, \(width) at a time")
        work = Task { [weak self] in
            do {
                try await self?.go(app)
                self?.finish("That's all of them.", app)
            } catch let halt as Halt {
                self?.finish(halt.words, app)
            } catch {}
        }
    }

    /// What was found until now stays.
    func stop(_ app: AppModel, _ words: String = "Stopped. What was found is kept, and next time Thor goes on from here.") {
        guard stage == .running else { return }
        work?.cancel()
        finish(words, app)
    }

    private func finish(_ words: String, _ app: AppModel) {
        guard stage == .running else { return }
        work = nil
        close()
        note = nil
        left = nil
        stage = .over(words)
        UIApplication.shared.isIdleTimerDisabled = app.recordings.isBusy
        testLog("Check: \(count(.real)) real 4K, \(count(.stretched)) stretched, \(count(.fullHD)) 1080p, \(count(.smaller)) smaller, \(count(.unsure)) not sure, \(count(.silent)) without a picture")
    }

    private func close() {
        for lane in lanes {
            lane.player.stop()
            lane.player.view.removeFromSuperview()
        }
        lanes = []
    }

    private func go(_ app: AppModel) async throws {
        let list = waiting
        try await withThrowingTaskGroup(of: Void.self) { group in
            for (i, lane) in lanes.enumerated() {
                group.addTask { @MainActor [weak self] in
                    guard let self else { return }
                    try await self.work(lane, at: i, app)
                }
            }
            // The first to give up takes the others with it.
            for try await _ in group {}
        }
        // One at a time from here: those that may have been refused, and those to look at again.
        waiting += crowded
        crowded = []
        width = 1
        for lane in lanes.dropFirst() {
            lane.player.stop()
            lane.player.view.removeFromSuperview()
        }
        lanes = Array(lanes.prefix(1))
        guard let lane = lanes.first else { return }
        quiet = 0
        try await work(lane, at: 0, app)
        // Those at the very end, if anything answered at all.
        if outcomes.values.contains(where: { $0 != .silent }) { for dead in doubted { record(dead, .silent) } }
        doubted = []
        // A stretched picture may have been an advertisement, so those are looked at twice before Thor says so.
        let twice = list.filter(doubtful)
        again = true
        for (i, one) in twice.enumerated() {
            left = Double(twice.count - i) * Self.each
            while let first = seen[one.id], Date().timeIntervalSince(first) < Self.apart {
                lane.now = nil
                lane.showsPicture = false
                note = "A second look follows in \(Int(Self.apart - Date().timeIntervalSince(first)) / 60 + 1) min, in case it was an advertisement"
                try await Task.sleep(for: .seconds(5))
            }
            note = nil
            let second = try await visit(one, lane, app)
            if second != .silent { outcomes[one.id] = second }
        }
    }

    private func work(_ lane: Lane, at place: Int, _ app: AppModel) async throws {
        while place < width, !waiting.isEmpty {
            try Task.checkCancellation()
            let one = waiting.removeFirst()
            let outcome = try await visit(one, lane, app)
            guard outcome == .silent else {
                quiet = 0
                // The connection works, so those before it really had nothing to show.
                if width == 1 {
                    for dead in doubted { record(dead, .silent) }
                    doubted = []
                }
                record(one, outcome)
                continue
            }
            quiet += 1
            if width > 1 {
                crowded.append(one)
                // The plan allows fewer than it says. Dead channels alone don't come to this.
                if quiet >= 5 || crowded.count >= 4 && crowded.count > done {
                    testLog("Check: one at a time from here")
                    width = 1
                    quiet = 0
                    waiting.insert(contentsOf: crowded, at: 0)
                    crowded = []
                }
                continue
            }
            doubted.append(one)
            guard quiet % 5 == 0 else { continue }
            if quiet >= 40 { throw Halt(words: "Many channels in a row sent no picture, so Thor stopped. Your provider may want a break: try again later.") }
            try await rest(lane, quiet == 5 ? 20 : 60)
            let again = doubted.filter { retried.insert($0.id).inserted }
            doubted.removeAll { one in again.contains { $0.id == one.id } }
            waiting.insert(contentsOf: again, at: 0)
        }
        lane.now = nil
        lane.showsPicture = false
    }

    /// Gives the provider a break, and starts over with a new player in case the old one is what's stuck.
    private func rest(_ lane: Lane, _ seconds: Int) async throws {
        testLog("Check: no picture from several in a row, waiting \(seconds) s")
        lane.now = nil
        lane.showsPicture = false
        lane.player.stop()
        note = "Several channels in a row sent no picture. Waiting \(seconds) seconds, then trying them again."
        try await Task.sleep(for: .seconds(seconds))
        note = nil
        guard let fresh = EnginePlayer() else { return }
        fresh.volume = 0
        lane.player.view.removeFromSuperview()
        lane.player = fresh
    }

    private func record(_ one: Playable, _ outcome: Outcome) {
        outcomes[one.id] = outcome
        if outcome == .silent { Sharpness.noPicture(one) }
        seen[one.id] = Date()
        done += 1
        let pace = Date().timeIntervalSince(began) / Double(done)
        left = pace * Double(max(0, (channels?.count ?? 0) - done))
    }

    private func doubtful(_ one: Playable) -> Bool {
        outcomes[one.id] == .unsure && Sharpness.measured.detail[one.id].map { $0.coarse > $0.fine && $0.isReal == nil } ?? false
    }

    private func visit(_ one: Playable, _ lane: Lane, _ app: AppModel) async throws -> Outcome {
        guard app.streamsLeft(one) >= 1 else { throw Halt(words: "A recording needs your provider's stream. Go on once it's done.") }
        guard let url = app.streamURL(one, attempt: 0) else { return .silent }
        lane.now = one
        lane.showsPicture = false
        var plan = PlayerModel.plan(one, app, matching: false, soundDelay: 0)
        plan.rewind = nil
        plan.secondary = true
        lane.player.open(url, plan)
        let outcome = try await judge(one, lane, app)
        lane.player.rest()
        lane.showsPicture = false
        // Some providers count a stream for a moment after it ended.
        try await Task.sleep(for: .seconds(1))
        return outcome
    }

    private func judge(_ one: Playable, _ lane: Lane, _ app: AppModel) async throws -> Outcome {
        let player = lane.player, opened = Date()
        var lines = 0
        while lines == 0 {
            try await Task.sleep(for: .milliseconds(200))
            let status = player.status
            if case .failed(let reason) = status.state {
                testLog("Check: no picture from \(one.title): \(reason)")
                return .silent
            }
            if status.state == .paused { player.play() }
            if status.hasPicture { lines = status.height }
            if Date().timeIntervalSince(opened) > 12 { break }
        }
        guard lines > 0 else {
            testLog("Check: no picture from \(one.title) in 12 s, \(player.status.state)")
            return .silent
        }
        lane.showsPicture = true
        app.saw(one, lines: lines)
        guard lines >= 2000 else { return lines >= 1000 ? .fullHD : .smaller }
        try await Task.sleep(for: .seconds(1))
        var missed = 0
        let looking = Date()
        // Looked at often, and left as soon as it is clear. A still scene counts once however often it is seen.
        repeat {
            if await lane.watch.look(player, one, app) == nil { missed += 1 }
            try Task.checkCancellation()
            if let real = Sharpness.measured.detail[one.id]?.isReal { return real ? .real : .stretched }
            // Dolby Vision can't be looked into.
            if missed >= 2 { break }
            try await Task.sleep(for: .seconds(1.5))
        } while Date().timeIntervalSince(looking) < 12
        return .unsure
    }
}

struct Check4KScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var phase
    @State private var check = Check4K()

    var body: some View {
        ZStack {
            Glow(left: Theme.glowCool, right: Theme.glowWarm)
            HStack(spacing: 90) {
                picture
                VStack(alignment: .leading, spacing: 34) {
                    Text(model.checkingAll ? "Check all channels" : "Check 4K channels").font(.system(size: 54, weight: .bold))
                    Text(words).font(.system(size: 27)).foregroundStyle(Theme.secondary).fixedSize(horizontal: false, vertical: true)
                    if check.stage != .ready { results }
                    // One button all along, so that the highlight stays where it is.
                    Button(action: press) { Text(label) }.buttonStyle(PillStyle(primary: true))
                }
                .frame(width: 640, alignment: .leading)
            }
        }
        .onExitCommand(perform: close)
        .task { await check.gather(model, all: model.checkingAll) }
        .onDisappear { check.stop(model) }
        .onChange(of: phase) { _, now in if now == .background { check.stop(model) } }
    }

    private var picture: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous)
        return VStack(alignment: .leading, spacing: 24) {
            ZStack {
                Color.black
                HStack(spacing: 8) {
                    ForEach(check.lanes) { lane in
                        VideoSurface(view: lane.player.view)
                            .id(ObjectIdentifier(lane.player))
                            .aspectRatio(16 / 9, contentMode: .fit)
                            .opacity(lane.showsPicture ? 1 : 0)
                    }
                }
                if check.stage != .running || !check.lanes.contains(where: { $0.showsPicture }) {
                    Image(systemName: "4k.tv").font(.system(size: 110)).foregroundStyle(Theme.faint)
                }
            }
            .frame(width: 880, height: 495)
            .clipShape(shape)
            .overlay(shape.strokeBorder(Theme.hairline, lineWidth: 2))
            Group {
                Text(check.note ?? now).font(.system(size: 30, weight: .semibold))
                ProgressLine(value: progress, height: 8).opacity(check.stage == .ready ? 0 : 1)
                Text(pace).font(.system(size: 24)).foregroundStyle(Theme.faint)
            }
            .lineLimit(1)
        }
        .frame(width: 880)
    }

    private var now: String {
        let titles = check.lanes.compactMap { $0.now?.title }
        return titles.isEmpty ? " " : titles.joined(separator: " · ")
    }

    private var results: some View {
        VStack(alignment: .leading, spacing: 14) {
            line("Real 4K", check.count(.real))
            line("Stretched to 4K", check.count(.stretched))
            line("4K, not sure yet", check.count(.unsure))
            line("1080p", check.count(.fullHD))
            line("720p or SD", check.count(.smaller))
            line("No picture", check.count(.silent))
        }
        .font(.system(size: 28, weight: .semibold))
    }

    private func line(_ name: String, _ count: Int) -> some View {
        HStack {
            Text(name).foregroundStyle(Theme.secondary)
            Spacer()
            Text("\(count)").monospacedDigit()
        }
    }

    private var total: Int { check.channels?.count ?? 0 }
    private var progress: Double { total == 0 ? 0 : Double(check.outcomes.count) / Double(total) }

    private var words: String {
        switch check.stage {
        case .ready:
            if Demo.isOn { return "The demo has no channels to check." }
            let whole = model.checkingAll
            guard let channels = check.channels else { return whole ? "Looking for your channels…" : "Looking for your 4K channels…" }
            if channels.isEmpty { return whole ? "There is nothing to check: every channel's resolution is known." : "There is nothing to check. Every channel that says 4K was looked at in the last 30 days, or you have none." }
            let which = channels.count == 1 ? "the one channel" : "each of the \(channels.count) channels"
            let what = whole ? "for a moment and notes its true resolution. 4K ones get a closer look, for stretched pictures" : "that should be 4K for a few seconds, and looks whether the picture has more detail than HD"
            let at = check.width > 1 ? " \(check.width) at a time, as your plan allows." : ""
            return "Thor opens \(which) \(what).\(at) Your favorites come first. It takes about \(minutes(check.guess)), and longer where a second look is needed. You can stop at any time."
        case .running: return check.again ? "Looking once more at those that seem stretched." : "Nothing else plays from your provider meanwhile. Keep Thor open."
        case .over(let words): return words
        }
    }

    private var pace: String {
        guard check.stage == .running else { return " " }
        let done = "\(check.outcomes.count) of \(total)"
        return check.outcomes.count < 3 ? done : done + (check.left.map { " · about \(minutes($0)) left" } ?? "")
    }

    private func minutes(_ seconds: Double) -> String {
        let all = max(1, Int((seconds / 60).rounded(.up)))
        return all < 90 ? "\(all) min" : "\((all + 30) / 60) hours"
    }

    private var canStart: Bool { !Demo.isOn && total > 0 }

    private var label: String {
        switch check.stage {
        case .ready: return canStart ? "Start" : "Close"
        case .running: return "Stop"
        case .over: return "Done"
        }
    }

    private func press() {
        switch check.stage {
        case .ready: if canStart { check.start(model) } else { close() }
        case .running: check.stop(model)
        case .over: close()
        }
    }

    private func close() {
        check.stop(model)
        model.checking4K = false
    }
}

/// What the checks and watching have found, and what is still to go.
struct CheckedScreen: View {
    private struct Line: Identifiable, Sendable {
        let id, name: String
        var note: String?
        var value: String?
    }

    private struct Found: Sendable { var done = 0, total = 0, open: [Line] = [], checked: [Line] = [] }

    @Environment(AppModel.self) private var model
    @State private var found: Found?

    var body: some View {
        ZStack {
            Glow(left: Theme.glowCool, right: Theme.glowWarm)
            VStack(alignment: .leading, spacing: 14) {
                Text("Checked channels").font(.system(size: 54, weight: .bold)).padding(.horizontal, 36)
                Text(summary).font(.system(size: 27)).foregroundStyle(Theme.secondary).padding(.horizontal, 36)
                LongList {
                    PanelRow(title: "Done", icon: "checkmark") { model.checkedList = false }
                    if let found {
                        if !found.open.isEmpty {
                            heading("Categories not checked yet")
                            ForEach(found.open) { line in PanelRow(title: line.name, value: line.value) {} }
                        }
                        if !found.checked.isEmpty {
                            heading("Channels")
                            ForEach(found.checked) { line in PanelRow(title: line.name, note: line.note, value: line.value) {} }
                        }
                    }
                }
            }
            .frame(width: 1100)
            .padding(.top, 40)
        }
        .onExitCommand { model.checkedList = false }
        .task { await gather() }
    }

    private var summary: String {
        guard let found else { return "Looking…" }
        if found.total == 0 { return "There are no channels to check." }
        return found.done == found.total ? "All checked." : "\(found.done) of \(found.total) channels checked."
    }

    private func heading(_ words: String) -> some View {
        Text(words).font(.system(size: 24, weight: .heavy)).foregroundStyle(Theme.faint).padding(.top, 18)
    }

    private func gather() async {
        let all = (try? await model.channels(nil)) ?? [], groups = (try? await model.categories(.live)) ?? []
        let list = model.library.renamed(all.filter { $0.isLive && !EngineMemory.needsVLC($0.id) })
        let measured = Sharpness.measured, silent = Sharpness.silent
        found = await Task.detached(priority: .userInitiated) { () -> Found in
            func done(_ one: Playable) -> Bool { measured.lines[one.id] != nil || measured.stretched.contains(one.id) || silent.contains(one.id) }
            func words(_ one: Playable) -> String {
                guard let lines = measured.holds(one.id) else { return "No picture" }
                let size = lines >= 2000 ? "4K" : lines >= 1000 ? "1080p" : lines >= 700 ? "720p" : "SD"
                if measured.isDenied(one.id) { return "\(size), upscaled" }
                if lines >= 2000 { return measured.isReal(one.id) == true ? "True 4K" : "4K, not confirmed" }
                return size
            }
            var out = Found(), members: [String: [Playable]] = [:], names: [String: String] = [:]
            for group in groups { names[group.id] = group.name }
            for one in list {
                for group in Set([one.group].compactMap { $0 } + (one.also ?? [])) { members[group, default: []].append(one) }
                out.total += 1
                guard done(one) else { continue }
                out.done += 1
                out.checked.append(Line(id: one.id, name: measured.name(one), note: one.group.flatMap { names[$0] }, value: words(one)))
            }
            for group in groups {
                let inside = members[group.id] ?? [], count = inside.count(where: done)
                if count < inside.count { out.open.append(Line(id: "group-\(group.id)", name: group.name, value: count > 0 ? "\(count) of \(inside.count)" : nil)) }
            }
            return out
        }.value
    }
}
