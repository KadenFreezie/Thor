import SwiftUI

@main
struct ThorApp: App {
    @State private var model = AppModel()
    @State private var sports = SportsModel()
    @State private var phone = PhoneSetup()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .environment(sports)
                .environment(phone)
                .preferredColorScheme(.dark)
        }
    }
}

struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(SportsModel.self) private var sports
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var still
    /// How many times Thor was opened. Each gets an animation of its own.
    @State private var openings = 0
    /// Thor is on screen. From the system itself: what SwiftUI says about it can come late, or not at all while tvOS puts an app to sleep.
    @State private var front = false

    /// Everything that decides whether the launch animation shows.
    private var facts: String {
        let p = model.preferences
        return "launch animation \(p.intro), animations \(p.animations), launch sound \(p.introSound), Reduce Motion \(still), playing \(model.playing != nil), signing in \(model.addingPlaylist), phone setup \(model.settingUp), always ask \(p.askProfile)"
    }

    private var introduces: Bool { model.preferences.introduces(still: still) }

    var body: some View {
        @Bindable var model = model
        ZStack {
            Group {
                if model.needsSetup { SetupView() } else if model.choosingProfile { ProfilePicker() } else { MainView() }
            }
            .disabled(model.pinAsk != nil)
            if let ask = model.pinAsk { PinPad(ask: ask).transition(.opacity) }
            if model.playing == nil { introduction }
            if model.entering { LaunchAnimation(look: model.enteringBare ? .letter : model.preferences.launchLook, brief: true, bare: model.enteringBare) { model.entering = false }.transition(.identity).zIndex(1) }
        }
        .onChange(of: "\(model.preferences.accent)|\(model.preferences.accentOutline)", initial: true) { _, _ in
            Tint.shared.use(model.preferences.accent, outline: model.preferences.accentOutline)
        }
        .onAppear {
            Flow.lookAtScreen()
            testLog("Thor \(AppModel.version) started, tvOS \(UIDevice.current.systemVersion), \(Int(UIScreen.main.bounds.width))x\(Int(UIScreen.main.bounds.height)) at \(UIScreen.main.scale)")
            testLog("At the start: \(facts), to be shown \(model.opening && introduces)")
        }
        .onChange(of: introduces, initial: true) { _, on in if !on { model.opening = false } }
        // Switching one of them on in Settings shows what it is.
        .onChange(of: model.preferences.intro) { _, on in if on { open() } }
        .onChange(of: model.preferences.introSound) { _, on in if on { open() } }
        .onChange(of: model.preferences.launchLook) { _, _ in open() }
        .onChange(of: model.introShows) { _, _ in open() }
        .environment(\.moves, model.preferences.animations && !still)
        .environment(\.motion, model.preferences.motion(still: still))
        .environment(\.rainbow, model.preferences.rainbow)
        .animation(.easeInOut(duration: 0.3), value: model.choosingProfile)
        .animation(.easeInOut(duration: 0.2), value: model.pinAsk == nil)
        .onChange(of: "\(model.profile.id)|\(model.restores)|\(model.isDemo)", initial: true) { _, _ in sports.use(profile: model.profile.id, samples: model.isDemo) }
        .onOpenURL { testLog("Opened from the home screen row, so no launch animation"); model.opening = false; model.link = $0 }
        .task(id: "\(model.link?.absoluteString ?? "")|\(model.choosingProfile)|\(model.account?.id ?? "")|\(model.needsSetup)") { follow() }
        // For the Test Log: whether the app stood still just after the start, when, and for how long.
        .task {
            let start = Date()
            while !Task.isCancelled, Date().timeIntervalSince(start) < 30 {
                let before = Date()
                try? await Task.sleep(for: .milliseconds(50))
                let late = Date().timeIntervalSince(before) - 0.05
                if late > 0.1, !Task.isCancelled { testLog("Start: stood still \(Int(late * 1000)) ms, \(Int(before.timeIntervalSince(start))) s in\(model.opening ? ", during the animation" : "")") }
            }
        }
        .task(id: "\(model.choosingProfile)|\(model.account == nil)|\(model.needsSetup)") {
            // Long enough for something picked on the home screen to come first.
            // The first screen has to be up and settled too before the player goes over it.
            repeat { try? await Task.sleep(for: .seconds(1.2)) } while (!model.awake || model.opening) && !Task.isCancelled
            if !Task.isCancelled { model.openLastChannel() }
        }
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(5))
                if model.awake { model.recordings.check(model); model.sync.tick(model) }
                if let now = model.checkReminders() { await model.go(to: now, sports) }
            }
        }
        .task {
            // Well after the start, which has more important things to load.
            try? await Task.sleep(for: .seconds(15))
            while !Task.isCancelled {
                await model.lookForNewVersion()
                try? await Task.sleep(for: .seconds(12 * 3600))
            }
        }
        .modifier(ReminderAlert(active: model.playing == nil))
        .modifier(RecordingAlerts(active: model.playing == nil))
        .onChange(of: phase, initial: true) { _, now in
            model.awake = now == .active
            if now == .active { Trail.resume(); model.stir() } else if now == .background { Trail.pause(); model.dropCarried() } else { Trail.rest() }
        }
        .onChange(of: model.playing == nil) { _, closed in if closed { Trail.mark(.browsing, after: 5) } else { LaunchSound.stop() } }
        // The Apple TV keeps Thor in memory, so most of the time opening it only brings it back. It gets ready for that on the
        // way out: the first thing on screen is then the animation, and not the page from last time.
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didEnterBackgroundNotification)) { _ in
            testLog("tvOS: in the background")
            front = false
            // SwiftUI doesn't always say so (above), and a new version installed now would pass for a crash.
            Trail.pause()
            model.wentAway()
            model.syncOnLeaving()
            if !model.atTrailer {
                model.askAgain()
                open()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in testLog("tvOS: in front"); front = true; Trail.resume(); model.cameBack() }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.willResignActiveNotification)) { _ in testLog("tvOS: no longer in front"); front = false }
        .onChange(of: phase, initial: true) { _, now in testLog("SwiftUI: \(now)"); if now == .active { front = true } }
        // Leaving for the home screen is when its row is about to be seen.
        .onChange(of: phase) { _, now in if now == .inactive { Task { await HomeRowWriter.update(model, sports) } } }
        .task(id: "\(model.profile.id)|\(model.preferences.homeRow)|\(model.guideVersion)") {
            try? await Task.sleep(for: .seconds(10))
            if !Task.isCancelled { await HomeRowWriter.update(model, sports) }
        }
        .fullScreenCover(item: $model.playing) { request in
            ZStack {
                if request.multi { MultiScreen(request: request) } else if request.choosing { SourcesScreen(request: request) } else { PlayerScreen(request: request) }
                // Coming back to a channel: the player lies over everything else, so it is needed here too.
                introduction
            }
            .environment(\.moves, model.preferences.animations && !still)
            .environment(\.motion, model.preferences.motion(still: still))
            .environment(\.rainbow, model.preferences.rainbow)
            .id(request.token)
            .modifier(ReminderAlert(active: true))
            .modifier(RecordingAlerts(active: true))
        }
        .fullScreenCover(isPresented: $model.addingPlaylist) { LoginView() }
        .fullScreenCover(isPresented: $model.settingUp) { PhoneSetupScreen() }
        .fullScreenCover(isPresented: $model.checking4K) { Check4KScreen() }
        .fullScreenCover(isPresented: $model.checkedList) { CheckedScreen() }
        // After the way in: the launch animation lies beneath a screen like this.
        .fullScreenCover(isPresented: Binding(get: { model.tutorial && !model.entering }, set: { model.tutorial = $0 })) { TourScreen() }
    }

    @ViewBuilder private var introduction: some View {
        if model.opening, introduces {
            LaunchAnimation(look: model.preferences.launchLook, sound: model.preferences.introSound, run: front) { model.opening = false }
                .id(openings).transition(.identity).zIndex(1)
        }
    }

    /// The launch animation, as soon as Thor is in front. Not while signing in or setting up, which lie over it.
    private func open() {
        testLog("Launch animation asked for: \(facts)")
        guard introduces, !Demo.isOn, !model.addingPlaylist, !model.settingUp else { return }
        LaunchSound.stop()
        openings += 1
        model.opening = true
    }

    /// Opens what was picked on the home screen, once someone is signed in and has said who they are.
    private func follow() {
        guard let link = model.link, !model.needsSetup, !model.choosingProfile else { return }
        model.link = nil
        guard let id = URLComponents(url: link, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "id" })?.value else { return }
        switch link.host {
        case "channel":
            let known = model.library.favourites.filter(\.isLive) + model.library.recentChannels
            if let channel = known.first(where: { $0.id == id }) { model.play(channel) }
        case "game":
            // On its own: taking the link away has just ended the task this runs in.
            Task {
                await sports.loadMine()
                await model.open(sports.game(id).flatMap { $0.state == .live ? $0 : nil })
            }
        default: break
        }
    }
}

extension AppModel {
    /// Plays the best channel for a game, or goes to the sports page when there is none.
    func open(_ game: Game?) async {
        let matches = game == nil ? [] : await channels(for: game!)
        if let best = matches.first { watch(matches, from: best); return }
        playing = nil
        page = .sports
    }

    /// Changes to what a reminder is about, without asking. Where no channel can be found for it, the reminder comes up as usual.
    func go(to due: Reminder, _ sports: SportsModel) async {
        if let channel = due.channel { play(channel); return }
        await sports.load(day: due.start, also: due.gameID.components(separatedBy: "|").first.flatMap(League.at))
        guard let game = sports.game(due.gameID), game.state != .final else { show(due); return }
        let matches = await channels(for: game)
        if let best = matches.first { watch(matches, from: best) } else { show(due) }
    }
}

/// Says that something is starting, on whatever screen is up.
struct ReminderAlert: ViewModifier {
    let active: Bool
    @Environment(AppModel.self) private var model
    @Environment(SportsModel.self) private var sports

    func body(content: Content) -> some View {
        content.alert(model.due?.title ?? "", isPresented: Binding(get: { active && model.reminding }, set: { if !$0 { model.reminding = false } })) {
            Button("Watch", action: watch)
            Button("Not now", role: .cancel) {}
        } message: {
            Text(model.due?.words(at: Date()) ?? "")
        }
    }

    private func watch() {
        guard let due = model.due else { return }
        Task {
            // The alert has to be gone before the player can open.
            try? await Task.sleep(for: .seconds(0.6))
            if let channel = due.channel { model.play(channel); return }
            await sports.load(day: due.start, also: due.gameID.components(separatedBy: "|").first.flatMap(League.at))
            await model.open(sports.game(due.gameID).flatMap { $0.state == .final ? nil : $0 })
        }
    }
}

/// Around a page that has slid over: round corners, and nothing of the page past them. Drawn over it, because cutting
/// the page itself to shape would cost a drawing pass at all times.
private struct PageFrame: View {
    var body: some View {
        GeometryReader { box in
            let page = CGRect(origin: .zero, size: box.size)
            Path { path in
                path.addRect(page.insetBy(dx: -900, dy: -900))
                path.addRoundedRect(in: page, cornerSize: CGSize(width: 56, height: 56), style: .continuous)
            }
            .fill(Theme.canvas, style: FillStyle(eoFill: true))
            RoundedRectangle(cornerRadius: 56, style: .continuous).strokeBorder(Color.white.opacity(0.2), lineWidth: 2)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Darkens the page behind a menu that has no panel.
private struct MenuShade: View {
    var body: some View {
        LinearGradient(stops: [.init(color: Theme.canvas.opacity(0.98), location: 0), .init(color: Theme.canvas.opacity(0.95), location: 0.25),
                               .init(color: Theme.canvas.opacity(0.35), location: 0.65)], startPoint: .leading, endPoint: .trailing)
            .ignoresSafeArea()
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// Sidebar on the left, the current page beside it, and one glass panel that can slide in from the right.
struct MainView: View {
    @Environment(AppModel.self) private var model
    @Environment(SportsModel.self) private var sports
    @Environment(\.moves) private var moves
    @Environment(\.motion) private var motion
    @State private var path = NavigationPath()
    @State private var leaving = false
    @FocusState private var side: Sidebar.Item?

    /// The sidebar is open only while it is in use, on every page.
    private var open: Bool { side != nil && side != .exit || Tour.shared.step == .menu }
    private var style: MenuStyle { model.preferences.menuStyle }
    /// The page as a whole slides over, rather than what is on it. It keeps its size, and its right side leaves the screen.
    private var slid: Bool { style == .step && open && path.isEmpty }

    var body: some View {
        ZStack(alignment: .leading) {
            if style == .step { Theme.canvas.ignoresSafeArea() }
            NavigationStack(path: $path) {
                ZStack {
                    // Stays while pages come and go. Without it the Apple TV's own pale backdrop flashed up between them.
                    Theme.canvas.ignoresSafeArea()
                    page
                        .id(model.page)
                        .transition(PageMove(motion: motion.page) { model.downwards })
                }
                .animation(moves ? Animation.easeOut(duration: 0.2) : nil, value: model.page)
                .environment(\.pageInset, style.inset)
                .environment(\.menuOpen, open && style != .step)
                .environment(\.menuShift, open ? style.shift : 0)
                .environment(\.menuPace, style.pace)
                .navigationDestination(for: Title.self) { DetailView(title: $0) }
                .navigationDestination(for: Maker.self) { MakerPage(maker: $0) }
                .navigationDestination(for: CalendarRoute.self) { _ in CalendarPage() }
                .navigationDestination(for: Game.self) { GameView(opened: $0) }
            }
            .focusSection()
            .disabled(model.drawer != nil)
            .overlay { if style == .step { PageFrame().opacity(slid ? 1 : 0) } }
            .offset(x: slid ? 458 : 0)
            if style == .plain { MenuShade().opacity(open && path.isEmpty ? 1 : 0) }
            if path.isEmpty {
                Sidebar(focus: $side, style: style, compact: !open, leave: leave)
                    .disabled(model.drawer != nil || leaving || model.rearranging)
                    .transition(.move(edge: .leading).combined(with: .opacity))
            }
            if let drawer = model.drawer {
                DrawerView(drawer: drawer).transition(.move(edge: .trailing).combined(with: .opacity))
            }
        }
        .animation(Theme.spring, value: path.isEmpty)
        .animation(Theme.spring, value: model.drawer)
        .animation(style.pace, value: open)
        .onChange(of: open, initial: true) { _, now in model.menuOpen = now }
        .onExitCommand(perform: back)
        .onChange(of: side) { old, now in
            model.stir()
            if (old == nil) != (now == nil) { testLog("Menu: \(now == nil ? "left" : "highlighted")") }
            if now == .exit { leave() }
        }
        .onAppear {
            side = entrance
            model.drawer = Demo.drawer
            if Demo.showsGame {
                Task {
                    await sports.loadMine()
                    if let game = sports.mine.first { path.append(game) }
                }
            }
            if Demo.showsDetail, let title = Demo.library.favourites.compactMap(Title.init).first { path.append(title) }
            if Demo.showsPlayer, let item = Demo.playerItem { model.play(item) }
            if Demo.showsMulti { model.playing = PlayRequest(queue: Array(Demo.library.favourites.filter(\.isLive)), index: 0, multi: true) }
        }
        .onChange(of: model.page) { _, _ in path = NavigationPath(); model.stir() }
        .onChange(of: model.going) { _, next in
            guard let next else { return }
            switch next {
            case .title(let one): path.append(one)
            case .game(let one): path.append(one)
            }
            model.going = nil
        }
        .onChange(of: model.drawer) { _, now in
            guard now == nil else { return }
            model.applyHiding()
        }
        .task(id: "\(model.lineup)|\(model.visits)") {
            // Nothing on screen waits for this.
            async let info: Void = model.refreshInfo()
            await model.refreshLinks()
            while !Task.isCancelled {
                await model.keepUpToDate()
                try? await Task.sleep(for: .seconds(600))
            }
            await info
        }
    }

    /// Hands the highlight to the page. With the sidebar switched off for a moment the page is the only place left
    /// for it to go, which works from every row and on every page.
    private func leave() {
        guard side != nil, !leaving else { return }
        model.entries += 1
        hold()
    }

    /// Keeps the highlight out of the sidebar while the page rearranges itself.
    private func hold() {
        guard !leaving else { return }
        leaving = true
        Task {
            try? await Task.sleep(for: .milliseconds(400))
            leaving = false
        }
    }

    /// Back closes the panel, then goes up inside the page, then returns to the sidebar, then leaves the app. Details pages close themselves.
    private var back: (() -> Void)? {
        switch model.drawer {
        case .follow(.some)?: return { model.drawer = .follow(nil) }
        case .some: return { model.drawer = nil }
        case nil: break
        }
        if !path.isEmpty || side != nil { return nil }
        if model.stepPage == model.page { return { hold(); model.steps += 1 } }
        return { side = entrance }
    }

    /// Where the highlight goes to open the menu. Rows that are out of sight can't take it, so the menu's door does and passes it on.
    private var entrance: Sidebar.Item { style.hides && !open ? .door : .page(model.page) }

    @ViewBuilder private var page: some View {
        switch model.page {
        case .home: HomeView()
        case .search: SearchView()
        case .favorites: FavoritesView()
        case .recordings: RecordingsView()
        case .live: GuideView(model.guideMemory.flatMap { $0.fits(model) ? $0 : nil })
        case .settings: SettingsView()
        case .sports: SportsView()
        case .movies: TitlesView()
        case .discover: TitlesView()
        }
    }
}
