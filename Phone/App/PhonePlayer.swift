import SwiftUI
import AVFoundation
import ThorEngine

/// A channel or a film on the whole screen. Only AetherEngine so far: VLC comes later.
struct PhonePlayer: View {
    @Environment(PhoneModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    let list: [Playable]
    @State private var item: Playable
    /// Made once the screen is up: a default value here would set up an engine at every redraw.
    @State private var player: EnginePlayer?
    /// Thor is in the background.
    @State private var resting = false
    @State private var status: EnginePlayer.Status?
    @State private var captions: [EnginePlayer.Caption] = []
    @State private var attempt = 0
    @State private var controls = true
    @State private var info = false
    @State private var problem: String?
    /// Where the finger has the time bar.
    @State private var scrub: Double?
    @State private var touched = Date()
    /// What the Jellyfin server gave to open, and the asking for it.
    @State private var stream: JellyfinHome.Stream?
    @State private var asking: Task<Void, Never>?
    private let fromStart: Bool
    /// Intro, recap and credits of the episode that plays: from the file, or else looked up.
    @State private var marks = EpisodeMarks()
    @State private var found = EpisodeMarks()
    @State private var looked = false
    @State private var offer: EpisodeMarks.Offer?
    @State private var skipped: [EpisodeMarks.Offer] = []
    @State private var scores = false

    init(watching: PhoneWatching) {
        list = watching.list
        fromStart = watching.fromStart
        _item = State(initialValue: watching.item)
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if let player { PhoneSurface(view: player.view).ignoresSafeArea() }
            captionLines
            Color.black.opacity(controls ? 0.35 : 0.001).ignoresSafeArea()
                .onTapGesture { if info { info = false } else { controls.toggle(); touched = Date() } }
            if let problem {
                VStack(spacing: 12) {
                    Text(item.isLive ? "This channel didn't play" : "This didn't play").font(.headline)
                    ScrollView { Text(problem).font(.caption).foregroundStyle(.secondary) }.frame(maxHeight: 140)
                    Button("Try Again") { attempt = 0; open() }.buttonStyle(.glass)
                }
                .padding(24)
            } else if status?.hasPicture != true {
                ProgressView().controlSize(.large)
            }
            if controls { buttons }
            if info { panel }
            if scores { strip }
            skip
        }
        .animation(.snappy, value: info)
        .animation(.easeOut(duration: 0.2), value: controls)
        .statusBarHidden()
        .task { await watch() }
        .task(id: item.id) { await model.askGuide(item) }
        .onAppear { turn(.landscape) }
        .onDisappear {
            asking?.cancel()
            keep()
            report(.stopped)
            player?.stop()
            turn(.allButUpsideDown)
            UIApplication.shared.isIdleTimerDisabled = false
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
        // Coming back from another app, it is opened anew: its connection is long gone.
        .onChange(of: phase) { _, now in
            if now == .background { keep(); resting = true; player?.stop() } else if now == .active, resting { resting = false; attempt = 0; open() }
        }
    }

    private var paused: Bool {
        if case .paused? = status?.state { return true }
        return false
    }

    private var buttons: some View {
        VStack {
            HStack(spacing: 10) {
                round("xmark", "Close") { dismiss() }
                VStack(alignment: .leading) {
                    Text(model.guide(item).first?.title ?? item.title).font(.headline).lineLimit(1)
                    Text(facts).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer()
                if item.isLive {
                    round(model.isFavourite(item) ? "heart.fill" : "heart", "Favorite") { model.toggleFavourite(item) }
                } else {
                    Menu {
                        ForEach([0.75, 1, 1.25, 1.5, 2], id: \.self) { speed in
                            Button("\(speed.formatted())×") { player?.setRate(Float(speed)) }
                        }
                    } label: { Image(systemName: "speedometer").frame(width: 24, height: 24) }.buttonStyle(.glass)
                }
            }
            Spacer()
            HStack(spacing: 44) {
                round("gobackward.15", "Back 15 seconds", big: true) { jump(-15) }
                round(paused ? "play.fill" : "pause.fill", paused ? "Play" : "Pause", big: true) {
                    if paused { player?.play() } else { player?.pause() }
                }
                round("goforward.15", "Forward 15 seconds", big: true) { jump(15) }
            }
            Spacer()
            timeBar
            HStack(spacing: 10) {
                Button("Info", systemImage: "info.circle") { controls = false; info = true }.buttonStyle(.glass)
                if !live.isEmpty, !model.sports.hidesScores { round("trophy.fill", "Scores") { scores.toggle() } }
                // From the start of what is on now, where the provider keeps it.
                if item.isLive, let now = model.guide(item).first, CatchUp.reaches(item, now.start) {
                    round("arrow.counterclockwise", "Start Over") {
                        report(.stopped)
                        player?.stop()
                        item = CatchUp.show(now, on: item)
                        attempt = 0
                        open()
                    }
                }
                Spacer()
                if list.count > 1 { round("chevron.up", item.isLive ? "Previous channel" : "Previous episode") { step(-1) } }
                tracks
                if list.count > 1 { round("chevron.down", item.isLive ? "Next channel" : "Next episode") { step(1) } }
            }
        }
        .padding()
    }

    @ViewBuilder private var timeBar: some View {
        if let status {
            let low = item.isLive ? status.oldest : 0, high = item.isLive ? status.edge : status.duration
            HStack(spacing: 12) {
                if !item.isLive { Text(clock(scrub ?? status.position)).font(.caption.monospacedDigit()) }
                if high - low > 5, !item.isLive || status.canRewind {
                    Slider(value: Binding(get: { min(high, max(low, scrub ?? status.position)) }, set: { scrub = $0; touched = Date() }), in: low...high, onEditingChanged: { dragging in
                        guard !dragging, let to = scrub else { return }
                        if item.isLive { player?.go(to: to) } else { player?.seek(to: to) }
                        scrub = nil
                    })
                } else {
                    Spacer()
                }
                if item.isLive {
                    Button { player?.goLive() } label: {
                        HStack(spacing: 5) {
                            Circle().fill(status.atEdge ? Color.red : .gray).frame(width: 8, height: 8)
                            Text("LIVE").font(.caption.bold())
                        }
                    }
                    .buttonStyle(.glass)
                } else if status.duration > 0 {
                    Text(clock(status.duration)).font(.caption.monospacedDigit())
                }
            }
        }
    }

    @ViewBuilder private var tracks: some View {
        if let status, !status.texts.isEmpty {
            Menu {
                Button("Off") { player?.choose(text: nil) }
                ForEach(status.texts, id: \.id) { one in Button(name(one.name, one.language, on: one.id == status.text)) { player?.choose(text: one.id) } }
            } label: { Image(systemName: "captions.bubble").frame(width: 24, height: 24) }.buttonStyle(.glass)
        }
        if let status, status.sounds.count > 1 {
            Menu {
                ForEach(status.sounds, id: \.id) { one in Button(name(one.name, one.language, on: one.id == status.sound)) { player?.choose(sound: one.id) } }
            } label: { Image(systemName: "waveform").frame(width: 24, height: 24) }.buttonStyle(.glass)
        }
    }

    private var panel: some View {
        let on = model.guide(item)
        return ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                Button("Close", systemImage: "xmark") { info = false }.buttonStyle(.glass)
                Text(item.title).font(.title3.bold())
                if let now = on.first {
                    Text("NOW · \(time(now.start)) – \(time(now.end))").font(.caption).foregroundStyle(.secondary)
                    Text(now.title).font(.headline)
                    if let summary = now.summary { Text(summary).font(.subheadline).foregroundStyle(.secondary) }
                }
                if on.count > 1 {
                    Text("NEXT · \(time(on[1].start))").font(.caption).foregroundStyle(.secondary)
                    Text(on[1].title).font(.headline)
                }
                if !item.isLive { Button("Play from Beginning", systemImage: "play.fill") { player?.seek(to: 0); info = false }.buttonStyle(.glass) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(20)
        }
        .frame(width: 320)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 34))
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .trailing)
        .transition(.move(edge: .trailing))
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

    @ViewBuilder private var skip: some View {
        if let offer, model.preferences.skipIntros != .off, !skipped.contains(offer), case .skip(let kind, let to) = offer {
            VStack {
                Spacer()
                HStack {
                    Spacer()
                    Button(kind == .intro ? "Skip Intro" : kind == .recap ? "Skip Recap" : "Skip Credits", systemImage: "forward.end.fill") {
                        jumpPast(offer, to: to)
                    }
                    .buttonStyle(.glassProminent).tint(model.tint).foregroundStyle(model.onTint).controlSize(.large)
                }
            }
            .padding(.horizontal, 24)
            .padding(.bottom, controls ? 130 : 30)
            .transition(.move(edge: .trailing).combined(with: .opacity))
        }
    }

    private func jumpPast(_ offer: EpisodeMarks.Offer, to: Int) {
        skipped.append(offer)
        self.offer = nil
        player?.seek(to: Double(to))
    }

    /// Looks for the intro once the length is known: it tells one cut of an episode from another.
    private func findMarks(duration: Int) {
        guard !looked, duration > 0, item.kind == .episode else { return }
        looked = true
        var address: URL?
        if let thing = Watched(item), let show = thing.tmdb, case .episode(let season, let number) = thing.kind {
            address = EpisodeMarks.address(tmdb: show, season: season, number: number, seconds: duration)
        }
        let client = model.jelly.client, remote = item.remote, url = address, wanted = item.id
        Task {
            if let remote, let client {
                let own = await client.marks(of: remote)
                if !own.parts.isEmpty { if item.id == wanted { found = own }; return }
            }
            guard let url, let answer = try? await URLSession.shared.data(for: URLRequest(url: url, timeoutInterval: 10)),
                  (answer.1 as? HTTPURLResponse)?.statusCode == 200, item.id == wanted else { return }
            found = EpisodeMarks.read(answer.0)
        }
    }

    private var captionLines: some View {
        VStack {
            Spacer()
            ForEach(captions, id: \.id) { one in
                if let image = one.image {
                    Image(decorative: image, scale: 1).resizable().scaledToFit().frame(maxHeight: 80)
                } else {
                    Text(one.runs.map(\.text).joined()).font(.headline).multilineTextAlignment(.center)
                        .padding(.horizontal, 6).background(.black.opacity(0.6))
                }
            }
        }
        .padding(.bottom, controls ? 120 : 24)
    }

    private func round(_ symbol: String, _ label: String, big: Bool = false, _ act: @escaping () -> Void) -> some View {
        Button { touched = Date(); act() } label: {
            Image(systemName: symbol).font(big ? .title : .body).frame(width: big ? 44 : 24, height: big ? 44 : 24)
        }
        .buttonStyle(.glass)
        .buttonBorderShape(.circle)
        .accessibilityLabel(label)
    }

    private func name(_ name: String?, _ language: String?, on: Bool) -> String {
        (on ? "✓ " : "") + (name ?? language.flatMap { Locale.current.localizedString(forLanguageCode: $0) } ?? "Track")
    }

    private func time(_ date: Date) -> String { date.formatted(date: .omitted, time: .shortened) }

    private func clock(_ seconds: Double) -> String {
        Duration.seconds(max(0, seconds)).formatted(.time(pattern: seconds < 3600 ? .minuteSecond : .hourMinuteSecond))
    }

    /// The channel, size and format, for finding out what plays.
    private var facts: String {
        guard let status, status.height > 0 else { return item.title }
        return [item.title, "\(status.width)×\(status.height)", status.codec, status.range].compactMap { $0 }.joined(separator: " · ")
    }

    private func jump(_ seconds: Double) {
        guard let player, let status else { return }
        if !item.isLive {
            player.seek(to: min(max(0, status.position + seconds), max(0, status.duration - 5)))
        } else if status.canRewind {
            let to = status.position + seconds
            if to >= status.edge - 2 { player.goLive() } else { player.go(to: max(status.oldest, to)) }
        }
    }

    private func step(_ by: Int) {
        guard let at = list.firstIndex(where: { $0.id == item.id }) else { return }
        // Channels go round. Episodes stop at either end.
        if !item.isLive, !list.indices.contains(at + by) { return }
        keep()
        report(.stopped)
        player?.stop()
        item = list[(at + by + list.count) % list.count]
        if item.isLive { model.library.watched(channel: item) }
        attempt = 0
        open()
    }

    /// Remembers where a film was left.
    private func keep() {
        guard let status, !item.isLive, item.past == nil else { return }
        model.progress(item, seconds: Int(status.position), duration: Int(status.duration))
    }

    private func open() {
        asking?.cancel()
        problem = nil
        status = nil
        captions = []
        stream = nil
        marks = EpisodeMarks()
        found = EpisodeMarks()
        looked = false
        offer = nil
        skipped = []
        touched = Date()
        guard player != nil else { problem = "The player can't be set up on this device."; return }
        guard item.remote != nil else {
            guard let url = model.address(item, attempt: attempt) else { problem = "This has no address."; return }
            start(url, texts: [])
            return
        }
        let wanted = item, version = attempt
        asking = Task {
            do {
                let found = try await model.jelly.stream(wanted, version: version, language: .automatic)
                guard !Task.isCancelled else { return }
                guard let found else { problem = "The server has nothing to play for this."; return }
                stream = found
                start(found.url, texts: found.texts)
            } catch {
                if !Task.isCancelled { problem = error.localizedDescription }
            }
        }
    }

    private func start(_ url: URL, texts: [(name: String, url: URL)]) {
        // Or the silent switch mutes it.
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        try? AVAudioSession.sharedInstance().setActive(true)
        var plan = EnginePlayer.Plan(rewind: item.isLive ? 3600 : nil, steady: false, alone: true, matching: false, languages: [], soundDelay: 0)
        plan.agent = Agent.current
        plan.live = item.isLive
        plan.start = fromStart ? nil : model.resumeSeconds(item).map(Double.init)
        plan.texts = texts
        player?.open(url, plan)
    }

    private func report(_ state: TrackSession.State) {
        guard !item.isLive, item.past == nil, let status else { return }
        let seconds = Int(status.position), duration = Int(status.duration)
        model.tracker.report(item, state, seconds: seconds, duration: duration, model)
        if item.remote != nil { model.jelly.report(item, state, seconds: seconds, duration: duration, stream) }
    }

    private func watch() async {
        UIApplication.shared.isIdleTimerDisabled = true
        player = EnginePlayer()
        open()
        var beat = 0
        while !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(500))
            // A stream still being asked for leaves the player with what it had before.
            guard let player, problem == nil, !resting, item.remote == nil || stream != nil else { continue }
            let now = player.status
            status = now
            captions = player.captions
            beat += 1
            if case .playing = now.state { report(.playing) } else if case .paused = now.state { report(.paused) }
            // Where a film is, is noted now and then, in case the app is closed from outside.
            if beat % 30 == 0 { keep() }
            if !item.isLive {
                findMarks(duration: Int(now.duration))
                if marks.parts.isEmpty, !now.chapters.isEmpty { marks = EpisodeMarks.chapters(now.chapters.map { (name: $0.name, start: Int($0.start)) }) }
                let at = marks.adding(found).offer(at: Int(now.position), duration: Int(now.duration), hasNext: false)
                if at != offer { withAnimation(.snappy) { offer = at } }
                if model.preferences.skipIntros == .automatic, let at, !skipped.contains(at), case .skip(_, let to) = at { jumpPast(at, to: to) }
            }
            // The buttons leave on their own while something is playing.
            if controls, case .playing = now.state, scrub == nil, Date().timeIntervalSince(touched) > 6 { controls = false }
            if case .ended = now.state, !item.isLive {
                model.progress(item, seconds: Int(now.duration), duration: Int(now.duration))
                // The next episode follows on its own.
                if model.preferences.autoplayNext, let at = list.firstIndex(where: { $0.id == item.id }), list.indices.contains(at + 1) {
                    report(.stopped)
                    player.stop()
                    item = list[at + 1]
                    attempt = 0
                    open()
                } else {
                    dismiss()
                    return
                }
                continue
            }
            guard case .failed(let why) = now.state else { continue }
            // The second try asks for the other stream format, or the server's next source.
            if attempt == 0 { attempt = 1; open() } else { problem = ([why] + player.notes.suffix(12)).joined(separator: "\n") }
        }
    }

    private func turn(_ to: UIInterfaceOrientationMask) {
        guard UIDevice.current.userInterfaceIdiom == .phone,
              let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene else { return }
        scene.requestGeometryUpdate(.iOS(interfaceOrientations: to))
    }
}

private struct PhoneSurface: UIViewRepresentable {
    let view: UIView

    func makeUIView(context: Context) -> UIView {
        let surface = UIView()
        // Or it takes the taps that bring up the buttons.
        surface.isUserInteractionEnabled = false
        view.frame = surface.bounds
        view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        surface.addSubview(view)
        return surface
    }

    func updateUIView(_ uiView: UIView, context: Context) {}
}
