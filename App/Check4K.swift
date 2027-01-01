import SwiftUI
import ThorEngine

/// Goes through channels and looks what they hold: those that promise 4K, or every one of them.
/// Each playlist has streams of its own: one on a plan that allows one, so two such playlists are checked side by side.
@MainActor @Observable
final class Check4K {
    enum Stage: Equatable { case ready, running, over(String) }
    enum Outcome { case real, stretched, fullHD, smaller, unsure, silent, noVideo }

    /// One stream of its own, and the channel in it.
    @MainActor @Observable
    final class Lane: Identifiable {
        fileprivate(set) var player: EnginePlayer
        fileprivate(set) var now: Playable?
        fileprivate(set) var showsPicture = false
        @ObservationIgnored fileprivate let watch = DetailWatch()
        /// The playlist it goes through, and which of that playlist's streams it is.
        @ObservationIgnored fileprivate let feed: String
        @ObservationIgnored fileprivate let place: Int
        init(_ player: EnginePlayer, feed: String, place: Int) {
            self.player = player
            self.feed = feed
            self.place = place
        }
    }

    /// One playlist: what is still to go, and how its provider takes it.
    private struct Feed {
        var waiting: [Playable] = []
        /// Without a picture while its other streams were open: the provider may have refused them.
        var crowded: [Playable] = []
        /// Without a picture since the last channel that had one. Not written down as dead until another one answers:
        /// a provider that wants a break refuses good channels too.
        var doubted: [Playable] = []
        var quiet = 0, answered = 0
        var streams = 1
        /// Seconds between one channel closing and the next opening.
        var gap = 1.5
        var stalled = false
        var pending: Bool { !stalled && !(waiting.isEmpty && crowded.isEmpty) }
    }

    private(set) var stage = Stage.ready
    /// Nil while the channels are still being gathered.
    private(set) var channels: [Playable]?
    private(set) var outcomes: [String: Outcome] = [:]
    private(set) var again = false
    /// The channel gone through last, and what it turned out to be.
    private(set) var last: (item: Playable, outcome: Outcome)?
    private(set) var note: String?
    /// Seconds.
    private(set) var left: Double?

    private(set) var lanes: [Lane] = []
    /// How many channels are open at once.
    private(set) var width = 1
    @ObservationIgnored private var work: Task<Void, Never>?
    @ObservationIgnored private var began = Date()
    @ObservationIgnored private var feeds: [String: Feed] = [:]
    @ObservationIgnored private var retried: Set<String> = []
    @ObservationIgnored private var seen: [String: Date] = [:]
    @ObservationIgnored private var done = 0
    @ObservationIgnored private var all = false
    /// One game's channels: every one is looked at again, and played long enough to see how its picture moves.
    @ObservationIgnored private var game = false

    /// Seconds for a channel, give or take: one that says 4K, and any other.
    private static let each = 12.0, plain = 4.0
    /// A second look comes after any break for advertisements.
    private static let apart: TimeInterval = 250

    private struct Halt: Error { let words: String }

    func count(_ outcome: Outcome) -> Int { outcomes.values.reduce(0) { $0 + ($1 == outcome ? 1 : 0) } }
    private(set) var guess = 0.0

    /// The playlist to go through, by its mark ("" for the first). Nil for all of them.
    @ObservationIgnored private var only: String?

    /// For 4K: those that say so by their name or their group, or were seen to be sent that large.
    /// For all: every channel whose size isn't known yet, and the 4K ones still in doubt. What is known already is left out.
    func gather(_ app: AppModel, all everything: Bool, only playlist: String?, these: [Playable]? = nil) async {
        guard stage == .ready, channels == nil || playlist != only else { return }
        if let these {
            game = true
            let usable = these.filter { $0.isLive && !EngineMemory.needsVLC($0.id) }
            width = max(1, min(Self.streams(for: usable, app).values.reduce(0, +), 3))
            // 1080p ones are looked into as well, which takes a while.
            guess = Double(usable.count) * Self.each * 2.5 / Double(width)
            channels = usable
            return
        }
        all = everything
        only = playlist
        channels = nil
        var list = (try? await app.channels(nil)) ?? []
        if let playlist { list = list.filter { ($0.source ?? "") == playlist } }
        let asked = list, groups = (try? await app.categories(.live)) ?? []
        let liked = Set(app.library.favourites.map(\.id)), measured = Sharpness.measured
        let found = await Task.detached(priority: .userInitiated) { () -> (list: [Playable], promising: Int) in
            let promising = Set(groups.filter { Quality.of($0.name) == "4K" }.map(\.id))
            func says4K(_ one: Playable) -> Bool { Quality.of(one.title) == "4K" || one.group.map(promising.contains) ?? false }
            let open = asked.filter { one in
                guard one.isLive, !measured.stretched.contains(one.id) else { return false }
                if let lines = measured.lines[one.id] { return lines >= 2000 && measured.isOpen(one.id) }
                return everything || says4K(one) && measured.isOpen(one.id)
            }
            return (open.filter { liked.contains($0.id) } + open.filter { !liked.contains($0.id) }, open.count(where: says4K))
        }.value
        // Another playlist may have been picked meanwhile.
        guard !Task.isCancelled else { return }
        // A check goes on where the last one stopped: what was never looked at comes first, then the 4K ones still in
        // doubt, and last those that had no picture.
        let silent = Sharpness.silent, able = found.list.filter { !EngineMemory.needsVLC($0.id) }
        let heard = able.filter { !silent.contains($0.id) }
        let usable = heard.filter { measured.lines[$0.id] == nil } + heard.filter { measured.lines[$0.id] != nil }
            + able.filter { silent.contains($0.id) }
        width = max(1, min(Self.streams(for: usable, app).values.reduce(0, +), 3))
        guess = (Double(found.promising) * Self.each + Double(max(0, usable.count - found.promising)) * Self.plain) / Double(width)
        channels = usable
    }

    /// The streams each playlist has to spare, at least one.
    private static func streams(for list: [Playable], _ app: AppModel) -> [String: Int] {
        var all: [String: Int] = [:]
        for one in list where all[one.source ?? ""] == nil { all[one.source ?? ""] = max(app.streamsLeft(one), 1) }
        return all
    }

    func start(_ app: AppModel) {
        guard stage == .ready, let list = channels, !list.isEmpty else { return }
        feeds = Self.streams(for: list, app).mapValues { Feed(streams: min($0, 3)) }
        for one in list { feeds[one.source ?? "", default: Feed()].waiting.append(one) }
        guard open() else { stage = .over("AetherEngine didn't start."); return }
        stage = .running
        began = Date()
        // Whatever still runs takes up the plan's stream.
        app.preview?.end()
        app.dropCarried()
        StereoSound.use(false)
        UIApplication.shared.isIdleTimerDisabled = true
        testLog("Check: \(list.count) channels, \(feeds.count) playlists, \(width) at a time")
        work = Task { [weak self] in
            do {
                try await self?.go(app)
                self?.finish(self?.game == true ? "That's all of them. The game's channels are in order now, best first." : "That's all of them.", app)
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
        testLog("Check: \(count(.real)) real 4K, \(count(.stretched)) stretched, \(count(.fullHD)) 1080p, \(count(.smaller)) smaller, \(count(.unsure)) not sure, \(count(.silent) + count(.noVideo)) without a picture")
    }

    private func close() {
        for lane in lanes {
            lane.player.stop()
            lane.player.view.removeFromSuperview()
        }
        lanes = []
    }

    /// New players for what is still to go: every playlist gets a stream before any gets a second, three at once at most.
    private func open() -> Bool {
        close()
        let keys = feeds.keys.filter { feeds[$0]?.pending == true }.sorted()
        var spots = keys.prefix(3).map { ($0, 0) }
        for key in keys {
            for place in 1..<max(1, feeds[key]?.streams ?? 1) where spots.count < 3 { spots.append((key, place)) }
        }
        for (key, place) in spots {
            guard let player = EnginePlayer() else { continue }
            player.volume = 0
            lanes.append(Lane(player, feed: key, place: place))
        }
        width = max(1, lanes.count)
        return !lanes.isEmpty
    }

    private func go(_ app: AppModel) async throws {
        let list = feeds.values.flatMap(\.waiting)
        // Once more for those that may have been refused, one stream to a playlist then, and for playlists that had to wait.
        while !lanes.isEmpty {
            try await withThrowingTaskGroup(of: Void.self) { group in
                for lane in lanes {
                    group.addTask { @MainActor [weak self] in
                        guard let self else { return }
                        try await self.work(lane, app)
                    }
                }
                // The first to give up takes the others with it.
                for try await _ in group {}
            }
            for key in Array(feeds.keys) {
                guard let feed = feeds[key], !feed.crowded.isEmpty else { continue }
                feeds[key]?.waiting += feed.crowded
                feeds[key]?.crowded = []
                feeds[key]?.streams = 1
            }
            guard feeds.values.contains(where: { $0.pending }) else { break }
            guard open() else { break }
        }
        // Those at the very end, where the playlist answered at all.
        for feed in feeds.values where feed.answered > 0 && !feed.stalled {
            for dead in feed.doubted { record(dead, .silent) }
        }
        let stalled = feeds.values.count(where: { $0.stalled })
        // A stretched picture may have been an advertisement, so those are looked at twice before Thor says so.
        let twice = game ? [] : list.filter { doubtful($0) && feeds[$0.source ?? ""]?.stalled != true }
        if !twice.isEmpty, let lane = lanes.first {
            for extra in lanes.dropFirst() {
                extra.player.stop()
                extra.player.view.removeFromSuperview()
            }
            lanes = [lane]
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
        if stalled > 0 {
            throw Halt(words: stalled == feeds.count ? "Many channels in a row sent no picture, so Thor stopped. Your provider may want a break: try again later."
                                                     : "One playlist kept sending no picture, so Thor left the rest of it for later. The others are done.")
        }
    }

    private func work(_ lane: Lane, _ app: AppModel) async throws {
        let key = lane.feed
        while let feed = feeds[key], lane.place < feed.streams, !feed.stalled, !feed.waiting.isEmpty {
            try Task.checkCancellation()
            let one = feeds[key, default: Feed()].waiting.removeFirst()
            let outcome = try await visit(one, lane, app)
            guard outcome == .silent else {
                feeds[key]?.quiet = 0
                feeds[key]?.answered += 1
                // The connection works, so those before it really had nothing to show.
                if feeds[key]?.streams == 1 {
                    for dead in feeds[key]?.doubted ?? [] { record(dead, .silent) }
                    feeds[key]?.doubted = []
                }
                record(one, outcome)
                continue
            }
            // A second miss: very likely dead, and no sign of the provider refusing.
            if (feeds[key]?.streams ?? 1) == 1, retried.contains(one.id) {
                feeds[key]?.doubted.append(one)
                continue
            }
            feeds[key]?.quiet += 1
            let quiet = feeds[key]?.quiet ?? 0
            feeds[key]?.crowded.append(one)
            if (feeds[key]?.streams ?? 1) > 1 {
                let crowded = feeds[key]?.crowded ?? []
                // The plan allows fewer than it says. Dead channels alone don't come to this.
                if quiet >= 5 || crowded.count >= 4 && crowded.count > (feeds[key]?.answered ?? 0) {
                    testLog("Check: one at a time from here")
                    feeds[key]?.streams = 1
                    feeds[key]?.quiet = 0
                    feeds[key]?.waiting.insert(contentsOf: crowded, at: 0)
                    feeds[key]?.crowded = []
                }
                continue
            }
            // Tried once more later on, well apart from the first time.
            retried.insert(one.id)
            guard quiet % 5 == 0 else { continue }
            if quiet >= 40 {
                feeds[key]?.stalled = true
                break
            }
            try await rest(lane, quiet == 5 ? 20 : 60)
            let again = feeds[key]?.crowded ?? []
            feeds[key]?.crowded = []
            feeds[key]?.waiting.insert(contentsOf: again, at: 0)
        }
        lane.now = nil
        lane.showsPicture = false
    }

    /// Gives the provider a break, leaves it longer between channels from now on, and starts over with a new player in case the old one is what's stuck.
    private func rest(_ lane: Lane, _ seconds: Int) async throws {
        testLog("Check: no picture from several in a row, waiting \(seconds) s")
        let gap = feeds[lane.feed]?.gap ?? 1.5
        feeds[lane.feed]?.gap = min(gap + 2, 8)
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
        last = (one, outcome)
        if outcome == .silent || outcome == .noVideo { Sharpness.noPicture(one) }
        seen[one.id] = Date()
        done += 1
        let pace = Date().timeIntervalSince(began) / Double(done)
        left = pace * Double(max(0, (channels?.count ?? 0) - done))
    }

    private func doubtful(_ one: Playable) -> Bool {
        outcomes[one.id] == .unsure && Sharpness.measured.detail[one.id].map { $0.coarse > $0.fine && $0.isReal == nil } ?? false
    }

    private func visit(_ one: Playable, _ lane: Lane, _ app: AppModel) async throws -> Outcome {
        // A panel may say 0 for no limit, so only a recording stands in the way.
        guard app.recordings.streams(of: one.source) == 0 || app.streamsLeft(one) >= 1 else { throw Halt(words: "A recording needs your provider's stream. Go on once it's done.") }
        guard let url = app.streamURL(one, attempt: 0) else { return .silent }
        lane.now = one
        lane.showsPicture = false
        var plan = PlayerModel.plan(one, app, matching: false, soundDelay: 0)
        plan.rewind = nil
        plan.secondary = true
        // Nothing here is watched, so it starts as soon as it can: with Buffer set to Long a channel takes longer than it is given.
        plan.steady = false
        plan.lines = 0
        plan.upscale = false
        // Each playlist keeps to its own streams. Without this, two on one server wait for each other.
        if lanes.count > 1 { plan.alone = false }
        lane.player.open(url, plan)
        let outcome = try await judge(one, lane, app)
        if game, outcome != .silent, outcome != .noVideo { try await measure(one, lane, app) }
        lane.player.rest()
        lane.showsPicture = false
        // Providers count a stream for a moment after it ended, and one that allows one refuses the next until then.
        try await Task.sleep(for: .seconds(feeds[one.source ?? ""]?.gap ?? 1.5))
        return outcome
    }

    /// Plays on until the player can tell how many pictures and how much data a second it gets.
    private func measure(_ one: Playable, _ lane: Lane, _ app: AppModel) async throws {
        let player = lane.player, from = Date()
        var flow: Flow?
        while Date().timeIntervalSince(from) < 12 {
            try await Task.sleep(for: .milliseconds(500))
            let status = player.status
            if status.state == .paused { player.play() }
            if status.hasPicture { lane.showsPicture = true }
            flow = Flow(status) ?? flow
            // A few seconds of it, or the number says little.
            if Date().timeIntervalSince(from) >= 7, flow != nil { break }
        }
        guard var flow else { return }
        let lines = player.status.height
        // Whether a 1080p picture is a stretched 720p one. What is known for sure already isn't asked again.
        if (1000..<2000).contains(lines), player.status.hasPicture, Sharpness.measured.isReal(one.id) == nil, !Sharpness.stretched.contains(one.id) {
            flow.holds = await lane.watch.count(player)
            try Task.checkCancellation()
        }
        app.saw(one, flow: flow)
    }

    private func judge(_ one: Playable, _ lane: Lane, _ app: AppModel) async throws -> Outcome {
        let player = lane.player, opened = Date()
        var lines = 0, sized = 0, sound = 0, drawn = false
        while true {
            try await Task.sleep(for: .milliseconds(200))
            let status = player.status, height = status.height
            if status.state == .paused { player.play() }
            drawn = status.hasPicture
            // The size is known before the first frame is. Under 4K that is all there is to learn.
            sized = height > 200 ? sized + 1 : 0
            if sized >= 2, height < 2000 || drawn {
                lines = height
                break
            }
            if case .failed(let reason) = status.state {
                if height > 200 { lines = height } else { testLog("Check: no picture from \(one.title): \(reason) \(player.notes.suffix(3).joined(separator: " | "))") }
                break
            }
            // Radio: it plays, and there never is a picture.
            sound = drawn && height == 0 && status.state == .playing ? sound + 1 : 0
            if sound >= 10 { return .noVideo }
            if Date().timeIntervalSince(opened) > 12 {
                if height > 200 { lines = height } else { testLog("Check: no picture from \(one.title) in 12 s, \(status.state) \(player.notes.suffix(3).joined(separator: " | "))") }
                break
            }
        }
        guard lines > 0 else { return .silent }
        lane.showsPicture = drawn
        app.saw(one, lines: lines)
        guard lines >= 2000 else { return lines >= 1000 ? .fullHD : .smaller }
        // Nothing to look into.
        guard drawn else { return .unsure }
        try await Task.sleep(for: .seconds(1))
        var missed = 0
        let looking = Date()
        // Looked at often, and left as soon as it is clear. A still scene counts once however often it is seen.
        repeat {
            missed = await lane.watch.look(player, one, app) == nil ? missed + 1 : 0
            try Task.checkCancellation()
            if let real = Sharpness.measured.detail[one.id]?.isReal { return real ? .real : .stretched }
            // Dolby Vision can't be looked into.
            if missed >= 3 { break }
            try await Task.sleep(for: .seconds(1.5))
        } while Date().timeIntervalSince(looking) < 12
        return .unsure
    }
}

struct Check4KScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var phase
    @State private var check = Check4K()
    /// Which of the playlists, by its place. Nil for all of them.
    @State private var picked: Int?
    @FocusState private var onButton: Bool

    private var playlists: [Account] { [model.account].compactMap { $0 } + model.others }
    private var playlist: Account? { picked.flatMap { playlists.indices.contains($0) ? playlists[$0] : nil } }
    /// The mark its channels carry. The first playlist's carry none.
    private var mark: String? { playlist.map { $0.id == model.account?.id ? "" : Playlist.mark($0) } }

    var body: some View {
        ZStack {
            Theme.canvas.ignoresSafeArea()
            VStack(spacing: 35) {
                HStack {
                    Text(model.checkingThese != nil ? "Check this game's channels" : model.checkingAll ? "Check all channels" : "Check 4K channels").font(.system(size: 54, weight: .bold))
                    Spacer()
                    if check.stage == .ready, playlists.count > 1, model.checkingThese == nil { choice }
                }
                .frame(height: 74)
                .focusSection()
                HStack(spacing: 34) {
                    picture
                    tiles
                }
                bottom
            }
            .frame(width: 1760)
            .padding(.top, 74)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .ignoresSafeArea()
        }
        .defaultFocus($onButton, true)
        .onExitCommand(perform: close)
        .task(id: mark) { await check.gather(model, all: model.checkingAll, only: mark, these: model.checkingThese) }
        .onDisappear { check.stop(model) }
        .onChange(of: phase) { _, now in if now == .background { check.stop(model) } }
    }

    /// Which playlist to go through.
    private var choice: some View {
        Menu {
            Button { picked = nil } label: { option("All playlists", on: picked == nil) }
            ForEach(playlists.indices, id: \.self) { i in
                Button { picked = i } label: { option(model.title(of: playlists[i]), on: picked == i) }
            }
        } label: {
            HStack(spacing: 16) {
                Text(playlist.map { model.title(of: $0) } ?? "All playlists").lineLimit(1)
                Image(systemName: "chevron.down").font(.system(size: 20, weight: .bold))
            }
        }
        .menuStyle(.button)
        .buttonStyle(PillStyle())
    }

    @ViewBuilder private func option(_ name: String, on: Bool) -> some View {
        if on { Label(name, systemImage: "checkmark") } else { Text(name) }
    }

    private var picture: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous)
        return ZStack {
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
                // Most are read before they show a picture.
                if check.stage == .running, let last = check.last {
                    answer(last.item, last.outcome)
                } else {
                    Image(systemName: "4k.tv").font(.system(size: 120)).foregroundStyle(Theme.faint)
                }
            }
        }
        .frame(width: 1040, height: 585)
        .clipShape(shape)
        .overlay(shape.strokeBorder(Theme.hairline, lineWidth: 2))
    }

    private func answer(_ item: Playable, _ outcome: Check4K.Outcome) -> some View {
        let words = switch outcome {
        case .real: "Real 4K"
        case .stretched: "Stretched to 4K"
        case .unsure: "4K, not sure yet"
        case .fullHD: "1080p"
        case .smaller: "720p or SD"
        case .silent, .noVideo: "No picture"
        }
        return VStack(spacing: 22) {
            ChannelLogo(item: item, size: CGSize(width: 360, height: 220)).id(item.id)
            Text(Sharpness.title(item)).font(.system(size: 30, weight: .semibold)).foregroundStyle(Theme.secondary).lineLimit(1)
            Text(words).font(.system(size: 56, weight: .heavy))
        }
        .padding(.horizontal, 60)
    }

    private var tiles: some View {
        VStack(spacing: 24) {
            HStack(spacing: 24) {
                tile("Real 4K", check.count(.real))
                tile("Stretched to 4K", check.count(.stretched))
            }
            HStack(spacing: 24) {
                tile("4K, not sure yet", check.count(.unsure))
                tile("1080p", check.count(.fullHD))
            }
            HStack(spacing: 24) {
                tile("720p or SD", check.count(.smaller))
                tile("No picture", check.count(.silent) + check.count(.noVideo))
            }
        }
    }

    private func tile(_ name: String, _ count: Int) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("\(count)").font(.system(size: 68, weight: .heavy)).monospacedDigit().pop("\(count)")
            Text(name).font(.system(size: 23, weight: .semibold)).foregroundStyle(Theme.secondary)
        }
        .padding(.horizontal, 32)
        .frame(width: 331, height: 179, alignment: .leading)
        .solidPanel(radius: 34)
    }

    private var bottom: some View {
        HStack(spacing: 60) {
            VStack(alignment: .leading, spacing: 20) {
                if check.stage == .running {
                    Text(check.note ?? now).font(.system(size: 32, weight: .bold)).lineLimit(1)
                    ProgressLine(value: progress, height: 10)
                    Text("\(pace) · \(words)").font(.system(size: 23)).foregroundStyle(Theme.faint).lineLimit(1)
                } else {
                    Text(words).font(.system(size: 26)).foregroundStyle(Theme.secondary).lineLimit(4).fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            // One button all along, so that the highlight stays where it is.
            Button(action: press) { Text(label).frame(minWidth: 160) }.buttonStyle(PillStyle(primary: true)).focused($onButton)
        }
        .padding(.horizontal, 40)
        .frame(height: 196)
        .solidPanel()
        .focusSection()
    }

    private var now: String {
        let titles = check.lanes.compactMap { $0.now?.title }
        return titles.isEmpty ? " " : titles.joined(separator: " · ")
    }

    private var total: Int { check.channels?.count ?? 0 }
    private var progress: Double { total == 0 ? 0 : Double(check.outcomes.count) / Double(total) }

    private var words: String {
        switch check.stage {
        case .ready:
            if Demo.isOn { return "The demo has no channels to check." }
            if model.checkingThese != nil {
                guard let channels = check.channels else { return "Looking for the channels…" }
                if channels.isEmpty { return "None of these channels can be checked." }
                return "Thor plays each of the \(channels.count) channels for a few seconds and notes its resolution, frames and data a second, and whether a 1080p picture is only a stretched one. The best-looking comes first on the game's page. It takes about \(minutes(check.guess)). You can stop at any time."
            }
            let whole = model.checkingAll
            guard let channels = check.channels else { return whole ? "Looking for your channels…" : "Looking for your 4K channels…" }
            if channels.isEmpty { return whole ? "There is nothing to check: every channel's resolution is known." : "There is nothing to check. Every channel that says 4K was looked at in the last 30 days, or you have none." }
            let which = channels.count == 1 ? "the one channel" : "each of the \(channels.count) channels"
            let what = whole ? "for a moment and notes its true resolution. 4K ones get a closer look, for stretched pictures" : "that should be 4K for a few seconds, and looks whether the picture has more detail than HD"
            let at = check.width > 1 ? " \(check.width) at a time, as your playlists allow." : ""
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
        model.checkingThese = nil
    }
}

/// What the checks and watching have found, and what is still to go.
struct CheckedScreen: View {
    private struct Line: Identifiable, Sendable {
        let id, name: String
        var note: String?
        var value: String?
    }

    private struct Found: Sendable { var done = 0, total = 0, playlists: [String: (done: Int, total: Int)] = [:], open: [Line] = [], checked: [Line] = [] }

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
                        if !model.others.isEmpty {
                            heading("Playlists")
                            ForEach([model.account].compactMap { $0 } + model.others) { account in
                                let count = found.playlists[account.id == model.account?.id ? "" : Playlist.mark(account)] ?? (0, 0)
                                PanelRow(title: model.title(of: account), value: count.done == count.total ? "All checked" : "\(count.done) of \(count.total)") {}
                            }
                        }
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
                out.playlists[one.source ?? "", default: (0, 0)].total += 1
                guard done(one) else { continue }
                out.done += 1
                out.playlists[one.source ?? "", default: (0, 0)].done += 1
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
