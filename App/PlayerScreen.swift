import SwiftUI

struct PlayerScreen: View {
    let request: PlayRequest
    @Environment(AppModel.self) private var app
    @State private var player: PlayerModel?

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if let player { PlayerControls(player: player) }
        }
        .onAppear { if player == nil { player = PlayerModel(request, app: app) } }
        .onDisappear { player?.close() }
    }
}

/// Where the highlight can be in the player.
enum PlayerTarget: Hashable { case video, button(String), choice(Int), row(String), game(String) }

/// Title and timeline over a dark fade, with a few round buttons. Everything else lives in the options panel.
/// Down goes to the buttons, up to the scores, and click pauses. Live: left opens the channel list. Films: left/right skips.
/// Back clears the picture first, then leaves.
private struct PlayerControls: View {
    let player: PlayerModel
    @Environment(AppModel.self) private var app
    @Environment(SportsModel.self) private var sports
    @Environment(\.scenePhase) private var phase
    @Environment(\.moves) private var moves
    @State private var listing = false
    @State private var options = false
    @State private var menu: Menu?
    @State private var overlay = true
    @State private var touched = Date()
    @State private var guide: [Programme] = []
    @State private var remote = RemoteTouch()
    @FocusState private var focus: PlayerTarget?

    enum Menu: String { case subtitles, audio }

    private var live: Bool { player.item.isLive }
    /// A panel is open over the picture.
    private var busy: Bool { listing || options }
    private var games: [Game] {
        guard live, !busy, app.preferences.scores == .always || app.preferences.scores == .controls && overlay else { return [] }
        return Array(sports.ahead.filter { $0.state == .live && $0.sides.count == 2 }.prefix(4))
    }
    private var onButtons: Bool {
        switch focus {
        case .button, .choice, .game: return true
        default: return false
        }
    }

    var body: some View {
        ZStack {
            if Demo.isOn {
                Art(url: Demo.still, maxPixel: 1920) { Color.black }.ignoresSafeArea()
            } else {
                VideoSurface(view: player.surface).ignoresSafeArea()
            }

            if !player.hasPicture, player.failure == nil, !player.paused {
                Tuning(item: player.item)
                    .id(player.item.id)
                    .transition(.asymmetric(insertion: .opacity, removal: moves ? .opacity.combined(with: .scale(scale: 1.18)) : .opacity))
            }

            if live { RemoteTouchArea(touch: remote).frame(width: 1, height: 1) }

            // An invisible button holds focus while nothing else does, so the remote reaches the player.
            // It covers the middle of the picture, with the scores directly above it and the round buttons below.
            VStack(spacing: 0) {
                Color.clear.frame(height: 130)
                Button(action: click) { Color.white.opacity(0.001) }
                    .buttonStyle(UnseenStyle())
                    .frame(height: 500)
                    .focused($focus, equals: .video)
                    .disabled(busy || menu != nil || player.failure != nil)
                    .onMoveCommand(perform: move)
                    .accessibilityLabel(player.paused ? "Play" : "Pause")
                Spacer(minLength: 0)
            }
            .ignoresSafeArea()

            if player.buffering, player.hasPicture, player.failure == nil {
                HammerWait(height: 110).padding(.horizontal, 34).padding(.vertical, 24).glassPanel(radius: 60)
            }
            if player.paused, player.failure == nil {
                Image(systemName: "pause.fill")
                    .font(.system(size: 54, weight: .bold))
                    .frame(width: 130, height: 130)
                    .glassPanel(radius: 65)
                    .allowsHitTesting(false)
                    .transition(.opacity)
            }
            if overlay, !busy, player.failure == nil {
                controls.transition(moves ? .opacity.combined(with: .offset(y: 36)) : .opacity)
            }
            if !games.isEmpty, player.failure == nil {
                VStack {
                    ScoreStrip(games: games, focus: $focus) { matches in
                        focus = .video
                        player.load(matches.map(\.channel), backups: true)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.top, 30)
                .ignoresSafeArea()
                .transition(.opacity)
            }
            if player.showsFacts, !player.facts.isEmpty, !busy { facts }
            if listing {
                channelList.transition(.move(edge: .leading).combined(with: .opacity))
            }
            if options {
                PlayerPanel(player: player, showEnds: guide.first { $0.isOn(at: Date()) }?.end, close: { options = false }, touch: wake)
                    .transition(.move(edge: .trailing).combined(with: .opacity))
            }
            if let failure = player.failure {
                Color.black.opacity(0.7).ignoresSafeArea()
                Notice(icon: "antenna.radiowaves.left.and.right.slash", title: player.item.title, message: failure) {
                    player.tryAgain()
                }
            }
        }
        .animation(.easeInOut(duration: 0.25), value: overlay)
        .animation(.easeOut(duration: 0.5), value: player.hasPicture)
        .animation(.easeInOut(duration: 0.3), value: player.item.id)
        .animation(Theme.spring, value: listing)
        .animation(Theme.spring, value: options)
        .animation(Theme.spring, value: menu)
        .onPlayPauseCommand { player.togglePause(); wake() }
        .onExitCommand(perform: options ? nil : back)
        .onAppear {
            focus = .video
            if Demo.showsOptions { options = true }
            remote.wants = { player.rewindable && focus == .video && !busy && menu == nil }
            remote.moved = { way, speed in
                player.scrub(by: Scrub.seconds(moved: way, speed: speed))
                if !overlay || Date().timeIntervalSince(touched) > 1 { wake() }
            }
            remote.ended = { player.settle(after: 0.45); wake() }
        }
        .onDisappear { remote.rest() }
        .onChange(of: options) { _, now in
            guard !now else { return }
            wake()
            Task {
                // The buttons come back first, then the highlight can land on one.
                try? await Task.sleep(for: .milliseconds(80))
                if !busy { focus = .button("options") }
            }
        }
        .onChange(of: listing) { _, now in focus = now ? .row(player.item.id) : .video }
        .onChange(of: menu) { closed, now in
            // Closing a menu returns to its button, unless the highlight has already moved on.
            if now == nil, let closed, case .choice? = focus { focus = .button(closed.rawValue) }
        }
        .onChange(of: focus) { old, now in
            if case .choice? = old, case .button? = now { menu = nil }
            wake()
        }
        .onChange(of: player.failure) { _, now in
            menu = nil
            listing = false
            options = false
            if now == nil { focus = .video }
        }
        .onChange(of: player.finished) { _, done in if done { leave() } }
        .onChange(of: phase) { _, now in if now == .background { player.suspend() } }
        .task(id: touched) {
            guard !Demo.isOn else { return }
            try? await Task.sleep(for: .seconds(busy ? 45 : onButtons ? max(12, app.preferences.controlsTime) : app.preferences.controlsTime))
            guard !Task.isCancelled, player.aim == nil else { return }
            menu = nil
            listing = false
            if options { options = false; return }
            // Back to the picture first. That counts as a move, so the controls leave on the next round.
            if focus == .video || focus == nil { overlay = false } else { focus = .video }
        }
        .task(id: "\(live)|\(app.preferences.scores.rawValue)") {
            guard live, app.preferences.scores != .off else { return }
            while !Task.isCancelled {
                await sports.loadAhead()
                try? await Task.sleep(for: .seconds(30))
            }
        }
        .task(id: "\(player.item.id)|\(player.rewindable && app.preferences.bigPlays)") {
            guard live, player.rewindable, app.preferences.bigPlays, !Demo.isOn else { return }
            var game: Game?, looks = 0
            // The guide is usually there by then.
            try? await Task.sleep(for: .seconds(3))
            while !Task.isCancelled {
                if game == nil {
                    let now = guide.first { $0.isOn(at: Date()) }
                    game = GameFinder.game(on: player.item, showing: now, of: await sports.onNow())
                }
                if let known = game, let fresh = await sports.fresh(known) {
                    if Task.isCancelled { return }
                    player.note(fresh)
                    if fresh.state == .final { game = nil }
                }
                looks += 1
                // Gently: the feed is free, and turns away whoever asks too often.
                try? await Task.sleep(for: .seconds(game != nil ? 15 : looks < 3 ? 15 : 90))
            }
        }
        .task(id: player.item.id) {
            wake()
            guide = []
            if player.sleep == .end { player.setSleep(.off, showEnds: nil) }
            guard live else { return }
            // Let quick channel hopping settle before asking for the guide.
            try? await Task.sleep(for: .milliseconds(400))
            while !Task.isCancelled {
                let found = await app.guide(player.item)
                if Task.isCancelled { return }
                // What is over stays, for going back to.
                if let first = found.first { guide = guide.filter { $0.end <= first.start } + found }
                try? await Task.sleep(for: .seconds(600))
            }
        }
    }

    /// One short column in the corner.
    private var facts: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(player.facts, id: \.name) { fact in
                HStack(spacing: 24) {
                    Text(fact.name).foregroundStyle(Theme.faint).frame(width: 110, alignment: .leading)
                    Text(fact.value).monospacedDigit()
                }
            }
        }
        .font(.system(size: 23, weight: .medium))
        .padding(26)
        .glassPanel(radius: 28)
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }

    // MARK: Remote

    private func wake() { overlay = true; touched = Date(); player.touch() }

    private func back() {
        if menu != nil { menu = nil; wake(); return }
        if listing { listing = false; return }
        if player.failure == nil, overlay || onButtons { clear() } else { leave() }
    }

    /// Nothing but the picture.
    private func clear() {
        focus = .video
        Task {
            // Moving the highlight counts as using the remote, which would bring the controls straight back.
            await Task.yield()
            try? await Task.sleep(for: .milliseconds(60))
            overlay = false
        }
    }

    private func leave() {
        let item = player.item
        player.handOver()
        app.leave(item)
    }

    private func click() {
        if player.aim != nil { player.settle(); wake(); return }
        // Without a recording the first click only shows the controls: pausing drops the broadcast.
        if !live || player.rewindable || overlay || player.paused { player.togglePause() }
        wake()
    }

    private func move(_ direction: MoveCommandDirection) {
        wake()
        switch direction {
        case .down: reach(.button("options"))
        case .up: if let first = games.first { reach(.game(first.id)) }
        case .left: if live { side(.leftArrow) } else { player.seek(-10) }
        case .right: if live { side(.rightArrow) } else { player.seek(30) }
        default: break
        }
    }

    /// Live TV: a press on the ring opens the channels or goes to the buttons, a swipe goes back and forth in time.
    private func side(_ arrow: UIPress.PressType) {
        let open = { if arrow == .leftArrow { listing = true } else { reach(.button("options")) } }
        guard player.rewindable else { open(); return }
        Task {
            for _ in 0..<4 {
                if remote.pressedJustNow(arrow) { open(); return }
                if remote.swipedJustNow { return }
                try? await Task.sleep(for: .milliseconds(40))
            }
            // Remotes that tell neither.
            guard focus == .video, !busy else { return }
            player.scrub(by: arrow == .leftArrow ? -15 : 15)
            player.settle(after: 0.7)
        }
    }

    /// The highlight finds its own way down while the controls are showing. This covers the times they weren't yet.
    private func reach(_ target: PlayerTarget) {
        Task {
            try? await Task.sleep(for: .milliseconds(150))
            if focus == .video, !busy, player.aim == nil { focus = target }
        }
    }

    // MARK: Controls

    private var controls: some View {
        ZStack(alignment: .bottom) {
            LinearGradient(stops: [.init(color: .clear, location: 0.42), .init(color: .black.opacity(0.55), location: 0.72),
                                   .init(color: .black.opacity(0.94), location: 1)], startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
                .allowsHitTesting(false)
            VStack(spacing: 0) {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    VStack(spacing: 30) {
                        HStack(alignment: .bottom, spacing: 40) {
                            heading(at: context.date)
                            Spacer(minLength: 0)
                            buttons
                        }
                        timeline(at: context.date)
                    }
                }
            }
        }
    }

    @ViewBuilder private func heading(at now: Date) -> some View {
        let on = guide.first { $0.isOn(at: moment(now)) }
        let play = player.aimedPlay
        HStack(alignment: .center, spacing: 28) {
            if live { ChannelLogo(item: player.item, size: CGSize(width: 150, height: 94)) }
            VStack(alignment: .leading, spacing: 8) {
                if live {
                    HStack(spacing: 16) {
                        Text(play.flatMap { sports.choices.hideScores ? nil : $0.score } ?? player.item.title)
                            .font(.system(size: 28, weight: .semibold)).foregroundStyle(Theme.secondary)
                        LiveBadge(behind: player.behind ?? 0)
                    }
                }
                Text(live ? play?.title ?? on?.title ?? player.item.title : player.item.title)
                    .font(.system(size: 54, weight: .heavy))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                if let subtitle = player.item.subtitle, player.item.kind == .episode {
                    Text(subtitle).font(.system(size: 28, weight: .medium)).foregroundStyle(Theme.secondary).lineLimit(1)
                }
            }
        }
        .frame(maxWidth: 1000, alignment: .leading)
    }

    @ViewBuilder private func timeline(at now: Date) -> some View {
        if live {
            let seen = moment(now)
            if let on = guide.first(where: { $0.isOn(at: seen) }) {
                let length = max(1, on.end.timeIntervalSince(on.start))
                let place = { (date: Date) in min(1, max(0, date.timeIntervalSince(on.start) / length)) }
                Scrubber(fraction: place(seen), kept: player.rewindable ? place(now.addingTimeInterval(-player.reach))...place(now) : nil,
                         dots: player.plays.map { now.addingTimeInterval($0.at - player.edge) }.filter { $0 >= on.start && $0 < on.end }.map(place))
                times(left: clock(on.start), right: guide.first { $0.start >= on.end }.map { "Next at \(clock($0.start)): \($0.title)" },
                      remaining: Int(on.end.timeIntervalSince(seen)))
            } else if player.rewindable, player.reach > 10 {
                Scrubber(fraction: 1 - Double(player.behind ?? 0) / player.reach, kept: 0...1,
                         dots: player.plays.map { ($0.at - player.oldest) / player.reach })
                times(left: "-" + Clock.text(Int(player.reach)), right: "Live", remaining: nil)
            } else {
                Scrubber(fraction: 1)
                times(left: "Live", right: nil, remaining: nil)
            }
        } else {
            let total = max(1, player.duration)
            let rest = max(0, player.duration - player.seconds)
            Scrubber(fraction: Double(player.seconds) / Double(total), marks: player.chapters.map { Double($0) / Double(total) })
            times(left: Clock.text(player.seconds),
                  right: player.duration > 0 ? "Ends at \(clock(now.addingTimeInterval(Double(rest) / Double(player.speed))))" : nil,
                  remaining: player.duration > 0 ? rest : nil)
        }
    }

    /// The moment in the broadcast that is on screen, or that a swipe is heading for.
    private func moment(_ now: Date) -> Date { now.addingTimeInterval(-Double(player.behind ?? 0)) }

    private func times(left: String, right: String?, remaining: Int?) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 22) {
            Text(left)
            Spacer()
            if let right { Text(right).foregroundStyle(Theme.faint).lineLimit(1) }
            if let remaining { Text("-" + Clock.text(remaining)) }
        }
        .font(.system(size: 30, weight: .medium))
        .monospacedDigit()
    }

    private func clock(_ date: Date) -> String { date.formatted(date: .omitted, time: .shortened) }

    // MARK: Buttons

    private var buttons: some View {
        HStack(spacing: 20) {
            if live { round("channels", "list.bullet", "Channels") { menu = nil; listing = true } }
            if player.hasNext {
                round("next", "forward.end.fill", "Next episode") { focus = .video; player.switchTo(player.index + 1) }
            }
            round("subtitles", "captions.bubble", "Subtitles") { toggle(.subtitles) }
            round("audio", "waveform", "Audio") { toggle(.audio) }
            round("options", "slider.horizontal.3", "Options") { menu = nil; options = true }
        }
        .disabled(busy || player.aim != nil)
        .focusSection()
        .overlay(alignment: .bottomTrailing) {
            if let menu { popover(menu).offset(y: -112).transition(.opacity) }
        }
    }

    private func round(_ id: String, _ icon: String, _ name: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: icon).font(.system(size: 31, weight: .semibold)) }
            .buttonStyle(RoundStyle())
            .focused($focus, equals: .button(id))
            .accessibilityLabel(name)
    }

    private func toggle(_ which: Menu) { menu = menu == which ? nil : which; wake() }

    private func popover(_ which: Menu) -> some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 4) {
                switch which {
                case .subtitles:
                    choices(player.range == nil ? "No subtitles in this stream" : "No subtitles while in \(player.range ?? "HDR")", player.subtitleTracks.map { track in
                        Choice(name: track.name, on: track.id == player.subtitleTrack) { player.choose(subtitle: track) }
                    })
                case .audio:
                    choices("No other audio in this stream", player.audioTracks.map { track in
                        Choice(name: track.name, on: track.id == player.audioTrack) { player.choose(audio: track) }
                    })
                }
            }
            .padding(18)
        }
        .frame(width: 460)
        .frame(maxHeight: 520)
        .fixedSize(horizontal: false, vertical: true)
        .clipShape(RoundedRectangle(cornerRadius: 34, style: .continuous))
        .glassPanel(radius: 34)
        .focusSection()
    }

    private struct Choice {
        let name: String
        let on: Bool
        let pick: () -> Void
    }

    @ViewBuilder private func choices(_ empty: String, _ list: [Choice]) -> some View {
        if list.isEmpty {
            Text(empty).font(.system(size: 26)).foregroundStyle(Theme.secondary).padding(22)
        }
        ForEach(Array(list.enumerated()), id: \.offset) { i, choice in
            Button { choice.pick(); menu = nil; wake() } label: {
                HStack {
                    Text(choice.name).lineLimit(1)
                    Spacer()
                    if choice.on { Image(systemName: "checkmark") }
                }
                .font(.system(size: 28, weight: .medium))
            }
            .buttonStyle(RowStyle())
            .focused($focus, equals: .choice(i))
            .onAppear { if choice.on || (i == 0 && !list.contains(where: \.on)) { focus = .choice(i) } }
        }
    }

    // MARK: Channel list

    private var channelList: some View {
        HStack {
            ScrollViewReader { scroll in
                ScrollView(showsIndicators: false) {
                    LazyVStack(spacing: 6) {
                        ForEach(Array(player.queue.enumerated()), id: \.element.id) { i, channel in
                            Button { player.switchTo(i); listing = false } label: {
                                HStack(spacing: 20) {
                                    ChannelLogo(item: channel)
                                    ChannelLine(channel: channel)
                                }
                            }
                            .buttonStyle(RowStyle(selected: i == player.index))
                            .focused($focus, equals: .row(channel.id))
                            .id(channel.id)
                        }
                    }
                    .padding(24)
                }
                .onAppear {
                    scroll.scrollTo(player.item.id, anchor: .center)
                    focus = .row(player.item.id)
                }
            }
            .frame(width: 620)
            .clipShape(RoundedRectangle(cornerRadius: Theme.panelRadius, style: .continuous))
            .glassPanel()
            Spacer()
        }
        .focusSection()
    }
}

/// While a channel opens: its logo on black, which gives way to the picture.
private struct Tuning: View {
    let item: Playable

    var body: some View {
        ZStack {
            Color.black
            VStack(spacing: 54) {
                Art(url: item.isLive ? item.art : nil, maxPixel: 640, fit: true) {
                    Text(item.title).font(.system(size: 54, weight: .heavy)).multilineTextAlignment(.center).lineLimit(2)
                }
                .frame(width: 520, height: 240)
                .arrive(rise: 0)
                HammerWait(height: 120)
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityLabel("Opening \(item.title)")
    }
}

/// A channel's name, with what it is showing underneath.
struct ChannelLine: View {
    let channel: Playable
    @Environment(AppModel.self) private var app
    @State private var now: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(channel.title).font(.system(size: 27, weight: .semibold))
            if let now { Text(now).font(.system(size: 22, weight: .medium)).opacity(0.6) }
        }
        .lineLimit(1)
        .task {
            // Rows flying past during a fast scroll ask for nothing.
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled else { return }
            now = await app.guide(channel).first { $0.isOn(at: Date()) }?.title
        }
    }
}

/// Thin timeline, cut at each chapter, with a small marker at the current position.
private struct Scrubber: View {
    let fraction: Double
    var marks: [Double] = []
    /// The part of live TV that can be gone back to.
    var kept: ClosedRange<Double>?
    /// Scores.
    var dots: [Double] = []

    var body: some View {
        GeometryReader { box in
            let width = box.size.width
            let position = width * min(1, max(0, fraction))
            let cuts = [0] + marks.filter { $0 > 0.004 && $0 < 0.996 } + [1]
            ZStack(alignment: .leading) {
                ForEach(0..<(cuts.count - 1), id: \.self) { i in
                    let start = width * cuts[i] + (i == 0 ? 0 : 2.5)
                    let length = max(2, width * cuts[i + 1] - (i == cuts.count - 2 ? 0 : 2.5) - start)
                    Capsule()
                        .fill(Color.white.opacity(0.24))
                        .overlay(alignment: .leading) {
                            if let kept {
                                Rectangle().fill(Color.white.opacity(0.3))
                                    .frame(width: max(0, width * (kept.upperBound - kept.lowerBound)))
                                    .offset(x: width * kept.lowerBound)
                            }
                        }
                        .overlay(alignment: .leading) {
                            Rectangle().fill(Theme.accent).frame(width: min(length, max(0, position - start)))
                        }
                        .clipShape(Capsule())
                        .frame(width: length, height: 11)
                        .offset(x: start)
                }
                ForEach(Array(dots.enumerated()), id: \.offset) { _, dot in
                    Circle().fill(Theme.accent).frame(width: 11, height: 11)
                        .overlay(Circle().stroke(Color.black, lineWidth: 3).padding(-3))
                        .offset(x: min(width - 11, max(0, width * dot - 5.5)))
                        .transition(.scale.combined(with: .opacity))
                }
                Capsule().fill(Theme.accent).frame(width: 6, height: 17).offset(x: min(width - 6, max(0, position - 3)))
            }
            .frame(height: 17)
        }
        .frame(height: 17)
    }
}

/// Round control button: dark glass at rest, solid white under focus.
struct RoundStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { Disc(configuration: configuration) }

    private struct Disc: View {
        let configuration: Configuration
        @Environment(\.isFocused) private var focused

        var body: some View {
            configuration.label
                .foregroundStyle(Theme.filled(focused) ? Theme.onAccent : Color.white)
                .frame(width: 78, height: 78)
                .background(Theme.filled(focused) ? Theme.accent : Color.white.opacity(0.10), in: Circle())
                .glassEffect(Theme.filled(focused) ? .identity : .regular, in: Circle())
                .rainbow(focused, Circle())
                .scaleEffect(configuration.isPressed ? 0.95 : focused ? 1.12 : 1)
                .shadow(color: .black.opacity(focused ? 0.45 : 0), radius: 18, y: 10)
                .animation(Theme.spring, value: focused)
        }
    }
}
