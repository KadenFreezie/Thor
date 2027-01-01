import SwiftUI
import ThorEngine

/// Goes through the channels that promise 4K, one after the other, and looks whether they hold it.
/// One stream at a time, so that it works on a plan that allows no more.
@MainActor @Observable
final class Check4K {
    enum Stage: Equatable { case ready, running, over(String) }
    enum Outcome { case real, stretched, smaller, unsure, silent }

    private(set) var stage = Stage.ready
    /// Nil while the channels are still being gathered.
    private(set) var channels: [Playable]?
    private(set) var outcomes: [String: Outcome] = [:]
    private(set) var now: Playable?
    private(set) var again = false
    private(set) var note: String?
    private(set) var showsPicture = false
    /// Seconds.
    private(set) var left: Double?

    private(set) var player: EnginePlayer?
    @ObservationIgnored private let watch = DetailWatch()
    @ObservationIgnored private var work: Task<Void, Never>?
    @ObservationIgnored private var began = Date()

    /// Seconds for a channel, give or take.
    private static let each = 13.0
    /// A second look comes after any break for advertisements.
    private static let apart: TimeInterval = 250

    private struct Halt: Error { let words: String }

    func count(_ outcome: Outcome) -> Int { outcomes.values.reduce(0) { $0 + ($1 == outcome ? 1 : 0) } }
    var guess: Double { Double(channels?.count ?? 0) * Self.each }

    /// Those that say 4K by their name or their group, or were seen to be sent that large. What is known already is left out.
    func gather(_ app: AppModel) async {
        guard channels == nil else { return }
        let all = (try? await app.channels(nil)) ?? [], groups = (try? await app.categories(.live)) ?? []
        let liked = Set(app.library.favourites.map(\.id)), measured = Sharpness.measured
        let found = await Task.detached(priority: .userInitiated) { () -> [Playable] in
            let promising = Set(groups.filter { Quality.of($0.name) == "4K" }.map(\.id))
            let open = all.filter { one in
                guard one.isLive, !measured.stretched.contains(one.id), measured.detail[one.id]?.isOpen() ?? true else { return false }
                if let lines = measured.lines[one.id] { return lines >= 2000 }
                return Quality.of(one.title) == "4K" || one.group.map(promising.contains) ?? false
            }
            return open.filter { liked.contains($0.id) } + open.filter { !liked.contains($0.id) }
        }.value
        channels = found.filter { !EngineMemory.needsVLC($0.id) }
    }

    func start(_ app: AppModel) {
        guard stage == .ready, let list = channels, !list.isEmpty else { return }
        guard let player = player ?? EnginePlayer() else { stage = .over("AetherEngine didn't start."); return }
        self.player = player
        stage = .running
        began = Date()
        // Whatever still runs takes up the plan's stream.
        app.preview?.end()
        app.dropCarried()
        StereoSound.use(false)
        player.volume = 0
        UIApplication.shared.isIdleTimerDisabled = true
        testLog("4K: checking \(list.count) channels")
        work = Task { [weak self] in
            do {
                try await self?.go(through: list, player, app)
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
        player?.stop()
        player?.view.removeFromSuperview()
        player = nil
        now = nil
        note = nil
        left = nil
        showsPicture = false
        stage = .over(words)
        UIApplication.shared.isIdleTimerDisabled = app.recordings.isBusy
        testLog("4K: \(count(.real)) real, \(count(.stretched)) stretched, \(count(.smaller)) smaller, \(count(.unsure)) not sure, \(count(.silent)) without a picture")
    }

    private func go(through list: [Playable], _ player: EnginePlayer, _ app: AppModel) async throws {
        var seen: [String: Date] = [:], silent = 0
        for (i, one) in list.enumerated() {
            let outcome = try await visit(one, player, app)
            outcomes[one.id] = outcome
            seen[one.id] = Date()
            silent = outcome == .silent ? silent + 1 : 0
            if silent >= 8 { throw Halt(words: "Eight channels in a row sent no picture, so Thor stopped. Your provider may want a break: try again later.") }
            let pace = Date().timeIntervalSince(began) / Double(i + 1)
            left = pace * Double(list.count - i - 1 + list.prefix(i + 1).filter(doubtful).count)
        }
        // A stretched picture may have been an advertisement, so those are looked at twice before Thor says so.
        let twice = list.filter(doubtful)
        again = true
        for (i, one) in twice.enumerated() {
            left = Double(twice.count - i) * Self.each
            while let first = seen[one.id], Date().timeIntervalSince(first) < Self.apart {
                now = nil
                showsPicture = false
                note = "A second look follows in \(Int(Self.apart - Date().timeIntervalSince(first)) / 60 + 1) min, in case it was an advertisement"
                try await Task.sleep(for: .seconds(5))
            }
            note = nil
            outcomes[one.id] = try await visit(one, player, app)
        }
    }

    private func doubtful(_ one: Playable) -> Bool {
        outcomes[one.id] == .unsure && Sharpness.measured.detail[one.id].map { $0.coarse > $0.fine && $0.isReal == nil } ?? false
    }

    private func visit(_ one: Playable, _ player: EnginePlayer, _ app: AppModel) async throws -> Outcome {
        guard app.streamsLeft(one) >= 1 else { throw Halt(words: "A recording needs your provider's stream. Go on once it's done.") }
        guard let url = app.streamURL(one, attempt: 0) else { return .silent }
        now = one
        showsPicture = false
        var plan = PlayerModel.plan(one, app, matching: false, soundDelay: 0)
        plan.rewind = nil
        plan.secondary = true
        player.open(url, plan)
        let outcome = try await judge(one, player, app)
        player.rest()
        showsPicture = false
        // Some providers count a stream for a moment after it ended.
        try await Task.sleep(for: .seconds(1))
        return outcome
    }

    private func judge(_ one: Playable, _ player: EnginePlayer, _ app: AppModel) async throws -> Outcome {
        let opened = Date()
        var lines = 0
        while lines == 0 {
            try await Task.sleep(for: .milliseconds(300))
            let status = player.status
            if case .failed = status.state { return .silent }
            if status.state == .paused { player.play() }
            if status.hasPicture { lines = status.height }
            if Date().timeIntervalSince(opened) > 12 { break }
        }
        guard lines > 0 else { return .silent }
        showsPicture = true
        app.saw(one, lines: lines)
        guard lines >= 2000 else { return .smaller }
        try await Task.sleep(for: .seconds(1))
        var missed = 0
        for _ in 0..<5 {
            if await watch.look(player, one, app) == nil { missed += 1 }
            try Task.checkCancellation()
            if let real = Sharpness.measured.detail[one.id]?.isReal { return real ? .real : .stretched }
            // Dolby Vision can't be looked into.
            if missed >= 2 { break }
            try await Task.sleep(for: .seconds(2.5))
        }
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
                    Text("Check 4K channels").font(.system(size: 54, weight: .bold))
                    Text(words).font(.system(size: 27)).foregroundStyle(Theme.secondary).fixedSize(horizontal: false, vertical: true)
                    if check.stage != .ready { results }
                    // One button all along, so that the highlight stays where it is.
                    Button(action: press) { Text(label) }.buttonStyle(PillStyle(primary: true))
                }
                .frame(width: 640, alignment: .leading)
            }
        }
        .onExitCommand(perform: close)
        .task { await check.gather(model) }
        .onDisappear { check.stop(model) }
        .onChange(of: phase) { _, now in if now == .background { check.stop(model) } }
    }

    private var picture: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous)
        return VStack(alignment: .leading, spacing: 24) {
            ZStack {
                Color.black
                if let player = check.player { VideoSurface(view: player.view).opacity(check.showsPicture ? 1 : 0) }
                if check.stage != .running || !check.showsPicture {
                    Image(systemName: "4k.tv").font(.system(size: 110)).foregroundStyle(Theme.faint)
                }
            }
            .frame(width: 880, height: 495)
            .clipShape(shape)
            .overlay(shape.strokeBorder(Theme.hairline, lineWidth: 2))
            Group {
                Text(check.note ?? check.now?.title ?? " ").font(.system(size: 30, weight: .semibold))
                ProgressLine(value: progress, height: 8).opacity(check.stage == .ready ? 0 : 1)
                Text(pace).font(.system(size: 24)).foregroundStyle(Theme.faint)
            }
            .lineLimit(1)
        }
        .frame(width: 880)
    }

    private var results: some View {
        VStack(alignment: .leading, spacing: 14) {
            line("Real 4K", check.count(.real))
            line("Stretched to 4K", check.count(.stretched))
            line("Sent smaller than 4K", check.count(.smaller))
            line("Not sure yet", check.count(.unsure))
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
            guard let channels = check.channels else { return "Looking for your 4K channels…" }
            if channels.isEmpty { return "There is nothing to check. Every channel that says 4K was looked at in the last 30 days, or you have none." }
            return "Thor opens \(channels.count == 1 ? "the one channel" : "each of the \(channels.count) channels") that should be 4K for a few seconds, and looks whether the picture has more detail than HD. Your favorites come first. It takes about \(minutes(check.guess)), and longer where a second look is needed. You can stop at any time."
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
