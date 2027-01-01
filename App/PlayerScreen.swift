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
enum PlayerTarget: Hashable { case bar, offer, decline, button(String), choice(Int), row(String), game(String), tab(PlayerDrawer.Tab), card(String) }

/// Title and the time bar over a dark fade. Live TV has named buttons above it, a movie or an episode has tabs below it.
/// The first click brings them up with the time bar highlighted. There, click pauses and left/right goes through time.
/// Up leads to the buttons, and from them to the scores. Down opens the tabs. With nothing on the picture, left opens the channel list on live TV.
/// Back clears the picture first, then leaves.
private struct PlayerControls: View {
    let player: PlayerModel
    @Environment(AppModel.self) private var app
    @Environment(SportsModel.self) private var sports
    @Environment(\.scenePhase) private var phase
    @Environment(\.moves) private var moves
    @State private var listing = false
    @State private var options = false
    @State private var page = PlayerPanel.Page.top
    /// The button of a movie's menu that has the highlight, while the menu is up.
    @State private var drawer: PlayerDrawer.Tab?
    /// That button's card is open. The side panel needs none.
    @State private var popped = false
    /// Asking whether to leave a paused channel.
    @State private var asking = false
    /// Asking whether to leave a movie or an episode, which waits meanwhile.
    @State private var exiting = false
    /// It was playing when the question came up.
    @State private var held = false
    /// The place that question names.
    @State private var leftAt = 0
    /// The answer was yes.
    @State private var gone = false
    @State private var menu: Menu?
    @State private var overlay = true
    @State private var touched = Date()
    @State private var guide: [Programme] = []
    @State private var remote = RemoteTouch()
    /// A finger is going through time.
    @State private var swiping = false
    @FocusState private var focus: PlayerTarget?

    enum Menu: String { case tracks }

    private var live: Bool { player.item.isLive }
    /// A panel is open over the picture.
    private var busy: Bool { listing || options }
    private var sideMenu: Bool { app.preferences.playerMenu == .side }
    private var showing: Bool { overlay && !busy && player.failure == nil }
    private var games: [Game] {
        guard live, !busy, !sports.hidesScores, app.preferences.scores == .always || app.preferences.scores == .controls && overlay else { return [] }
        return Array(sports.ahead.filter { $0.state == .live && $0.sides.count == 2 }.prefix(4))
    }
    /// The game on this channel, for the corner.
    private var here: Game? {
        guard live, showing, !sports.hidesScores, app.preferences.scores != .off else { return nil }
        return GameFinder.game(on: player.item, showing: guide.first { $0.isOn(at: Date()) }, of: sports.ahead)
    }
    /// Whether the channel's 4K or 1080p is real, for a moment once Thor knows.
    private var verdict: Verdict? { live && !busy && !(sideMenu && drawer != nil && showing) && player.hasPicture && player.failure == nil ? player.verdict : nil }
    /// The card with what it is about, once a paused movie has been left alone for a few seconds.
    private var resting: Bool { !live && player.paused && !overlay && !busy && !exiting && !gone && player.hasPicture && player.failure == nil }
    /// Something to jump over, or the next episode.
    private var offer: EpisodeMarks.Offer? { busy || menu != nil || player.failure != nil || !player.hasPicture || gliding ? nil : player.offer }
    /// An aim is on the timeline of a movie or episode, waiting for a click.
    private var gliding: Bool { player.glide != nil }
    private var onButtons: Bool {
        switch focus {
        case .button, .choice, .game, .tab, .card, .decline: return true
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

            RemoteTouchArea(touch: remote).frame(width: 1, height: 1)

            if player.buffering, player.hasPicture, player.failure == nil {
                ShieldWait(height: 110).padding(.horizontal, 34).padding(.vertical, 24).glassPanel(radius: 60)
            }
            PauseSign(paused: player.paused && player.failure == nil && !resting)
            if resting { PauseCard(player: player).transition(.opacity) }
            controls
            offering
            if let drawer, sideMenu, showing {
                menuView(drawer, side: true)
                    .padding(.vertical, 50)
                    .padding(.trailing, 50)
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .ignoresSafeArea()
                    .transition(.move(edge: .trailing).combined(with: .opacity))
            }
            if !games.isEmpty, player.failure == nil {
                VStack {
                    ScoreStrip(games: games, focus: $focus) { matches in
                        focus = .bar
                        player.load(matches.map(\.channel), backups: true)
                    }
                    // With nothing on the picture, the first press only brings the controls up.
                    .disabled(!overlay)
                    Spacer(minLength: 0)
                }
                .padding(.top, 30)
                .ignoresSafeArea()
                .transition(.opacity)
            }
            if player.showsFacts, !player.facts.isEmpty, !busy { facts }
            if !player.arrived.isEmpty, !busy {
                HStack(spacing: 14) {
                    ForEach(player.arrived, id: \.self) { badge in
                        Text(badge)
                        .font(.system(size: 24, weight: .bold)).padding(.horizontal, 18).padding(.vertical, 12)
                        .background(.black.opacity(0.6), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(.white.opacity(0.4), lineWidth: 2))
                    }
                }
                .padding(.leading, Theme.edge)
                .padding(.top, 70)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .allowsHitTesting(false)
            }
            corner
            if listing {
                channelList.transition(.move(edge: .leading).combined(with: .opacity))
            }
            if options {
                PlayerPanel(player: player, show: guide.first { $0.isOn(at: Date()) }, close: { options = false }, touch: wake, start: page)
                    .transition(.move(edge: .trailing).combined(with: .opacity))
            }
            if let failure = player.failure {
                Color.black.opacity(0.7).ignoresSafeArea()
                Notice(icon: "antenna.radiowaves.left.and.right.slash", title: player.item.title, message: failure,
                       button: player.item.remote == nil ? "Try again" : "Choose a source") {
                    if player.item.remote == nil { player.tryAgain() } else { app.chooseSource(player.queue, at: player.index, from: player.seconds > 0 ? player.seconds : nil) }
                }
            }
        }
        .animation(.easeInOut(duration: 0.25), value: overlay)
        .onChange(of: showing, initial: true) { _, up in player.controlsUp = up }
        .animation(.easeOut(duration: 0.5), value: player.hasPicture)
        .animation(.easeInOut(duration: 0.3), value: player.item.id)
        .animation(Theme.spring, value: listing)
        .animation(Theme.spring, value: options)
        .animation(Theme.spring, value: menu)
        .animation(Theme.spring, value: drawer)
        .animation(Theme.spring, value: popped)
        .animation(.easeInOut(duration: 0.3), value: resting)
        .animation(Theme.spring, value: verdict)
        .onPlayPauseCommand { if gliding { player.land() } else { player.togglePause(); wake() } }
        .onExitCommand(perform: options ? nil : back)
        .alert("Leave this channel?", isPresented: $asking) {
            Button("Leave", role: .destructive) {
                Task {
                    // The question has to be gone before the player can close.
                    try? await Task.sleep(for: .seconds(0.6))
                    leave()
                }
            }
            Button("Stay", role: .cancel) { wake() }
        } message: {
            Text("It's paused, and you may lose your place.")
        }
        .alert("Stop watching?", isPresented: $exiting) {
            Button("Exit") {
                gone = true
                Task {
                    try? await Task.sleep(for: .seconds(0.6))
                    leave()
                }
            }
            Button("Keep watching", role: .cancel) {}
        } message: {
            Text("Your place at \(Duration.seconds(leftAt).formatted(.time(pattern: leftAt >= 3600 ? .hourMinuteSecond : .minuteSecond))) is saved.")
        }
        // However the question went away. The answer may come a moment after it.
        .onChange(of: exiting) { _, now in
            guard !now else { return }
            Task {
                try? await Task.sleep(for: .milliseconds(150))
                guard !gone else { return }
                if held, player.paused { player.togglePause() }
                held = false
                wake()
            }
        }
        .defaultFocus($focus, .bar)
        .onAppear {
            focus = .bar
            if Demo.showsOptions { options = true }
            remote.wants = {
                guard !busy, menu == nil else { return false }
                if live { return player.rewindable && focus == .bar }
                // On the next episode's card a swipe goes between its two buttons.
                if case .next? = player.offer, focus != .bar { return false }
                return player.canGlide && (focus == .bar || focus == .offer)
            }
            remote.moved = { way, speed in
                if !swiping { swiping = true }
                guard live else {
                    // The click has to go to the time bar, not to a button that was offered.
                    if focus != .bar { focus = .bar }
                    player.glide(by: Scrub.seconds(moved: way, speed: speed, of: Double(player.duration)))
                    return
                }
                player.scrub(by: Scrub.seconds(moved: way, speed: speed))
                if !overlay || Date().timeIntervalSince(touched) > 1 { wake() }
            }
            remote.ended = {
                swiping = false
                // In a movie the aim stays until a click, Back, or a while without either.
                if live { player.settle(after: 0.45); wake() }
            }
        }
        .onDisappear { remote.rest() }
        .onChange(of: options) { _, now in
            guard !now else { return }
            wake()
            Task {
                // The buttons come back first, then the highlight can land on one.
                try? await Task.sleep(for: .milliseconds(80))
                if !busy { focus = live ? .button("more") : drawer.map { PlayerTarget.tab($0) } ?? .bar }
            }
        }
        .onChange(of: listing) { _, now in focus = now ? .row(player.item.id) : .bar }
        .onChange(of: menu) { closed, now in
            // Closing a menu returns to its button, unless the highlight has already moved on.
            if now == nil, let closed, case .choice? = focus { focus = .button(closed.rawValue) }
        }
        .onChange(of: focus) { old, now in
            if let drawer {
                // Moving along the tabs opens them. Going back up to the time bar closes them.
                if case .tab(let next)? = now {
                    if next != drawer { self.drawer = next }
                    popped = false
                }
                if now == .bar { switch old { case .tab?, .card?: self.drawer = nil; popped = false; default: break } }
            }
            if let open = menu {
                // An open menu belongs to its button. Leaving either of them closes it.
                switch now {
                case .bar?, .game?: menu = nil
                case .button(let id)?:
                    if case .choice? = old { menu = nil } else if id != open.rawValue { menu = nil }
                default: break
                }
            }
            // While the controls are leaving, the highlight falls back to the time bar. That is nobody using the remote.
            if overlay { wake() }
        }
        .onChange(of: player.failure) { _, now in
            menu = nil
            listing = false
            options = false
            drawer = nil
            popped = false
            if now == nil { focus = .bar }
        }
        .onChange(of: player.finished) { _, done in if done { leave() } }
        .onChange(of: phase) { _, now in if now == .background { player.suspend() } }
        .task(id: touched) {
            guard !Demo.isOn else { return }
            try? await Task.sleep(for: .seconds(busy || drawer != nil ? 45 : onButtons ? max(12, app.preferences.controlsTime) : app.preferences.controlsTime))
            guard !Task.isCancelled, player.aim == nil, !gliding else { return }
            if busy { listing = false; options = false } else { clear() }
        }
        .task(id: "\(live)|\(app.preferences.scores.rawValue)") {
            guard live, !sports.hidesScores, app.preferences.scores != .off else { return }
            while !Task.isCancelled {
                await sports.loadAhead()
                try? await Task.sleep(for: .seconds(30))
            }
        }
        .task(id: "\(player.item.id)|\(player.rewindable && app.preferences.bigPlays)") {
            guard live, player.rewindable, app.preferences.bigPlays, !sports.hidesScores, !Demo.isOn else { return }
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
            drawer = nil
            popped = false
            await player.loadAbout()
        }
        .task(id: player.item.id) {
            wake()
            // What is known already names the show at once. The provider is asked after.
            guide = live ? app.guideAtHand(player.item) ?? [] : []
            if player.sleep == .end { player.setSleep(.off, showEnds: nil) }
            guard live else { return }
            // Let quick channel hopping settle before asking for the guide.
            try? await Task.sleep(for: .milliseconds(400))
            while !Task.isCancelled {
                let found = await app.guide(player.item)
                if Task.isCancelled { return }
                // What is over stays, for going back to.
                if let first = found.first { guide = guide.filter { $0.end <= first.start } + found }
                // A guide that didn't come is asked for again sooner.
                try? await Task.sleep(for: .seconds(found.isEmpty ? 150 : 600))
            }
        }
    }

    /// What can be jumped over, or the next episode, in the corner.
    private var offering: some View {
        ZStack(alignment: .bottomTrailing) {
            Color.clear.allowsHitTesting(false)
            if let offer, drawer == nil {
                Group {
                    if case .next = offer {
                        NextCard(player: player, focus: $focus) { player.take(offer); focus = .bar } watch: { player.decline(); focus = .bar }
                    } else {
                        OfferCard(offer: offer) { player.take(offer); focus = .bar }.focused($focus, equals: .offer)
                    }
                }
                .onMoveCommand { way in
                    // Between the two buttons of the next episode's card.
                    if case .next = offer, way == .left || way == .right { wake(); return }
                    // Everything else but a click belongs to the time bar.
                    if way == .up, showing, live { reach(.button("channels")); return }
                    focus = .bar
                    if way == .left || way == .right { move(way) } else { wake() }
                }
                .focusSection()
                .padding(.trailing, 20)
                .padding(.bottom, showing ? 260 : 40)
                .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.25), value: offer)
        // The controls get their full time again after a swipe.
        .onChange(of: gliding) { _, now in if !now, overlay { touched = Date() } }
        .onChange(of: offer) { _, now in
            if now == nil { if focus == .offer || focus == .decline || focus == nil { focus = .bar } } else if drawer == nil { reachOffer() }
        }
    }

    /// Top right: the score, and below it what Thor found out about the picture.
    @ViewBuilder private var corner: some View {
        if here != nil || verdict != nil {
            VStack(alignment: .trailing, spacing: 20) {
                if let here { ScoreBox(game: here).transition(.opacity) }
                if let verdict {
                    VerdictCard(verdict: verdict)
                        .transition(moves ? .move(edge: .trailing).combined(with: .opacity) : .opacity)
                        // Only while it is seen: with a panel open, it waits for that to close.
                        .task(id: verdict) {
                            try? await Task.sleep(for: .seconds(7))
                            if !Task.isCancelled { player.verdict = nil }
                        }
                }
            }
            // Below the strip of other games, where there is one.
            .padding(.top, games.isEmpty ? 50 : 130)
            .padding(.trailing, 60)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
            .ignoresSafeArea()
            .allowsHitTesting(false)
            .transition(.opacity)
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
        if gliding { player.dropGlide(); return }
        if let drawer, popped { popped = false; focus = .tab(drawer); wake(); return }
        if drawer != nil { drawer = nil; focus = .bar; wake(); return }
        if menu != nil { menu = nil; wake(); return }
        if listing { listing = false; return }
        if !overlay, offer != nil { player.decline(); focus = .bar; return }
        if player.failure == nil, overlay || onButtons { clear() } else if live, player.paused, player.rewindable, app.preferences.askPause { asking = true } else if asksExit { askExit() } else { leave() }
    }

    /// Only with a place to lose. During the credits it counts as watched, and before the picture is there nothing has begun.
    private var asksExit: Bool {
        guard app.preferences.askExit, player.failure == nil, player.hasPicture, !live, !player.item.isRecording, player.item.past == nil else { return false }
        return player.duration <= 0 || Double(player.seconds) < Double(player.duration) * 0.95
    }

    /// Pausing also saves the place, before anything is answered.
    private func askExit() {
        held = !player.paused
        if held { player.togglePause() }
        // Read here: read by the alert itself, the whole player would be redrawn every second.
        leftAt = player.seconds
        exiting = true
    }

    /// Nothing but the picture.
    private func clear() {
        overlay = false
        menu = nil
        drawer = nil
        popped = false
        focus = .bar
        if offer != nil { reachOffer() }
    }

    /// With nothing else on the picture, one click is enough for what is offered. It has to be on screen before it can take the highlight.
    private func reachOffer() {
        Task {
            for wait in [60, 200, 300] {
                try? await Task.sleep(for: .milliseconds(wait))
                guard offer != nil, !overlay, focus != .offer else { return }
                focus = .offer
            }
        }
    }

    private func leave() {
        let item = player.item
        player.handOver()
        app.leave(item)
    }

    private func click() {
        if gliding { player.land(); return }
        if player.aim != nil { player.settle(); wake(); return }
        // The first click only shows the time bar. A paused picture plays on, since that is what the click is for then.
        if player.paused || overlay && player.hasPicture { player.togglePause() }
        wake()
    }

    private func move(_ direction: MoveCommandDirection) {
        if !live, direction == .left || direction == .right { step(direction == .left); return }
        // A finger on its way through time also drifts up and down.
        if gliding { return }
        let hidden = !overlay
        wake()
        switch direction {
        // The highlight finds its own way up. This is for when it doesn't.
        case .up: if !hidden { if live { reach(.button("channels")) } else if !swiping { open() } }
        case .down: if !live, !swiping { open() }
        case .left: side(.leftArrow, hidden)
        case .right: side(.rightArrow, hidden)
        default: break
        }
    }

    /// Movies and episodes: a press on the ring jumps, or moves the aim while there is one. A swipe is not a press, though tvOS reports both.
    private func step(_ left: Bool) {
        let arrow: UIPress.PressType = left ? .leftArrow : .rightArrow
        Task {
            for _ in 0..<4 {
                if remote.pressedJustNow(arrow) { break }
                if remote.swipedJustNow || swiping { return }
                try? await Task.sleep(for: .milliseconds(40))
            }
            guard focus == .bar, !busy else { return }
            if gliding { player.glide(by: left ? -10 : 10); return }
            player.seek(left ? -10 : 30)
            wake()
        }
    }

    /// Live TV: a swipe goes back and forth in time, and so does a press on the ring once the time bar is up.
    /// Before that, or where there is no going back, a press to the left opens the channels.
    private func side(_ arrow: UIPress.PressType, _ hidden: Bool) {
        let left = arrow == .leftArrow
        guard player.rewindable else { if left { listing = true }; return }
        Task {
            for _ in 0..<4 {
                if remote.pressedJustNow(arrow) {
                    if !hidden { skip(left ? -10 : 10) } else if left { listing = true }
                    return
                }
                if remote.swipedJustNow { return }
                try? await Task.sleep(for: .milliseconds(40))
            }
            // Remotes that tell neither.
            if focus == .bar, !busy { skip(left ? -10 : 10) }
        }
    }

    private func skip(_ seconds: Double) {
        // Nothing lies ahead of live.
        if seconds > 0, player.behind == nil { return }
        player.scrub(by: seconds)
        player.settle(after: 0.6)
    }

    /// The tabs have to be on screen before one can take the highlight.
    private func open() {
        guard player.failure == nil, drawer == nil else { return }
        drawer = .tracks
        popped = false
        Task {
            for wait in [60, 200, 300] {
                try? await Task.sleep(for: .milliseconds(wait))
                guard drawer != nil, focus == .bar || focus == nil else { return }
                focus = .tab(.tracks)
            }
        }
    }

    private func reach(_ target: PlayerTarget) {
        Task {
            try? await Task.sleep(for: .milliseconds(150))
            if focus == .bar, showing, !swiping { focus = target }
        }
    }

    // MARK: Controls

    /// The time bar stays where it is, seen or unseen, and holds the highlight whenever nothing else does.
    /// So the remote always reaches the player, and showing the controls never has to move the highlight.
    private var controls: some View {
        let arrival: AnyTransition = moves ? .opacity.combined(with: .offset(y: 36)) : .opacity
        return ZStack(alignment: .bottom) {
            if showing || gliding {
                LinearGradient(stops: [.init(color: .clear, location: 0.42), .init(color: .black.opacity(0.55), location: 0.72),
                                       .init(color: .black.opacity(0.94), location: 1)], startPoint: .top, endPoint: .bottom)
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
                    .transition(.opacity)
            }
            VStack(spacing: 14) {
                // While a swipe aims, what it is stays above the line, as the viewer's place in it.
                if showing || gliding {
                    VStack(alignment: .leading, spacing: 26) {
                        HStack(alignment: .bottom, spacing: 30) {
                            TimelineView(.periodic(from: .now, by: 1)) { context in heading(at: context.date) }
                            Spacer(minLength: 0)
                            // The side panel has its buttons itself.
                            if !live, !sideMenu { menuView(drawer, side: false).disabled(gliding) }
                        }
                        if live { buttons }
                    }
                    // As wide as the time bar, so that going up from it always ends up on a button.
                    .frame(maxWidth: .infinity, alignment: .leading)
                    // Room for the time above where the swipe is heading.
                    .padding(.bottom, gliding ? 34 : 0)
                    .focusSection()
                    .transition(arrival)
                }
                Button(action: click) {
                    ZStack(alignment: .bottom) {
                        Color.white.opacity(0.001)
                        if showing || gliding {
                            TimelineView(.periodic(from: .now, by: 1)) { context in
                                VStack(spacing: 12) { timeline(at: context.date) }
                            }
                            .foregroundStyle(Color.white)
                            .transition(arrival)
                        }
                    }
                    .frame(height: 92)
                }
                .buttonStyle(UnseenStyle())
                .focused($focus, equals: .bar)
                .disabled(busy || player.failure != nil)
                .onMoveCommand(perform: move)
                .accessibilityLabel(player.paused ? "Play" : "Pause")
            }
            // The time bar makes room for the side panel.
            .padding(.trailing, sideMenu && drawer != nil && showing ? 660 : 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
    }

    @ViewBuilder private func heading(at now: Date) -> some View {
        let on = guide.first { $0.isOn(at: moment(now)) }
        let play = player.aimedPlay
        HStack(alignment: .center, spacing: 28) {
            if live { ChannelLogo(item: player.item, size: CGSize(width: 150, height: 94)) }
            VStack(alignment: .leading, spacing: 8) {
                if live {
                    HStack(spacing: 16) {
                        Text(play.flatMap { $0.score } ?? player.item.title)
                            .font(.system(size: 28, weight: .semibold)).foregroundStyle(Theme.secondary)
                        LiveBadge(behind: player.behind ?? 0)
                        if app.recordings.running(on: player.item) != nil { RecordingBadge() }
                    }
                }
                Text(live ? play?.title ?? on?.title ?? Sharpness.title(player.item) : player.item.title)
                    .font(.system(size: 54, weight: .heavy))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                if let subtitle = player.item.subtitle, player.item.kind == .episode || player.item.past != nil || player.item.isRecording {
                    Text(subtitle).font(.system(size: 28, weight: .medium)).foregroundStyle(Theme.secondary).lineLimit(1)
                }
            }
        }
        .frame(maxWidth: 1000, alignment: .leading)
    }

    @ViewBuilder private func timeline(at now: Date) -> some View {
        let lit = focus == .bar
        if live {
            let seen = moment(now)
            if let on = guide.first(where: { $0.isOn(at: seen) }) {
                let length = max(1, on.end.timeIntervalSince(on.start))
                let place = { (date: Date) in min(1, max(0, date.timeIntervalSince(on.start) / length)) }
                let goals = player.plays.map { (date: now.addingTimeInterval($0.at - player.edge), score: $0.score) }.filter { $0.date >= on.start && $0.date < on.end }
                Scrubber(fraction: place(seen), lit: lit, kept: player.rewindable ? place(now.addingTimeInterval(-player.reach))...place(now) : nil,
                         dots: goals.map { place($0.date) })
                    .overlay { TimelineNames(names: goals.map { TimelineName(at: place($0.date), text: $0.score) }) }
                times(left: clock(on.start), right: guide.first { $0.start >= on.end }.map { "Next at \(clock($0.start)): \($0.title)" },
                      remaining: Int(on.end.timeIntervalSince(seen)))
            } else if player.rewindable, player.reach > 10 {
                Scrubber(fraction: 1 - Double(player.behind ?? 0) / player.reach, lit: lit, kept: 0...1,
                         dots: player.plays.map { ($0.at - player.oldest) / player.reach })
                    .overlay { TimelineNames(names: player.plays.map { TimelineName(at: ($0.at - player.oldest) / player.reach, text: $0.score) }) }
                times(left: "-" + Clock.text(Int(player.reach)), right: "Live", remaining: nil)
            } else {
                Scrubber(fraction: 1, lit: lit)
                times(left: "Live", right: nil, remaining: nil)
            }
        } else {
            let total = max(1, player.duration)
            let rest = max(0, player.duration - player.seconds)
            Scrubber(fraction: Double(player.seconds) / Double(total), lit: lit, marks: player.chapters.map { Double($0) / Double(total) },
                     striped: player.parts.map { Double($0.start) / Double(total)...max(Double($0.start), Double($0.end ?? total)) / Double(total) }, aim: player.glide.map { $0 / Double(total) })
                .overlay {
                    if player.glide == nil {
                        let starts = player.chapters
                        TimelineNames(names: starts.indices.map { i -> TimelineName in
                            let end = i + 1 < starts.count ? starts[i + 1] : total
                            return TimelineName(at: Double(starts[i]) / Double(total), room: Double(end - starts[i]) / Double(total), text: player.chapterName(i))
                        })
                    }
                }
                .overlay {
                    if let aim = player.glide {
                        let chapter = player.chapters.lastIndex { $0 <= Int(aim) }
                        GlideLabel(fraction: aim / Double(total), time: Clock.text(Int(aim)), chapter: chapter.map { player.chapterName($0) })
                    }
                }
            // While aiming: how far the jump is beside where it is now, and what would be left from there.
            times(left: Clock.text(player.seconds), jump: player.glide.map { Scrub.delta(Int($0) - player.seconds) },
                  right: player.duration > 0 && player.glide == nil ? "Ends at \(clock(now.addingTimeInterval(Double(rest) / Double(player.speed))))" : nil,
                  remaining: player.duration > 0 ? max(0, player.duration - Int(player.glide ?? Double(player.seconds))) : nil)
        }
    }

    /// The moment in the broadcast that is on screen, or that a swipe is heading for.
    private func moment(_ now: Date) -> Date { now.addingTimeInterval(-Double(player.behind ?? 0)) }

    private func times(left: String, jump: String? = nil, right: String?, remaining: Int?) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 22) {
            Text(left)
            if let jump { Text(jump).foregroundStyle(Theme.secondary) }
            Spacer()
            if let right { Text(right).foregroundStyle(Theme.faint).lineLimit(1) }
            if let remaining { Text("-" + Clock.text(remaining)) }
        }
        .font(.system(size: 30, weight: .medium))
        .monospacedDigit()
    }

    private func clock(_ date: Date) -> String { date.timeOfDay }

    private func menuView(_ tab: PlayerDrawer.Tab?, side: Bool) -> some View {
        PlayerDrawer(player: player, tab: tab, popped: popped, side: side, focus: $focus,
                     pop: { if !side { popped = true }; wake() },
                     panel: { page = $0; options = true },
                     close: { drawer = nil; popped = false; focus = .bar; wake() })
    }

    // MARK: Buttons

    private var buttons: some View {
        let item = player.item
        let show = guide.first { $0.isOn(at: Date()) }
        return HStack(spacing: 16) {
            pill("channels", "Channels") { menu = nil; listing = true }
            if player.lastChannel != nil { pill("last", "Last channel") { player.goBack() } }
            if let show, let source = app.archived(item), CatchUp.reaches(source, show.start) {
                pill("over", "Start over") { player.close(); app.startOver(show, on: item) }
            }
            let recording = app.recordings.running(on: item)
            pill("record", recording == nil ? "Record" : "Stop recording") {
                if let recording { app.recordings.stop(recording.id) } else { app.recordings.record(item, show, app) }
                wake()
            }
            pill("multi", "Multiview") { player.close(); app.multiview(player.queue, at: player.index) }
            pill("tracks", "Audio & CC") { toggle(.tracks) }
            pill("more", "More") { menu = nil; page = .top; options = true }
        }
        // A long swipe through time shouldn't slip off the time bar.
        .disabled(swiping)
        .overlay(alignment: .bottomTrailing) {
            if let menu { popover(menu).offset(y: -100).transition(.opacity) }
        }
    }

    private func pill(_ id: String, _ name: String, action: @escaping () -> Void) -> some View {
        Button(name, action: action).buttonStyle(PillStyle()).focused($focus, equals: .button(id))
    }

    private func toggle(_ which: Menu) { menu = menu == which ? nil : which; wake() }

    private func popover(_ which: Menu) -> some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 4) {
                label("Audio")
                choices("No other audio in this stream", from: 0, player.audioTracks.map { track in
                    Choice(name: track.name, on: track.id == player.audioTrack) { player.choose(audio: track) }
                })
                label("Subtitles")
                choices(player.onAether || player.range == nil ? "No subtitles in this stream" : "No subtitles while in \(player.range ?? "HDR")", from: 100, player.subtitleTracks.map { track in
                    Choice(name: track.name, on: track.id == player.subtitleTrack) { player.choose(subtitle: track) }
                })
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

    private func label(_ text: String) -> some View {
        Text(text).font(.system(size: 22, weight: .heavy)).foregroundStyle(Theme.faint).padding(.horizontal, 22).padding(.top, 8)
    }

    /// The first list takes the highlight as the menu opens. The numbers of the second begin further on.
    @ViewBuilder private func choices(_ empty: String, from: Int, _ list: [Choice]) -> some View {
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
            .focused($focus, equals: .choice(from + i))
            .onAppear { if from == 0, choice.on || (i == 0 && !list.contains(where: \.on)) { focus = .choice(i) } }
        }
    }

    // MARK: Channel list

    /// Brings the channel that is on to the middle, with the highlight on it. Once isn't enough: while the list slides in it doesn't
    /// have its final place yet, and taking the highlight scrolls it again. This stops as soon as the viewer moves on.
    private func highlight(_ scroll: ScrollViewProxy) async {
        let now = player.item.id
        for wait in [0, 60, 200, 300] {
            try? await Task.sleep(for: .milliseconds(wait))
            if Task.isCancelled { return }
            if case .row(let id)? = focus, id != now { return }
            scroll.scrollTo(now, anchor: .center)
            focus = .row(now)
        }
    }

    private var channelList: some View {
        HStack {
            ScrollViewReader { scroll in
                LongList(spacing: 6, room: 24) {
                    ForEach(Array(player.queue.enumerated()), id: \.element.id) { i, channel in
                        Button { player.switchTo(i); listing = false } label: {
                            HStack(spacing: 20) {
                                ChannelLogo(item: channel)
                                ChannelLine(channel: channel)
                            }
                            // All as high, also before the guide is there: the list has to know where a row far down will be.
                            .frame(height: 64)
                        }
                        .buttonStyle(RowStyle(selected: i == player.index))
                        .focused($focus, equals: .row(channel.id))
                    }
                }
                .task { await highlight(scroll) }
            }
            .frame(width: 620)
            .clipShape(RoundedRectangle(cornerRadius: Theme.panelRadius, style: .continuous))
            .glassPanel()
            Spacer()
        }
        .focusSection()
    }
}

/// Where a swipe is heading: the time and the chapter, just above the line.
private struct GlideLabel: View {
    let fraction: Double
    let time: String
    let chapter: String?
    private let width: CGFloat = 600

    var body: some View {
        GeometryReader { box in
            let at = box.size.width * min(1, max(0, fraction))
            HStack(spacing: 16) {
                Text(time).monospacedDigit()
                if let chapter { Text(chapter).foregroundStyle(Theme.secondary).lineLimit(1) }
            }
            .font(.system(size: 28, weight: .semibold))
            // Over its place on the line, but never past the ends.
            .frame(width: width, alignment: at < width / 2 ? .leading : at > box.size.width - width / 2 ? .trailing : .center)
            .offset(x: min(box.size.width - width, max(0, at - width / 2)), y: -40)
        }
        .allowsHitTesting(false)
        .accessibilityElement(children: .combine)
    }
}

/// "Skip intro" and the like.
private struct OfferCard: View {
    let offer: EpisodeMarks.Offer
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            if case .skip(let kind, _) = offer { Label("Skip \(kind.rawValue)", systemImage: "forward.fill") }
            if case .lighter(let version) = offer { Label("Slow connection: play \(version)", systemImage: "wifi.exclamationmark") }
        }
        .buttonStyle(PillStyle())
    }
}

/// The next episode: what it is, how long until it starts, and the way to stay with the credits.
private struct NextCard: View {
    let player: PlayerModel
    var focus: FocusState<PlayerTarget?>.Binding
    let play: () -> Void
    let watch: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Next episode" + (player.countdown.map { " in \($0)" } ?? ""))
                .font(.system(size: 23, weight: .heavy)).foregroundStyle(Theme.secondary).monospacedDigit()
            if let next = player.next {
                if let art = next.art {
                    Art(url: art, maxPixel: 800) { Color.white.opacity(0.08) }
                        .frame(width: 520, height: 180)
                        .clipShape(Theme.badge)
                }
                Text(next.subtitle ?? next.title).font(.system(size: 30, weight: .bold)).lineLimit(2)
                if let length = player.about?.lengths[next.streamID] {
                    Text(length).font(.system(size: 22, weight: .medium)).foregroundStyle(Theme.faint)
                }
            }
            HStack(spacing: 16) {
                Button("Play now", action: play).buttonStyle(PillStyle(primary: true)).focused(focus, equals: .offer)
                Button("Watch credits", action: watch).buttonStyle(PillStyle()).focused(focus, equals: .decline)
            }
        }
        .frame(width: 520, alignment: .leading)
        .padding(28)
        .glassPanel(radius: 30)
    }
}

/// Over a movie or an episode that has been paused for a while.
private struct PauseCard: View {
    let player: PlayerModel

    var body: some View {
        let item = player.item
        let length = player.about?.lengths[item.streamID]
        let line = [item.kind == .episode ? item.subtitle : nil, length].compactMap { $0 }.joined(separator: " · ")
        return HStack(spacing: 56) {
            if let art = item.art {
                Art(url: art, maxPixel: 800, smart: true) { Color.white.opacity(0.08) }
                    .frame(width: 360, height: 540)
                    .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                    .entrance(0, rise: 24, always: true)
            }
            VStack(alignment: .leading, spacing: 18) {
                Text("PAUSED").font(.system(size: 22, weight: .heavy)).foregroundStyle(Theme.faint).entrance(1, rise: 24, always: true)
                Text(item.title).font(.system(size: 62, weight: .heavy)).lineLimit(2).entrance(2, rise: 24, always: true)
                if !line.isEmpty { Text(line).font(.system(size: 28, weight: .medium)).foregroundStyle(Theme.secondary).entrance(3, rise: 24, always: true) }
                if let plot = player.about?.plot { Text(plot).font(.system(size: 26)).foregroundStyle(Theme.secondary).lineLimit(6).entrance(4, rise: 24, always: true) }
            }
            .frame(maxWidth: 900, alignment: .leading)
        }
        .padding(.horizontal, 90)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(LinearGradient(colors: [.black.opacity(0.92), .black.opacity(0.7), .clear], startPoint: .leading, endPoint: .trailing))
        .ignoresSafeArea()
        .allowsHitTesting(false)
        // Here and not on the player, whose body is as long as the compiler can take.
        .onAppear { player.cardUp = true }
        .onDisappear { player.cardUp = false }
    }
}

/// Real 4K or not, or real 1080p or not.
private struct VerdictCard: View {
    let verdict: Verdict

    var body: some View {
        HStack(spacing: 20) {
            Image(systemName: verdict.real ? "checkmark.seal.fill" : "arrow.up.left.and.arrow.down.right").font(.system(size: 34, weight: .semibold))
            VStack(alignment: .leading, spacing: 4) {
                Text(verdict.title).font(.system(size: 28, weight: .bold))
                Text(verdict.note).font(.system(size: 22, weight: .medium)).foregroundStyle(Theme.secondary)
            }
        }
        .lineLimit(1)
        .padding(.horizontal, 28)
        .padding(.vertical, 20)
        .glassPanel(radius: 28)
        .accessibilityElement(children: .combine)
    }
}

/// The score of the game on this channel.
private struct ScoreBox: View {
    let game: Game

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach([game.away, game.home].compactMap { $0 }, id: \.self) { side in
                HStack(spacing: 22) {
                    Text(side.team.short).frame(maxWidth: .infinity, alignment: .leading)
                    Text(side.score ?? "–").font(.system(size: 30, weight: .heavy)).monospacedDigit()
                }
            }
            if !game.status.isEmpty { Text(game.status).font(.system(size: 20, weight: .semibold)).foregroundStyle(Theme.faint) }
        }
        .font(.system(size: 26, weight: .bold))
        .lineLimit(1)
        .frame(width: 300)
        .padding(22)
        .glassPanel(radius: 14)
    }
}

/// `at` and `room` are parts of the whole line. Without a room the words sit centered over their place.
private struct TimelineName {
    let at: Double
    var room: Double?
    let text: String
}

/// Words over the timeline: chapters where there is room for them, scores over their marks.
private struct TimelineNames: View {
    let names: [TimelineName]

    var body: some View {
        GeometryReader { box in
            ZStack(alignment: .topLeading) {
                Color.clear
                ForEach(Array(names.enumerated()), id: \.offset) { _, name in
                    let width = name.room.map { box.size.width * $0 - 12 } ?? 220
                    if width >= 110 {
                        Text(name.text)
                            .font(.system(size: 19, weight: .semibold))
                            .foregroundStyle(Theme.secondary)
                            .lineLimit(1)
                            .frame(width: width, alignment: name.room == nil ? .center : .leading)
                            .offset(x: box.size.width * name.at - (name.room == nil ? width / 2 : 0), y: -20)
                    }
                }
            }
        }
        .allowsHitTesting(false)
    }
}

/// Slanted lines, for what can be jumped over.
private struct Stripes: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        for x in stride(from: rect.minX - rect.height, to: rect.maxX, by: 11) {
            path.move(to: CGPoint(x: x, y: rect.maxY))
            path.addLine(to: CGPoint(x: x + rect.height, y: rect.minY))
        }
        return path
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
                ShieldWait(height: 120)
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
            Text(Sharpness.title(channel)).font(.system(size: 27, weight: .semibold))
            if let now { Text(now).font(.system(size: 22, weight: .medium)).opacity(0.6) }
        }
        .lineLimit(1)
        .task {
            // What is known already shows at once.
            if let known = app.guideAtHand(channel) { now = known.first { $0.isOn(at: Date()) }?.title; return }
            // Rows flying past during a fast scroll ask for nothing.
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled else { return }
            now = await app.guide(channel).first { $0.isOn(at: Date()) }?.title
        }
    }
}

/// Thin timeline, cut at each chapter, with a small marker at the current position. Both grow under the highlight.
private struct Scrubber: View {
    let fraction: Double
    let lit: Bool
    var marks: [Double] = []
    /// Recap, intro and credits.
    var striped: [ClosedRange<Double>] = []
    /// The part of live TV that can be gone back to.
    var kept: ClosedRange<Double>?
    /// Scores.
    var dots: [Double] = []
    /// Where a swipe is heading. The line itself stays at the picture.
    var aim: Double?
    @Environment(\.rainbow) private var rainbow

    var body: some View {
        GeometryReader { box in
            let width = box.size.width
            // Beside the rainbow outline the marker is plain white.
            let marker = rainbow ? Color.white : Theme.accent
            let position = width * min(1, max(0, fraction))
            let grown = lit && aim == nil
            let thick: CGFloat = grown ? 17 : 9
            let knob = CGSize(width: grown ? 12 : 6, height: grown ? 36 : 15)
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
                            Rectangle().fill(Color.white).frame(width: min(length, max(0, position - start)))
                        }
                        .overlay(alignment: .leading) {
                            ZStack(alignment: .leading) {
                                ForEach(Array(striped.enumerated()), id: \.offset) { _, part in
                                    Stripes().stroke(Color.gray.opacity(0.9), lineWidth: 4)
                                        .frame(width: max(0, width * (part.upperBound - part.lowerBound)))
                                        .clipped()
                                        .offset(x: width * part.lowerBound - start)
                                }
                            }
                        }
                        .clipShape(Capsule())
                        .frame(width: length, height: thick)
                        .offset(x: start)
                }
                ForEach(Array(dots.enumerated()), id: \.offset) { _, dot in
                    RoundedRectangle(cornerRadius: 2).fill(Color.white).frame(width: 11, height: 11)
                        .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color.black, lineWidth: 3).padding(-3))
                        .offset(x: min(width - 11, max(0, width * dot - 5.5)))
                        .transition(.scale.combined(with: .opacity))
                }
                Capsule().fill(marker).frame(width: knob.width, height: knob.height)
                    .shadow(color: .black.opacity(lit ? 0.6 : 0), radius: 6)
                    .opacity(aim == nil ? 1 : 0.45)
                    .offset(x: min(width - knob.width, max(0, position - knob.width / 2)))
                if let aim {
                    Capsule().fill(marker).frame(width: 6, height: 26)
                        .shadow(color: .black.opacity(0.7), radius: 6)
                        .offset(x: min(width - 8, max(0, width * aim - 4)))
                }
            }
            .frame(height: 36)
            .animation(Theme.spring, value: lit)
        }
        .frame(height: 36)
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

/// Over a paused picture. It turns into the sign for playing before it goes.
private struct PauseSign: View {
    let paused: Bool
    @Environment(\.motion) private var motion
    @State private var resuming = false

    var body: some View {
        ZStack {
            if paused || resuming {
                Image(systemName: paused ? "pause.fill" : "play.fill")
                    .contentTransition(motion.icons == .still ? .identity : .symbolEffect(.replace))
                    .font(.system(size: 54, weight: .bold))
                    .frame(width: 130, height: 130)
                    .glassPanel(radius: 65)
                    .transition(.opacity)
            }
        }
        .allowsHitTesting(false)
        .animation(.easeOut(duration: 0.2), value: paused)
        .animation(.easeOut(duration: 0.2), value: resuming)
        .onChange(of: paused) { _, now in resuming = !now && motion.icons != .still }
        .task(id: resuming) {
            guard resuming else { return }
            try? await Task.sleep(for: .milliseconds(450))
            if !Task.isCancelled { resuming = false }
        }
    }
}

/// Beside the channel's name while it is being recorded.
struct RecordingBadge: View {
    var body: some View {
        HStack(spacing: 9) {
            Circle().fill(Color(red: 1, green: 0.27, blue: 0.27)).frame(width: 13, height: 13)
            Text("REC").font(.system(size: 20, weight: .heavy))
        }
        .padding(.horizontal, 15)
        .padding(.vertical, 7)
        .background(Color.black.opacity(0.5), in: Theme.badge)
        .accessibilityLabel("Recording")
    }
}
