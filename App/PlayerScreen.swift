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

private struct VideoSurface: UIViewRepresentable {
    let view: UIView
    func makeUIView(context: Context) -> UIView { view }
    func updateUIView(_ uiView: UIView, context: Context) {}
}

/// Full-width controls over a dark fade: title and timeline on the left, round glass buttons on the right.
/// Live: up/down changes channel, left opens the channel list, right goes to the buttons, click pauses.
/// Films: left/right skips, up or down goes to the buttons, click pauses.
private struct PlayerControls: View {
    let player: PlayerModel
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @State private var zone = Zone.video
    @State private var menu: Menu?
    @State private var overlay = true
    @State private var touched = Date()
    @State private var guide: [Programme] = []
    @FocusState private var focus: Target?

    enum Zone { case video, buttons, channels }
    enum Menu: String { case subtitles, audio, speed }
    enum Target: Hashable { case video, button(String), choice(Int), row(String) }

    private var live: Bool { player.item.isLive }

    var body: some View {
        ZStack {
            if Demo.isOn {
                Art(url: Demo.still, maxPixel: 1920) { Color.black }.ignoresSafeArea()
            } else {
                VideoSurface(view: player.surface).ignoresSafeArea()
            }

            // An invisible button holds focus while nothing else does, so the remote reaches the player.
            Button(action: click) { Color.clear.contentShape(Rectangle()) }
                .buttonStyle(InvisibleStyle())
                .ignoresSafeArea()
                .focused($focus, equals: .video)
                .disabled(zone != .video || player.failure != nil)
                .onMoveCommand(perform: move)
                .accessibilityLabel(player.paused ? "Play" : "Pause")

            if player.buffering && player.failure == nil {
                ProgressView().scaleEffect(1.6).padding(44).glassPanel(radius: 60)
            }
            if overlay || player.paused, player.failure == nil {
                controls.transition(.opacity)
            }
            if zone == .channels {
                channelList.transition(.move(edge: .leading).combined(with: .opacity))
            }
            if let failure = player.failure {
                Color.black.opacity(0.7).ignoresSafeArea()
                Notice(icon: "antenna.radiowaves.left.and.right.slash", title: player.item.title, message: failure) {
                    player.tryAgain()
                }
            }
        }
        .animation(.easeInOut(duration: 0.25), value: overlay)
        .animation(Theme.spring, value: zone)
        .animation(Theme.spring, value: menu)
        .onPlayPauseCommand { player.togglePause(); wake() }
        .onExitCommand(perform: back)
        .onAppear { focus = .video }
        .onChange(of: zone) { _, now in
            switch now {
            case .video: focus = .video
            case .buttons: focus = .button("subtitles")
            case .channels: focus = .row(player.item.id)
            }
        }
        .onChange(of: menu) { closed, now in
            if now == nil, zone == .buttons, let closed { focus = .button(closed.rawValue) }
        }
        .onChange(of: focus) { _, _ in wake() }
        .onChange(of: player.failure) { _, now in
            menu = nil
            zone = .video
            if now == nil { focus = .video }
        }
        .onChange(of: player.finished) { _, done in if done { dismiss() } }
        .onChange(of: phase) { _, now in if now == .background { player.suspend() } }
        .task(id: touched) {
            guard !Demo.isOn else { return }
            try? await Task.sleep(for: .seconds(zone == .video ? 5 : 12))
            guard !Task.isCancelled else { return }
            menu = nil
            zone = .video
            overlay = false
        }
        .task(id: player.item.id) {
            wake()
            guide = []
            guard live else { return }
            // Let quick channel hopping settle before asking for the guide.
            try? await Task.sleep(for: .milliseconds(400))
            while !Task.isCancelled {
                let found = await app.guide(player.item)
                if Task.isCancelled { return }
                if !found.isEmpty { guide = found }
                try? await Task.sleep(for: .seconds(600))
            }
        }
    }

    // MARK: Remote

    private func wake() { overlay = true; touched = Date() }

    private func back() {
        if menu != nil { menu = nil; wake() } else if zone != .video { zone = .video; wake() } else { dismiss() }
    }

    private func click() {
        // On live TV the first click only shows the controls: pausing drops the broadcast.
        if !live || overlay || player.paused { player.togglePause() }
        wake()
    }

    private func move(_ direction: MoveCommandDirection) {
        switch direction {
        case .up: if live { player.zap(-1) } else { zone = .buttons }
        case .down: if live { player.zap(1) } else { zone = .buttons }
        case .left: if live { zone = .channels } else { player.seek(-10) }
        case .right: if live { zone = .buttons } else { player.seek(30) }
        @unknown default: break
        }
        wake()
    }

    // MARK: Controls

    private var controls: some View {
        ZStack(alignment: .bottom) {
            LinearGradient(stops: [.init(color: .clear, location: 0.42), .init(color: .black.opacity(0.55), location: 0.72),
                                   .init(color: .black.opacity(0.94), location: 1)], startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
                .allowsHitTesting(false)
            VStack(spacing: 34) {
                if zone == .video { hint } else { Color.clear.frame(height: 104) }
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

    private var hint: some View {
        HStack(spacing: 24) {
            Image(systemName: "playpause.fill")
                .font(.system(size: 30, weight: .bold))
                .foregroundStyle(Color.black)
                .frame(width: 76, height: 76)
                .background(Color.white, in: Circle())
            Text(player.paused ? "Press to play" : "Press to pause").font(.system(size: 42, weight: .bold))
        }
        .padding(.leading, 14)
        .padding(.trailing, 48)
        .frame(height: 104)
        .glassPanel(radius: 52)
        .allowsHitTesting(false)
    }

    @ViewBuilder private func heading(at now: Date) -> some View {
        let on = guide.first { $0.isOn(at: now) }
        HStack(alignment: .center, spacing: 28) {
            if live { ChannelLogo(item: player.item, size: CGSize(width: 150, height: 94)) }
            VStack(alignment: .leading, spacing: 8) {
                if live {
                    HStack(spacing: 16) {
                        Text(player.item.title).font(.system(size: 28, weight: .semibold)).foregroundStyle(Theme.secondary)
                        LiveBadge()
                    }
                }
                Text(live ? on?.title ?? player.item.title : player.item.title)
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
            if let on = guide.first(where: { $0.isOn(at: now) }) {
                Scrubber(fraction: on.progress(at: now))
                times(left: clock(on.start), ends: on.end, remaining: Int(on.end.timeIntervalSince(now)))
            } else {
                Scrubber(fraction: 1)
                times(left: "Live", ends: nil, remaining: nil)
            }
        } else {
            let total = max(1, player.duration)
            let rest = max(0, player.duration - player.seconds)
            Scrubber(fraction: Double(player.seconds) / Double(total), marks: player.chapters.map { Double($0) / Double(total) })
            times(left: Clock.text(player.seconds),
                  ends: player.duration > 0 ? now.addingTimeInterval(Double(rest) / Double(player.speed)) : nil,
                  remaining: player.duration > 0 ? rest : nil)
        }
    }

    private func times(left: String, ends: Date?, remaining: Int?) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 22) {
            Text(left)
            Spacer()
            if let ends { Text("Ends at \(clock(ends))").foregroundStyle(Theme.faint) }
            if let remaining { Text("-" + Clock.text(remaining)) }
        }
        .font(.system(size: 30, weight: .medium))
        .monospacedDigit()
    }

    private func clock(_ date: Date) -> String { date.formatted(date: .omitted, time: .shortened) }

    // MARK: Buttons

    private var buttons: some View {
        HStack(spacing: 20) {
            round("subtitles", "captions.bubble", "Subtitles") { toggle(.subtitles) }
            round("audio", "waveform", "Audio") { toggle(.audio) }
            if player.item.kind != .episode {
                let saved = app.library.isFavourite(player.item)
                round("favourite", saved ? "heart.fill" : "heart", saved ? "Remove from favorites" : "Add to favorites") {
                    app.toggleFavourite(player.item)
                }
            }
            if live {
                round("channels", "list.bullet", "Channels") { menu = nil; zone = .channels }
            } else {
                Button { toggle(.speed) } label: { Text(label(player.speed)).font(.system(size: 27, weight: .bold)) }
                    .buttonStyle(RoundStyle())
                    .focused($focus, equals: .button("speed"))
                    .accessibilityLabel("Speed")
            }
            if player.hasNext {
                round("next", "forward.end.fill", "Next episode") { zone = .video; player.switchTo(player.index + 1) }
            }
        }
        .disabled(zone != .buttons)
        .focusSection()
        .onMoveCommand { direction in
            guard menu == nil else { return }
            if direction == .up || direction == .down { zone = .video }
        }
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

    private func label(_ speed: Float) -> String {
        (speed == speed.rounded() ? String(Int(speed)) : String(format: "%g", Double(speed))) + "×"
    }

    private func popover(_ which: Menu) -> some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 4) {
                switch which {
                case .subtitles:
                    choices("No subtitles in this stream", player.subtitleTracks.map { track in
                        Choice(name: track.name, on: track.id == player.subtitleTrack) { player.choose(subtitle: track) }
                    })
                case .audio:
                    choices("No other audio in this stream", player.audioTracks.map { track in
                        Choice(name: track.name, on: track.id == player.audioTrack) { player.choose(audio: track) }
                    })
                case .speed:
                    choices("", PlayerModel.speeds.map { value in
                        Choice(name: label(value), on: value == player.speed) { player.choose(speed: value) }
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
                            Button { player.switchTo(i); zone = .video } label: {
                                HStack(spacing: 20) {
                                    ChannelLogo(item: channel)
                                    Text(channel.title).font(.system(size: 27, weight: .medium)).lineLimit(1)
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

/// Thin timeline, cut at each chapter, with a small marker at the current position.
private struct Scrubber: View {
    let fraction: Double
    var marks: [Double] = []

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
                            Rectangle().fill(Color.white).frame(width: min(length, max(0, position - start)))
                        }
                        .clipShape(Capsule())
                        .frame(width: length, height: 11)
                        .offset(x: start)
                }
                Capsule().fill(Color.white).frame(width: 6, height: 17).offset(x: min(width - 6, max(0, position - 3)))
            }
            .frame(height: 17)
        }
        .frame(height: 17)
    }
}

/// Round control button: dark glass at rest, solid white under focus.
private struct RoundStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { Disc(configuration: configuration) }

    private struct Disc: View {
        let configuration: Configuration
        @Environment(\.isFocused) private var focused

        var body: some View {
            configuration.label
                .foregroundStyle(focused ? Color.black : Color.white)
                .frame(width: 78, height: 78)
                .background(focused ? Color.white : Color.white.opacity(0.10), in: Circle())
                .glassEffect(focused ? .identity : .regular, in: Circle())
                .scaleEffect(configuration.isPressed ? 0.95 : focused ? 1.12 : 1)
                .shadow(color: .black.opacity(focused ? 0.45 : 0), radius: 18, y: 10)
                .animation(Theme.spring, value: focused)
        }
    }
}

private struct InvisibleStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { configuration.label }
}
