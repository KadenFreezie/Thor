import SwiftUI
import AVFoundation
import UIKit.UIGestureRecognizerSubclass

/// A channel or a film on the whole screen. The playing is the Apple TV's (App/PlayerModel.swift): this is what you see and touch.
struct PhonePlayer: View {
    let watching: PhoneWatching
    @Environment(PhoneModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @Environment(\.horizontalSizeClass) private var sideways
    @Environment(\.verticalSizeClass) private var upright
    /// Made once the screen is up, so that no engine is set up at every redraw.
    @State private var player: PlayerModel?
    /// Thor is in the background.
    @State private var resting = false
    @State private var controls = true
    @State private var info = false
    @State private var scores = false
    @State private var finding = false
    /// Where the finger has the time bar.
    @State private var scrub: Double?
    @State private var touched = Date()
    @State private var width: CGFloat = 0
    /// Which way the last double tap went, while that is said on the screen.
    @State private var skipped = 0
    @State private var skips = 0

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if let player { screen(player) }
        }
        // White over the picture: the accent would be a lot of color there.
        .tint(.white)
        .statusBarHidden()
        // Every touch keeps the buttons: on a button, a menu, the time bar or a row that scrolls.
        .background(Touches { if Date().timeIntervalSince(touched) > 0.5 { touched = Date() } })
        .onAppear {
            turn(.landscape)
            if player == nil { player = PlayerModel(model.request(watching), app: model) }
        }
        .onDisappear {
            player?.close()
            turn(.allButUpsideDown)
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
        .onChange(of: phase) { _, now in
            guard let player else { return }
            // With a picture in picture coming up it goes on: the loop below stops it if none did.
            if now == .background, !UserDefaults.standard.bool(forKey: "phoneBackgroundSound"), !player.pipPossible, !player.pipActive { resting = true; player.suspend() } else if now == .active, resting {
                resting = false
                // A film stays paused where it was. A channel is opened anew: its connection is long gone.
                if player.item.isLive { player.goOn() }
            }
        }
        .onChange(of: player?.finished) { _, done in if done == true { dismiss() } }
        .task {
            // The buttons leave on their own while something is playing.
            var away = 0
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                if let player, UIApplication.shared.applicationState == .background { player.logAway() }
                // Left without a little window, or its window was closed: nothing plays on unseen.
                if let player, !resting, UIApplication.shared.applicationState == .background, !player.pipActive,
                   !UserDefaults.standard.bool(forKey: "phoneBackgroundSound") {
                    away += 1
                    if away > 1 { resting = true; player.suspend() }
                } else {
                    away = 0
                }
                // An open menu is being read: hiding the buttons would close it.
                if Touches.menuOpen { touched = max(touched, Date()) }
                if controls, let player, !player.paused, !player.buffering, scrub == nil, Date().timeIntervalSince(touched) > Double(model.preferences.controlsTime) { controls = false }
            }
        }
    }

    @ViewBuilder private func screen(_ player: PlayerModel) -> some View {
        VideoSurface(view: player.surface).ignoresSafeArea().allowsHitTesting(false)
        Color.black.opacity(0.001).ignoresSafeArea()
            // Twice on either side goes 15 seconds, where there is a way back and forth.
            .gesture(SpatialTapGesture(count: 2).onEnded { tap in
                guard !player.item.isLive || player.rewindable else { return }
                let back = tap.location.x < width / 2
                player.seek(back ? -15 : 15, after: 0)
                skipped = back ? -1 : 1
                skips += 1
            }.exclusively(before: TapGesture().onEnded {
                if info { info = false } else { controls.toggle(); touched = Date() }
            }))
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            .sensoryFeedback(.impact, trigger: skips)
        // Darker only where the words and buttons are.
        if controls {
            LinearGradient(stops: [.init(color: .black.opacity(0.7), location: 0), .init(color: .clear, location: 0.3),
                                   .init(color: .clear, location: 0.5), .init(color: .black.opacity(0.88), location: 1)],
                           startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea().allowsHitTesting(false)
        }
        if skipped != 0 {
            Label("15 seconds", systemImage: skipped < 0 ? "gobackward.15" : "goforward.15")
                .padding(.horizontal, 18).padding(.vertical, 12).glassEffect(.regular, in: PhoneShape.card)
                .frame(maxWidth: .infinity, alignment: skipped < 0 ? .leading : .trailing)
                .padding(.horizontal, 40).offset(y: controls ? -90 : 0)
                .allowsHitTesting(false)
                .transition(.opacity)
                .task(id: skips) {
                    try? await Task.sleep(for: .milliseconds(700))
                    if !Task.isCancelled { skipped = 0 }
                }
        }
        if let failure = player.failure {
            VStack(spacing: 12) {
                Text(player.item.isLive ? "This channel didn't play" : "This didn't play").font(.headline)
                ScrollView { Text(failure).font(.caption).foregroundStyle(.secondary) }.frame(maxHeight: 140)
                Button("Try Again") { player.tryAgain() }.buttonStyle(.glass)
            }
            .padding(24)
        } else if player.buffering || !player.hasPicture {
            ProgressView().controlSize(.large).allowsHitTesting(false)
        }
        Color.clear.frame(width: 0, height: 0)
            .task(id: "\(player.item.id)|\(player.rewindable && model.preferences.bigPlays)") { await follow(player) }
        if controls { buttons(player) }
        if info { panel(player) }
        if scores { strip }
        offer(player)
        Color.clear.frame(width: 0, height: 0).sheet(isPresented: $finding) { PhoneSubtitleSearch(player: player).environment(model) }
    }

    private func buttons(_ player: PlayerModel) -> some View {
        let item = player.item
        let name = model.guide(item).first?.title ?? item.title
        // The channel is not said twice where there is no guide.
        let under = [name == item.title ? nil : item.title, player.range, player.sourceName].compactMap { $0 }.joined(separator: " · ")
        // An iPhone held upright has no room for the name among the buttons: it goes under them.
        let narrow = sideways == .compact && upright == .regular
        let titles = VStack(alignment: .leading) {
            Text(name).font(.headline).lineLimit(1)
            if !under.isEmpty { Text(under).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
        }
        return VStack {
            HStack(spacing: 10) {
                round("xmark", "Close") { dismiss() }
                if !narrow { titles }
                Spacer()
                if player.onAether { round("pip.enter", "Picture in picture") { player.togglePip() } }
                copies(player)
                fit(player)
                sleep(player)
                if item.isLive {
                    Button { touched = Date(); model.toggleFavourite(item) } label: { PhoneHeart(on: model.isFavourite(item)).frame(width: 24, height: 24) }
                        .buttonStyle(.glass)
                        .accessibilityLabel("Favorite")
                } else {
                    Menu {
                        ForEach([0.75, 1, 1.25, 1.5, 2] as [Float], id: \.self) { speed in
                            Button((player.speed == speed ? "✓ " : "") + "\(speed.formatted())×") { player.choose(speed: speed) }
                        }
                    } label: { Image(systemName: "speedometer").frame(width: 24, height: 24) }.buttonStyle(.glass)
                }
            }
            if narrow { titles.frame(maxWidth: .infinity, alignment: .leading) }
            Spacer()
            HStack(spacing: 44) {
                let moves = !item.isLive || player.rewindable
                if moves { round("gobackward.15", "Back 15 seconds", big: true) { player.seek(-15, after: 0) } }
                round(player.paused ? "play.fill" : "pause.fill", player.paused ? "Play" : "Pause", big: true) { player.togglePause() }
                if moves { round("goforward.15", "Forward 15 seconds", big: true) { player.seek(15, after: 0) } }
            }
            Spacer()
            bigPlays(player)
            timeBar(player)
            HStack(spacing: 10) {
                Button("Info", systemImage: "info.circle") { controls = false; info = true }.buttonStyle(.glass)
                if !live.isEmpty, !model.sports.hidesScores { round("trophy.fill", "Scores") { scores.toggle() } }
                // From the start of what is on now, where the provider keeps it.
                if item.isLive, let now = model.guide(item).first, CatchUp.reaches(item, now.start) {
                    round("arrow.counterclockwise", "Start Over") { player.load([CatchUp.show(now, on: item)]) }
                }
                Spacer()
                if player.queue.count > 1 { round("chevron.up", item.isLive ? "Previous channel" : "Previous episode") { step(-1, player) } }
                tracks(player)
                if player.queue.count > 1 { round("chevron.down", item.isLive ? "Next channel" : "Next episode") { step(1, player) } }
            }
        }
        .padding()
        // A menu that was just opened is given time to be read: hiding the buttons would close it.
        .simultaneousGesture(TapGesture().onEnded { touched = Date().addingTimeInterval(10) })
    }

    /// Always there. Where nothing can be gone back to, it shows how far into the show on now this is.
    private func timeBar(_ player: PlayerModel) -> some View {
        let isLive = player.item.isLive
        let low = isLive ? player.oldest : 0, high = isLive ? player.edge : Double(player.duration)
        let at = isLive ? player.position : Double(player.seconds)
        let seeks = high - low > 5 && (!isLive || player.rewindable)
        let now = isLive ? model.guide(player.item).first : nil
        return HStack(spacing: 12) {
            if !isLive {
                Text(clock(scrub ?? at))
            } else if seeks {
                // The time of day the marker stands at.
                Text(time(Date().addingTimeInterval((scrub ?? at) - high)))
            } else if let now {
                Text(time(now.start))
            }
            if seeks {
                Slider(value: Binding(get: { min(high, max(low, scrub ?? at)) }, set: { scrub = $0; touched = Date() }), in: low...high, onEditingChanged: { dragging in
                    guard !dragging, let to = scrub else { return }
                    player.seek(Int(to - at), after: 0)
                    scrub = nil
                })
            } else {
                let part = isLive ? min(1, max(0, now?.part ?? 1)) : 0
                GeometryReader { space in
                    Capsule().fill(.white.opacity(0.25))
                        .overlay(alignment: .leading) { Capsule().fill(.white).frame(width: space.size.width * part) }
                }
                .frame(height: 8)
            }
            if isLive {
                if !seeks, let now { Text(time(now.end)) }
                Button { player.goLive() } label: {
                    HStack(spacing: 5) {
                        Circle().fill((player.behind ?? 0) < 5 ? Color.red : .gray).frame(width: 8, height: 8)
                        Text("LIVE").font(.caption.bold())
                    }
                }
                .buttonStyle(.glass)
            } else if player.duration > 0 {
                Text(clock(high))
            }
        }
        .font(.caption.weight(.semibold).monospacedDigit())
    }

    @ViewBuilder private func tracks(_ player: PlayerModel) -> some View {
        if !player.subtitleTracks.isEmpty || player.canFindText {
            Menu {
                ForEach(player.subtitleTracks) { one in Button(mark(one, player.subtitleTrack)) { player.choose(subtitle: one) } }
                if player.canFindText { Button("Find Subtitles", systemImage: "magnifyingglass") { finding = true } }
            } label: { Image(systemName: "captions.bubble").frame(width: 24, height: 24) }.buttonStyle(.glass)
        }
        if player.audioTracks.count > 1 {
            Menu {
                ForEach(player.audioTracks) { one in Button(mark(one, player.audioTrack)) { player.choose(audio: one) } }
            } label: { Image(systemName: "waveform").frame(width: 24, height: 24) }.buttonStyle(.glass)
        }
    }

    /// The other copies of this channel.
    @ViewBuilder private func copies(_ player: PlayerModel) -> some View {
        let all = model.versions(of: player.item)
        if all.count > 1 {
            Menu {
                ForEach(all) { one in
                    Button((one.id == player.item.id ? "✓ " : "") + one.title) {
                        model.pick(one, of: player.item)
                        player.swap(to: one)
                    }
                }
            } label: { Image(systemName: "square.stack").frame(width: 24, height: 24) }
            .buttonStyle(.glass)
            .accessibilityLabel("Version")
        }
    }

    /// Scores you have watched past, to go back to.
    @ViewBuilder private func bigPlays(_ player: PlayerModel) -> some View {
        if !player.plays.isEmpty {
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach(player.plays) { play in
                        Button { touched = Date(); player.seek(Int(play.at - player.position), after: 0) } label: {
                            VStack(alignment: .leading) {
                                Text(play.title).font(.caption.bold())
                                Text(play.score).font(.caption2).foregroundStyle(.secondary)
                            }
                        }
                        .buttonStyle(.glass)
                    }
                }
            }
            .scrollIndicators(.hidden)
        }
    }

    /// As on the Apple TV (App/PlayerScreen.swift): the game on screen is followed, for its marks on the timeline.
    private func follow(_ player: PlayerModel) async {
        let sports = model.sports
        guard player.item.isLive, player.rewindable, model.preferences.bigPlays, !sports.hidesScores else { return }
        var game: Game?, looks = 0
        try? await Task.sleep(for: .seconds(3))
        while !Task.isCancelled {
            if game == nil {
                let now = model.guide(player.item).first { $0.isOn(at: Date()) }
                game = GameFinder.game(on: player.item, showing: now, of: await sports.onNow())
            }
            if let known = game, let fresh = await sports.fresh(known) {
                if Task.isCancelled { return }
                player.note(fresh)
                if fresh.state == .final { game = nil }
            }
            looks += 1
            try? await Task.sleep(for: .seconds(game != nil ? 15 : looks < 3 ? 15 : 90))
        }
    }

    /// The picture's shape, and sound or subtitles that run early or late.
    private func fit(_ player: PlayerModel) -> some View {
        Menu {
            Picker("Shape", selection: Binding(get: { model.preferences.player.shape }, set: { model.preferences.player.shape = $0; player.dress() })) {
                ForEach(PlayerSettings.Shape.allCases, id: \.self) { Text($0.name).tag($0) }
            }
            .pickerStyle(.menu)
            Menu("Sound timing: \(player.soundDelay) ms") {
                Button("Earlier") { player.shiftSound(-100) }
                Button("Later") { player.shiftSound(100) }
            }
            if !player.item.isLive {
                Menu("Subtitle timing: \(player.textDelay) ms") {
                    Button("Earlier") { player.shiftText(-250) }
                    Button("Later") { player.shiftText(250) }
                    if player.canSync { Button("Line Up by Listening") { player.lineUp() } }
                }
            }
        } label: { Image(systemName: "slider.horizontal.3").frame(width: 24, height: 24) }
        .buttonStyle(.glass)
        .accessibilityLabel("Picture and sound")
    }

    private func sleep(_ player: PlayerModel) -> some View {
        Menu {
            ForEach([PlayerModel.Sleep.off, .minutes(15), .minutes(30), .minutes(60), .minutes(90), .end], id: \.self) { one in
                Button((player.sleep == one ? "✓ " : "") + one.name) {
                    player.setSleep(one, showEnds: model.guide(player.item).first?.end)
                }
            }
        } label: { Image(systemName: player.sleep == .off ? "moon" : "moon.fill").frame(width: 24, height: 24) }
        .buttonStyle(.glass)
        .accessibilityLabel("Sleep timer")
    }

    private func mark(_ track: Track, _ chosen: Int32) -> String { (track.id == chosen ? "✓ " : "") + track.name }

    private func panel(_ player: PlayerModel) -> some View {
        let on = model.guide(player.item)
        return ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                Button("Close", systemImage: "xmark") { info = false }.buttonStyle(.glass)
                Text(player.item.title).font(.title3.bold())
                if let now = on.first {
                    Text("NOW · \(time(now.start)) – \(time(now.end))").font(.caption).foregroundStyle(.secondary)
                    Text(now.title).font(.headline)
                    if let summary = now.summary { Text(summary).font(.subheadline).foregroundStyle(.secondary) }
                }
                if on.count > 1 {
                    Text("NEXT · \(time(on[1].start))").font(.caption).foregroundStyle(.secondary)
                    Text(on[1].title).font(.headline)
                }
                if let plot = player.about?.plot { Text(plot).font(.subheadline).foregroundStyle(.secondary) }
                if !player.item.isLive {
                    Button("Play from Beginning", systemImage: "play.fill") { player.seek(-player.seconds, after: 0); info = false }.buttonStyle(.glass)
                }
                ForEach(player.facts, id: \.name) { fact in LabeledContent(fact.name, value: fact.value).font(.caption) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(20)
        }
        .frame(width: 320)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 34))
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .trailing)
        .transition(.move(edge: .trailing))
        .task { player.showsFacts = true; await player.loadAbout() }
        .onDisappear { player.showsFacts = false }
    }

    private var live: [Game] { model.sports.ahead.filter { $0.state == .live } }

    /// The scores of what you follow, over the picture.
    private var strip: some View {
        VStack {
            ScrollView(.horizontal) {
                HStack(spacing: 10) {
                    ForEach(live) { PhoneGameCard(game: $0).frame(width: 240) }
                }
                .padding(.horizontal)
            }
            .scrollIndicators(.hidden)
            Spacer()
        }
        .padding(.top, 70)
        .transition(.move(edge: .top).combined(with: .opacity))
        .task {
            while !Task.isCancelled {
                await model.sports.loadAhead()
                try? await Task.sleep(for: .seconds(30))
            }
        }
    }

    /// Skip Intro, the next episode, or a lighter version.
    @ViewBuilder private func offer(_ player: PlayerModel) -> some View {
        if let offer = player.offer {
            VStack {
                Spacer()
                HStack {
                    Spacer()
                    Button("Hide", systemImage: "xmark") { player.decline() }.labelStyle(.iconOnly).buttonStyle(.glass)
                    Button(label(offer, player.countdown), systemImage: "forward.end.fill") { player.take(offer) }
                        .buttonStyle(.glassProminent).foregroundStyle(.black).controlSize(.large)
                }
            }
            .padding(.horizontal, 24)
            .padding(.bottom, controls ? 130 : 30)
            .transition(.move(edge: .trailing).combined(with: .opacity))
        }
    }

    private func label(_ offer: EpisodeMarks.Offer, _ countdown: Int?) -> String {
        switch offer {
        case .skip(let kind, _): return kind == .intro ? "Skip Intro" : kind == .recap ? "Skip Recap" : "Skip Credits"
        case .next: return countdown.map { "Next Episode in \($0)" } ?? "Next Episode"
        case .lighter(let name): return "Play \(name)"
        }
    }

    private func round(_ symbol: String, _ label: String, big: Bool = false, _ act: @escaping () -> Void) -> some View {
        Button { touched = Date(); act() } label: {
            Image(systemName: symbol).font(big ? .title : .body).frame(width: big ? 44 : 24, height: big ? 44 : 24)
        }
        .buttonStyle(.glass)
        .accessibilityLabel(label)
    }

    private func time(_ date: Date) -> String { date.timeOfDay }

    private func clock(_ seconds: Double) -> String {
        Duration.seconds(max(0, seconds)).formatted(.time(pattern: seconds < 3600 ? .minuteSecond : .hourMinuteSecond))
    }

    private func step(_ by: Int, _ player: PlayerModel) {
        let count = player.queue.count, next = player.index + by
        // Channels go round. Episodes stop at either end.
        if !player.item.isLive, !player.queue.indices.contains(next) { return }
        player.switchTo((next + count) % count)
    }

    private func turn(_ to: UIInterfaceOrientationMask) {
        guard UIDevice.current.userInterfaceIdiom == .phone,
              let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene else { return }
        scene.requestGeometryUpdate(.iOS(interfaceOrientations: to))
    }
}

/// Tells of every touch on the screen without taking any: it listens on the window, where the menus are too.
private struct Touches: UIViewRepresentable {
    let touched: () -> Void

    func makeUIView(context: Context) -> Watch { Watch() }
    func updateUIView(_ view: Watch, context: Context) { view.listener.touched = touched }
    static func dismantleUIView(_ view: Watch, coordinator: ()) { view.listener.view?.removeGestureRecognizer(view.listener) }

    /// A menu is a view of the system's own on top of the window.
    static var menuOpen: Bool {
        let window = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first
        return window?.subviews.contains { String(describing: type(of: $0)).contains("ContextMenu") } ?? false
    }

    final class Watch: UIView {
        let listener = Listener()
        override func didMoveToWindow() {
            super.didMoveToWindow()
            listener.view?.removeGestureRecognizer(listener)
            window?.addGestureRecognizer(listener)
        }
    }

    /// Never recognizes anything, so that whatever is under the finger works as before.
    final class Listener: UIGestureRecognizer, UIGestureRecognizerDelegate {
        var touched: () -> Void = {}

        init() {
            super.init(target: nil, action: nil)
            cancelsTouchesInView = false
            delaysTouchesEnded = false
            delegate = self
        }

        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) { touched() }
        override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) { touched() }
        override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) { touched(); state = .failed }
        override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) { state = .failed }

        func gestureRecognizer(_ one: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }
    }
}
