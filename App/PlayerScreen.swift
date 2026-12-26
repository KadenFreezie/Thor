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

/// Remote: up/down changes channel, left opens the channel list, right opens audio and subtitles.
/// In a film: left/right skips, up opens audio and subtitles, click pauses.
private struct PlayerControls: View {
    let player: PlayerModel
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @State private var panel: Panel?
    @State private var overlay = true
    @State private var touched = Date()
    @State private var guide: [Programme] = []
    @FocusState private var surfaceFocused: Bool

    enum Panel { case channels, options }

    var body: some View {
        ZStack {
            if Demo.isOn {
                Art(url: Demo.still, maxPixel: 1920) { Color.black }.ignoresSafeArea()
            } else {
                VideoSurface(view: player.surface).ignoresSafeArea()
            }

            // An invisible button holds focus while no panel is open, so the remote reaches the player.
            Button(action: click) { Color.clear.contentShape(Rectangle()) }
                .buttonStyle(InvisibleStyle())
                .ignoresSafeArea()
                .focused($surfaceFocused)
                .disabled(panel != nil || player.failure != nil)
                .onMoveCommand(perform: move)
                .accessibilityLabel(player.paused ? "Play" : "Pause")

            if player.buffering && player.failure == nil {
                ProgressView().scaleEffect(1.6).padding(44).glassPanel(radius: 60)
            }
            if overlay || player.paused, player.failure == nil {
                infoBar.transition(.opacity.combined(with: .offset(y: 40)))
            }
            switch panel {
            case .channels: channelPanel.transition(.move(edge: .leading).combined(with: .opacity))
            case .options: optionsPanel.transition(.move(edge: .trailing).combined(with: .opacity))
            case nil: EmptyView()
            }
            if let failure = player.failure {
                Color.black.opacity(0.7).ignoresSafeArea()
                Notice(icon: "antenna.radiowaves.left.and.right.slash", title: player.item.title, message: failure) {
                    player.tryAgain()
                }
            }
        }
        .animation(.easeInOut(duration: 0.28), value: overlay)
        .animation(Theme.spring, value: panel)
        .onPlayPauseCommand { player.togglePause(); wake() }
        .onExitCommand {
            if panel != nil { panel = nil; wake() } else { dismiss() }
        }
        .onAppear { surfaceFocused = true }
        .onChange(of: panel) { _, now in if now == nil { surfaceFocused = true } }
        .onChange(of: player.failure) { _, now in if now == nil { surfaceFocused = true } else { panel = nil } }
        .onChange(of: player.finished) { _, done in if done { dismiss() } }
        .onChange(of: phase) { _, now in if now == .background { player.suspend() } }
        .task(id: touched) {
            guard !Demo.isOn else { return }
            try? await Task.sleep(for: .seconds(5))
            if !Task.isCancelled { overlay = false }
        }
        .task(id: player.item.id) {
            wake()
            guide = []
            guard player.item.isLive else { return }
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

    private func wake() { overlay = true; touched = Date() }

    private func click() {
        if player.item.isLive {
            if overlay && !player.paused { overlay = false } else { wake() }
        } else {
            player.togglePause()
            wake()
        }
    }

    private func move(_ direction: MoveCommandDirection) {
        let live = player.item.isLive
        switch direction {
        case .up: if live { player.zap(-1) } else { panel = .options }
        case .down: if live { player.zap(1) }
        case .left: if live { panel = .channels } else { player.seek(-10) }
        case .right: if live { panel = .options } else { player.seek(30) }
        @unknown default: break
        }
        wake()
    }

    // MARK: Info bar

    private var infoBar: some View {
        VStack {
            Spacer()
            Group { if player.item.isLive { liveInfo } else { filmInfo } }
                .padding(.horizontal, 44)
                .padding(.vertical, 34)
                .frame(maxWidth: .infinity)
                .glassPanel(radius: 46)
        }
        .padding(.horizontal, 20)
        .allowsHitTesting(false)
    }

    private var liveInfo: some View {
        TimelineView(.periodic(from: .now, by: 20)) { context in
            let now = context.date
            let on = guide.first { $0.isOn(at: now) }
            HStack(spacing: 36) {
                ChannelLogo(item: player.item, size: CGSize(width: 190, height: 118))
                VStack(alignment: .leading, spacing: 11) {
                    HStack(spacing: 18) {
                        Text(player.item.title).font(.system(size: 26, weight: .semibold)).foregroundStyle(Theme.secondary)
                        LiveBadge()
                        if player.paused { Label("Paused", systemImage: "pause.fill").font(.system(size: 22, weight: .semibold)) }
                    }
                    Text(on?.title ?? player.item.title).font(.system(size: 42, weight: .bold)).lineLimit(1)
                    if let on {
                        HStack(spacing: 20) {
                            Text(on.start.formatted(date: .omitted, time: .shortened))
                            ProgressLine(value: on.progress(at: now), height: 8)
                            Text(on.end.formatted(date: .omitted, time: .shortened))
                        }
                        .font(.system(size: 22, weight: .medium))
                        .monospacedDigit()
                    }
                }
                if let next = guide.first(where: { $0.start > now }) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Next").font(.system(size: 22, weight: .semibold)).foregroundStyle(Theme.secondary)
                        Text(next.title).font(.system(size: 26, weight: .medium)).lineLimit(2)
                    }
                    .frame(width: 330, alignment: .leading)
                }
            }
        }
    }

    private var filmInfo: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(alignment: .firstTextBaseline, spacing: 20) {
                Image(systemName: player.paused ? "pause.fill" : "play.fill").font(.system(size: 30))
                Text(player.item.title).font(.system(size: 40, weight: .bold)).lineLimit(1)
                if let subtitle = player.item.subtitle {
                    Text(subtitle).font(.system(size: 26)).foregroundStyle(Theme.secondary).lineLimit(1)
                }
                Spacer()
                if player.hasNext { Text("Next episode follows").font(.system(size: 22)).foregroundStyle(Theme.faint) }
            }
            ProgressLine(value: player.duration > 0 ? Double(player.seconds) / Double(player.duration) : 0, height: 10)
            HStack {
                Text(Clock.text(player.seconds))
                Spacer()
                if player.duration > 0 { Text("-" + Clock.text(player.duration - player.seconds)) }
            }
            .font(.system(size: 24, weight: .medium))
            .monospacedDigit()
            .foregroundStyle(Theme.secondary)
        }
    }

    // MARK: Side panels

    private var channelPanel: some View {
        HStack {
            ScrollViewReader { scroll in
                ScrollView(showsIndicators: false) {
                    LazyVStack(spacing: 6) {
                        ForEach(Array(player.queue.enumerated()), id: \.element.id) { i, channel in
                            Button { player.switchTo(i); panel = nil } label: {
                                HStack(spacing: 20) {
                                    ChannelLogo(item: channel)
                                    Text(channel.title).font(.system(size: 27, weight: .medium)).lineLimit(1)
                                }
                            }
                            .buttonStyle(RowStyle(selected: i == player.index))
                            .id(channel.id)
                        }
                    }
                    .padding(24)
                }
                .onAppear { scroll.scrollTo(player.item.id, anchor: .center) }
            }
            .frame(width: 620)
            .clipShape(RoundedRectangle(cornerRadius: Theme.panelRadius, style: .continuous))
            .glassPanel()
            Spacer()
        }
        .padding(20)
        .focusSection()
    }

    private var optionsPanel: some View {
        HStack {
            Spacer()
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 8) {
                    let saved = app.library.isFavourite(player.item)
                    if player.item.kind != .episode {
                        Button { app.toggleFavourite(player.item) } label: {
                            Label(saved ? "In favourites" : "Add to favourites", systemImage: saved ? "heart.fill" : "heart")
                                .font(.system(size: 27, weight: .medium))
                        }
                        .buttonStyle(RowStyle())
                    }
                    if player.hasNext {
                        Button { player.switchTo(player.index + 1); panel = nil } label: {
                            Label("Next episode", systemImage: "forward.end.fill").font(.system(size: 27, weight: .medium))
                        }
                        .buttonStyle(RowStyle())
                    }
                    list("Audio", player.audioTracks, player.audioTrack) { player.choose(audio: $0) }
                    list("Subtitles", player.subtitleTracks, player.subtitleTrack) { player.choose(subtitle: $0) }
                    Button { panel = nil } label: {
                        Label("Close", systemImage: "xmark").font(.system(size: 27, weight: .medium))
                    }
                    .buttonStyle(RowStyle())
                }
                .padding(28)
            }
            .frame(width: 560)
            .clipShape(RoundedRectangle(cornerRadius: Theme.panelRadius, style: .continuous))
            .glassPanel()
        }
        .padding(20)
        .focusSection()
    }

    @ViewBuilder private func list(_ name: String, _ tracks: [Track], _ current: Int32,
                                   pick: @escaping (Track) -> Void) -> some View {
        if !tracks.isEmpty {
            Text(name).font(.system(size: 24, weight: .bold)).foregroundStyle(Theme.secondary)
                .padding(.leading, 22).padding(.top, 18)
            ForEach(tracks) { track in
                Button { pick(track) } label: {
                    HStack {
                        Text(track.name).lineLimit(1)
                        Spacer()
                        if track.id == current { Image(systemName: "checkmark") }
                    }
                    .font(.system(size: 27, weight: .medium))
                }
                .buttonStyle(RowStyle())
            }
        }
    }
}

private struct InvisibleStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { configuration.label }
}
