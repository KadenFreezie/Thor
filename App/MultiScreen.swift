import SwiftUI
import TVVLCKit

/// One picture among several.
@MainActor @Observable
final class MultiTile: Identifiable {
    nonisolated let id = UUID()
    let item: Playable
    let surface = UIView()
    private(set) var waiting = true
    private(set) var failed = false
    var sound: Bool { didSet { mix() } }

    @ObservationIgnored private let vlc = VLCMediaPlayer()
    @ObservationIgnored private let app: AppModel
    @ObservationIgnored private var ticker: Task<Void, Never>?
    @ObservationIgnored private var attempt = 0
    @ObservationIgnored private var lastTime: Int32 = -1
    @ObservationIgnored private var lastMove = Date()

    init(_ item: Playable, sound: Bool, app: AppModel) {
        self.item = item
        self.sound = sound
        self.app = app
        surface.backgroundColor = .black
        guard !Demo.isOn else { waiting = false; return }
        vlc.drawable = surface
        open()
        ticker = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(300))
                guard let self else { return }
                self.tick()
            }
        }
    }

    deinit { VLCDisposal.free(vlc, drawingIn: surface) }

    func open() {
        guard let url = app.streamURL(item, attempt: attempt) else { failed = true; return }
        failed = false
        waiting = true
        lastTime = -1
        lastMove = Date()
        vlc.stop()
        let media = VLCMedia(url: url)
        media.addOption(":network-caching=\(max(app.preferences.buffer.milliseconds, 1500))")
        media.addOption(":http-reconnect")
        media.follow(app.preferences)
        vlc.media = media
        vlc.play()
    }

    func tryAgain() { attempt = 0; open() }

    func close() {
        ticker?.cancel()
        ticker = nil
        guard !Demo.isOn else { return }
        vlc.stop()
    }

    private func tick() {
        guard ticker != nil, !failed else { return }
        let time = vlc.time.intValue
        if vlc.isPlaying, time != lastTime {
            lastTime = time
            lastMove = Date()
            if waiting, vlc.hasVideoOut { waiting = false }
            mix()
            return
        }
        let still = Date().timeIntervalSince(lastMove)
        if still > 2 { waiting = true }
        guard still > (vlc.state == .error || vlc.state == .ended ? 3 : 14) else { return }
        attempt += 1
        if attempt > 4 {
            vlc.stop()
            failed = true
            waiting = false
        } else {
            open()
        }
    }

    /// Only one picture is heard. The others have their sound track switched off, which also saves the work of decoding it.
    private func mix() {
        guard !Demo.isOn, let first = vlc.audioTrackIndexes.compactMap({ ($0 as? NSNumber)?.int32Value }).first(where: { $0 >= 0 }) else { return }
        let current = vlc.currentAudioTrackIndex
        if sound, current < 0 { vlc.currentAudioTrackIndex = first }
        if !sound, current >= 0 { vlc.currentAudioTrackIndex = -1 }
    }
}

/// Two to four channels at once. Clicking a picture gives it the sound; clicking it again fills the screen with it.
struct MultiScreen: View {
    let request: PlayRequest
    @Environment(AppModel.self) private var app
    @State private var tiles: [MultiTile] = []
    @State private var big = false
    @State private var picker: Picker?
    @State private var overlay = true
    @State private var touched = Date()
    @Environment(\.scenePhase) private var phase
    @FocusState private var focus: Spot?

    enum Spot: Hashable { case tile(UUID), add, layout }
    enum Picker: Equatable { case add, replace(UUID) }

    /// The one with the sound takes the large place.
    private var placed: [(tile: MultiTile, box: MultiLayout.Box)] {
        let order = big ? tiles.filter(\.sound) + tiles.filter { !$0.sound } : tiles
        let boxes = zip(order, MultiLayout.boxes(order.count, big: big)).map { (tile: $0, box: $1) }
        // Drawn in a fixed order, so a picture moves to its new place instead of being made again.
        return tiles.compactMap { tile in boxes.first { $0.tile.id == tile.id } }
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.black
            ZStack(alignment: .topLeading) {
                ForEach(placed, id: \.tile.id) { place in
                    picture(place.tile)
                        .frame(width: place.box.width, height: place.box.height)
                        .padding(.leading, place.box.x)
                        .padding(.top, place.box.y)
                }
            }
            .frame(width: 1920, height: 1080, alignment: .topLeading)
            .environment(\.fadesOutline, true)
            // While a channel is picked, the pictures move over beside the panel and go on playing.
            .scaleEffect(picker == nil ? 1 : 0.49, anchor: .leading)
            .offset(x: picker == nil ? 0 : 20)
            controls.environment(\.fadesOutline, true)
            if let picker {
                ChannelPicker(note: limitNote) { channel in choose(channel, for: picker) }
                    .transition(.move(edge: .trailing).combined(with: .opacity))
            }
        }
        .ignoresSafeArea()
        .animation(Theme.spring, value: big)
        .animation(Theme.spring, value: tiles.map(\.id))
        .animation(Theme.spring, value: tiles.first(where: \.sound)?.id)
        .animation(Theme.spring, value: picker)
        .animation(.easeInOut(duration: 0.25), value: overlay)
        .onExitCommand(perform: back)
        .onAppear(perform: start)
        .onDisappear { tiles.forEach { $0.close() }; if app.playing == nil { UIApplication.shared.isIdleTimerDisabled = app.recordings.isBusy } }
        .onChange(of: focus) { _, _ in wake() }
        .onChange(of: phase) { _, now in if now == .background { app.leave(nil) } }
        .task(id: touched) {
            guard !Demo.isOn else { return }
            try? await Task.sleep(for: .seconds(6))
            if !Task.isCancelled { overlay = false }
            // As with a single channel: nobody is there any more.
            let idle = app.preferences.idleHours
            guard idle > 0 else { return }
            try? await Task.sleep(for: .seconds(Double(idle) * 3600))
            guard !Task.isCancelled else { return }
            app.doze()
            app.leave(nil)
        }
    }

    private func picture(_ tile: MultiTile) -> some View {
        let here = focus == .tile(tile.id)
        return Button { click(tile) } label: {
            ZStack(alignment: .bottomLeading) {
                Color(white: 0.06)
                if Demo.isOn {
                    Art(url: "http://demo.invalid/wide/\(900 + tile.item.streamID)", maxPixel: 1200) { Color.clear }
                } else {
                    VideoSurface(view: tile.surface)
                }
                if tile.waiting { ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity) }
                if tile.failed {
                    Text(limitNote ?? "This channel isn't responding.")
                        .font(.system(size: 26, weight: .medium))
                        .multilineTextAlignment(.center)
                        .padding(40)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                if overlay {
                    HStack(spacing: 12) {
                        if tile.sound { Image(systemName: "speaker.wave.2.fill").font(.system(size: 20, weight: .bold)) }
                        Text(tile.item.title).font(.system(size: 24, weight: .semibold)).lineLimit(1)
                    }
                    .padding(.horizontal, 20)
                    .padding(.vertical, 11)
                    .background(Color.black.opacity(0.6), in: Theme.badge)
                    .padding(18)
                }
            }
            .clipped()
            .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(Color.white.opacity(here && tiles.count > 1 ? 1 : 0), lineWidth: 5).briefly(here))
        }
        .buttonStyle(UnseenStyle())
        .focused($focus, equals: .tile(tile.id))
        .disabled(picker != nil)
        .onMoveCommand { if $0 == .down { reachControls() } }
        .contextMenu {
            Button { fill(tile) } label: { Label("Full screen", systemImage: "arrow.up.left.and.arrow.down.right") }
            Button { picker = .replace(tile.id) } label: { Label("Change channel", systemImage: "list.bullet") }
            if tiles.count > 1 {
                Button(role: .destructive) { remove(tile) } label: { Label("Remove", systemImage: "xmark") }
            }
        }
        .accessibilityLabel(tile.item.title)
    }

    private var controls: some View {
        HStack(spacing: 20) {
            if tiles.count < 4 {
                Button { picker = .add } label: { Image(systemName: "plus").font(.system(size: 31, weight: .semibold)) }
                    .buttonStyle(RoundStyle())
                    .focused($focus, equals: .add)
                    .accessibilityLabel("Add a channel")
            }
            if tiles.count > 1 {
                Button { big.toggle(); wake() } label: {
                    Image(systemName: big ? "rectangle.split.2x2" : "rectangle.leadinghalf.inset.filled").font(.system(size: 31, weight: .semibold))
                }
                .buttonStyle(RoundStyle())
                .focused($focus, equals: .layout)
                .accessibilityLabel(big ? "Same size" : "One large")
            }
        }
        .focusSection()
        .disabled(picker != nil)
        .opacity(overlay && picker == nil ? 1 : 0.02) // Not zero: it has to stay reachable.
        .padding(.bottom, 44)
        .frame(width: 1920, height: 1080, alignment: .bottom)
    }

    // MARK: Actions

    private func start() {
        guard tiles.isEmpty, request.queue.indices.contains(request.index) else { return }
        UIApplication.shared.isIdleTimerDisabled = true
        let first = MultiTile(request.queue[request.index], sound: true, app: app)
        tiles = [first]
        if Demo.isOn {
            tiles += request.queue.dropFirst().prefix(3).map { MultiTile($0, sound: false, app: app) }
            focus = .tile(first.id)
        } else {
            picker = .add
        }
    }

    private func wake() { overlay = true; touched = Date() }

    private func click(_ tile: MultiTile) {
        if tile.failed { tile.tryAgain() } else if tile.sound { fill(tile) } else { hear(tile) }
        wake()
    }

    private func hear(_ tile: MultiTile) { for t in tiles { t.sound = t.id == tile.id } }

    private func choose(_ channel: Playable, for reason: Picker) {
        picker = nil
        if let open = tiles.first(where: { $0.item.id == channel.id }) { focus = .tile(open.id); return }
        switch reason {
        case .add:
            guard tiles.count < 4 else { return }
            let tile = MultiTile(channel, sound: false, app: app)
            tiles.append(tile)
            focus = .tile(tile.id)
        case .replace(let id):
            guard let i = tiles.firstIndex(where: { $0.id == id }) else { return }
            tiles[i].close()
            let tile = MultiTile(channel, sound: tiles[i].sound, app: app)
            tiles[i] = tile
            focus = .tile(tile.id)
        }
    }

    private func remove(_ tile: MultiTile) {
        tile.close()
        tiles.removeAll { $0.id == tile.id }
        if tile.sound, let first = tiles.first { hear(first) }
        focus = tiles.first.map { .tile($0.id) }
    }

    private func fill(_ tile: MultiTile) {
        tiles.forEach { $0.close() }
        let index = request.queue.firstIndex { $0.id == tile.item.id }
        app.play(index == nil ? [tile.item] : request.queue, at: index ?? 0)
    }

    private func back() {
        if picker != nil {
            picker = nil
            focus = tiles.first.map { .tile($0.id) }
        } else if overlay {
            overlay = false
        } else {
            app.leave(tiles.first(where: \.sound)?.item)
        }
    }

    private func reachControls() {
        let from = focus
        Task {
            try? await Task.sleep(for: .milliseconds(150))
            if focus == from, picker == nil { focus = tiles.count < 4 ? .add : .layout }
        }
    }

    /// Said only when it matters: most plans limit how many streams run at once.
    private var limitNote: String? {
        // Each playlist has a limit of its own.
        let full = Dictionary(grouping: tiles, by: \.item.source).values.compactMap { own -> Int? in
            guard let most = app.streamLimit(own[0].item), most > 0, own.count + app.recordings.streams(of: own[0].item.source) >= most else { return nil }
            return most
        }
        guard let most = full.min() else { return nil }
        return most == 1 ? "Your plan allows one stream at a time." : "Your plan allows \(most) streams at a time."
    }
}

/// Channels for a multiview slot, picked as in the guide: search, the playlists and their groups, with what is on.
struct ChannelPicker: View {
    var note: String?
    let choose: (Playable) -> Void
    @Environment(AppModel.self) private var app
    @Environment(SportsModel.self) private var sports
    @State private var games: [(game: Game, channel: Playable)] = []
    @State private var sides: [PlaylistSide] = []
    @State private var side = ""
    @State private var group = ""
    @State private var channels: [Playable] = []
    @State private var loading = false
    @State private var text = ""
    @State private var found: [Playable] = []
    @FocusState private var focus: String?

    /// Beside the groups, for what isn't one.
    private static let gamesGroup = "games", recentGroup = "recent"

    private var query: String { text.trimmingCharacters(in: .whitespaces) }
    private var searching: Bool { query.count >= 2 }
    private var lines: [PlaylistSide.Line] {
        var extra: [PlaylistSide.Line] = []
        if !games.isEmpty { extra.append(.init(id: Self.gamesGroup, name: "Games on now", heading: nil)) }
        if !app.library.recentChannels.isEmpty { extra.append(.init(id: Self.recentGroup, name: "Recent", heading: nil)) }
        return extra + ((sides.first { $0.id == side } ?? sides.first)?.lines ?? [])
    }

    var body: some View {
        HStack {
            Spacer()
            VStack(spacing: 18) {
                TextField("Search channels and what's on", text: $text)
                    .autocorrectionDisabled()
                    .fieldBase("Search channels and what's on", text, icon: "magnifyingglass")
                if let note { Text(note).font(.system(size: 24, weight: .medium)).foregroundStyle(Theme.secondary) }
                if sides.count > 1, !searching { squares }
                HStack(alignment: .top, spacing: 16) {
                    if !searching {
                        PickerGroups(lines: lines, selected: group, focus: $focus) { open($0, move: true) }
                            .equatable()
                            .frame(width: 300)
                    }
                    channelList
                }
            }
            .padding(24)
            .frame(width: 910, height: 1032)
            .glassPanel(radius: 44)
            .padding(24)
            .focusSection()
        }
        .frame(width: 1920, height: 1080)
        .task { await start() }
        .task(id: query) { await search() }
    }

    private var squares: some View {
        HStack(spacing: 14) {
            ForEach(sides) { one in
                Button {
                    side = one.id
                    if let first = one.lines.first { open(first.id, move: false) }
                } label: {
                    VStack(spacing: 2) {
                        Text("\(one.number)").font(.system(size: 32, weight: .bold))
                        Text(one.name).font(.system(size: 19, weight: .semibold)).opacity(0.7).lineLimit(1)
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(RowStyle(selected: one.id == side))
                .focused($focus, equals: one.id)
            }
        }
        .focusSection()
    }

    private var channelList: some View {
        ScrollView(showsIndicators: false) {
            LazyVStack(spacing: 8) {
                if searching {
                    ForEach(found) { row($0) }
                    if found.isEmpty { Text("Nothing found").font(.system(size: 26)).foregroundStyle(Theme.faint).padding(40) }
                } else if group == Self.gamesGroup {
                    ForEach(games, id: \.game.id) { entry in
                        PanelRow(title: entry.game.sides.map(\.team.short).joined(separator: " at "), note: entry.channel.title) { choose(entry.channel) }
                    }
                } else {
                    if loading { ProgressView().frame(maxWidth: .infinity).padding(60) }
                    ForEach(channels) { row($0) }
                }
            }
            // A row grows and gets its outline under the highlight: with less room, its ends are cut off.
            .padding(18)
        }
        .focusSection()
    }

    private func row(_ channel: Playable) -> some View {
        Button { choose(channel) } label: {
            HStack(spacing: 20) {
                ChannelLogo(item: channel)
                ChannelLine(channel: channel)
            }
        }
        .buttonStyle(RowStyle(selected: true))
        .focused($focus, equals: channel.id)
    }

    private func start() async {
        let groups = (try? await app.groups(.live)) ?? []
        sides = app.sides(groups)
        side = app.side(of: nil)
        let first = !app.favouriteChannels.isEmpty ? AppModel.favoritesGroup.id
            : !app.library.recentChannels.isEmpty ? Self.recentGroup : lines.first?.id ?? ""
        open(first, move: true)
        for game in sports.ahead.filter({ $0.state == .live && $0.sides.count == 2 }).prefix(6) {
            if let channel = await app.channels(for: game).first?.channel { games.append((game, channel)) }
        }
    }

    /// Shows a group's channels. With `move`, the highlight goes to the first of them.
    private func open(_ id: String, move: Bool) {
        group = id
        channels = []
        loading = id != Self.gamesGroup
        Task {
            var list: [Playable] = []
            if id == Self.recentGroup { list = app.library.recentChannels }
            else if id != Self.gamesGroup { list = (try? await app.channels(id)) ?? [] }
            // Another group may have been opened while this one was slow to come.
            guard group == id else { return }
            channels = list
            loading = false
            await Task.yield()
            if move { focus = list.first?.id ?? "group|\(id)" }
        }
    }

    private func search() async {
        guard searching else { found = []; return }
        try? await Task.sleep(for: .milliseconds(250))
        guard !Task.isCancelled else { return }
        let result = await app.searchGuide(query)
        guard !Task.isCancelled else { return }
        var seen = Set<String>()
        found = (result.channels + result.now.map(\.channel)).filter { seen.insert($0.id).inserted }
    }
}

/// The groups, apart from the rest: a playlist has hundreds, and drawing them all again at every step made the highlight lag.
private struct PickerGroups: View, Equatable {
    let lines: [PlaylistSide.Line]
    let selected: String
    var focus: FocusState<String?>.Binding
    let open: (String) -> Void

    nonisolated static func == (a: PickerGroups, b: PickerGroups) -> Bool { a.lines == b.lines && a.selected == b.selected }

    var body: some View {
        ScrollView(showsIndicators: false) {
            LazyVStack(spacing: 5) {
                ForEach(lines) { line in
                    Button { open(line.id) } label: {
                        Text(line.name).font(.system(size: 25, weight: .semibold)).lineLimit(1)
                    }
                    .buttonStyle(RowStyle(selected: line.id == selected))
                    .focused(focus, equals: "group|\(line.id)")
                }
            }
            .padding(14)
        }
        .focusSection()
    }
}
