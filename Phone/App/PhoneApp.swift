import SwiftUI
import UserNotifications

@main
struct PhoneApp: App {
    /// Nil until someone has signed in.
    @State private var account = PhoneLogin.load()
    /// The shield and the name, as when the Apple TV opens.
    @State private var opening = true
    @Environment(\.scenePhase) private var phase

    init() {
        UNUserNotificationCenter.current().delegate = PhoneTapped.shared
        testLog("Thor \(PhoneModel.version) started, iOS \(UIDevice.current.systemVersion)")
    }

    var body: some Scene {
        WindowGroup {
            ZStack {
                Color.black.ignoresSafeArea()
                if let account {
                    PhoneRoot(account: account, use: { PhoneLogin.save($0); self.account = $0 }) {
                        PhoneLogin.remove(account.id)
                        self.account = PhoneLogin.load()
                    }
                        // Made anew when the playlist in use is another one, or its password was changed.
                        .id(account.id + Backup.fingerprint(account.password))
                } else {
                    PhoneSignIn { PhoneLogin.save($0); account = $0 }
                }
                if opening {
                    PhoneLaunch(run: phase == .active) { withAnimation(.easeOut(duration: 0.25)) { opening = false } }
                        .transition(.opacity)
                        .zIndex(1)
                }
            }
            .preferredColorScheme(.dark)
            .buttonBorderShape(.roundedRectangle(radius: PhoneShape.button))
            .tint(.white)
        }
    }
}

/// The Apple TV's launch animation, drawn in the shape of this screen.
private struct PhoneLaunch: View {
    let run: Bool
    let done: () -> Void
    private let preferences = UserDefaults.standard.data(forKey: "preferences")
        .flatMap { try? JSONDecoder().decode(Preferences.self, from: $0) } ?? Preferences()

    var body: some View {
        GeometryReader { space in
            // Wide enough for the name, whichever way the screen is held.
            let width = max(1350, 900 * space.size.width / max(1, space.size.height))
            let scale = space.size.width / width
            let screen = CGSize(width: width, height: space.size.height / max(0.01, scale))
            LaunchAnimation(look: preferences.launchLook, sound: preferences.introSound, run: run, screen: screen, done: done)
                .scaleEffect(scale)
                .position(x: space.size.width / 2, y: space.size.height / 2)
        }
        .ignoresSafeArea()
    }
}

extension Account {
    var provider: TVProvider { isList ? M3UProvider(account: self) : XtreamClient(account: self) }
}

/// Makes the playlist's model once. Made in the view's own `init` it would be made again, and thrown away, at every redraw.
private struct PhoneRoot: View {
    let account: Account
    let use: (Account) -> Void
    let signOut: () -> Void
    @State private var model: PhoneModel?

    var body: some View {
        if let model {
            PhoneTabs(use: use, signOut: signOut, model: model)
        } else {
            Color.black.onAppear { model = PhoneModel(account: account) }
        }
    }
}

/// A page as it arrives, with the accent on what is on it.
private struct PhoneTabPage: ViewModifier {
    let arrives: PhonePageArrives
    let tint: Color

    func body(content: Content) -> some View {
        content.modifier(arrives).tint(tint)
    }
}

/// The same pages and icons as the Apple TV's menu.
struct PhoneTabs: View {
    let use: (Account) -> Void
    let signOut: () -> Void
    let model: PhoneModel
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var still
    /// The guided tour, once after the first sign-in.
    @AppStorage("phoneToured") private var toured = false
    /// The page that is up. Empty until the model has said which to open on.
    @State private var page = ""
    /// Whether the page that is up was reached going right along the menu.
    @State private var down = true

    private static let order = ["home", "live", "sports", "titles", "discover", "favorites", "search"]

    /// How a page arrives, and the accent for what is on it: the bar below it is plain glass, so the tint is set again per page.
    private func pageIn() -> PhoneTabPage { PhoneTabPage(arrives: PhonePageArrives(down: down, moves: model.preferences.animations && !still), tint: model.tint) }

    var body: some View {
        @Bindable var model = model
        let picked = Binding(get: { page }, set: { next in
            down = (Self.order.firstIndex(of: next) ?? 0) > (Self.order.firstIndex(of: page) ?? 0)
            page = next
        })
        TabView(selection: picked) {
            Tab("Home", systemImage: "house.fill", value: "home") { PhoneHome(signOut: signOut).modifier(pageIn()) }
            Tab("Live TV", systemImage: "tv", value: "live") { PhoneLive().modifier(pageIn()) }
            Tab("Sports", systemImage: "trophy.fill", value: "sports") { PhoneSports().modifier(pageIn()) }
            if model.offersTitles { Tab("Movies & TV", systemImage: "film", value: "titles") { PhoneTitles().modifier(pageIn()) } }
            // In the iPad's sidebar, where there is room for the Apple TV's whole menu. An iPhone would put a "More" tab
            // in place of Search for them, so there they are on the Search page.
            if UIDevice.current.userInterfaceIdiom == .pad {
                if model.hasTitles { Tab("Discover", systemImage: "safari", value: "discover") { PhoneDiscoverTab().modifier(pageIn()) }.defaultVisibility(.hidden, for: .tabBar) }
                Tab("Favorites", systemImage: "heart.fill", value: "favorites") { PhoneFavorites().modifier(pageIn()) }.defaultVisibility(.hidden, for: .tabBar)
            }
            Tab("Search", systemImage: "magnifyingglass", value: "search", role: .search) { PhoneSearch().modifier(pageIn()) }
        }
        .task {
            // Asked every few seconds, and only now and then is there anything to do.
            while !Task.isCancelled {
                model.sync.tick(model)
                try? await Task.sleep(for: .seconds(5))
            }
        }
        .onAppear {
            guard page.isEmpty else { return }
            let start = model.preferences.startPage
            // Favorites has a page of its own only on an iPad.
            page = start == .favorites && UIDevice.current.userInterfaceIdiom != .pad ? "live" : start.rawValue
        }
        .environment(\.motion, model.preferences.motion(still: still))
        .transaction { if !model.preferences.animations { $0.animation = nil } }
        // A sidebar on an iPad.
        .tabViewStyle(.sidebarAdaptable)
        // The tab bar and the sidebar are plain liquid glass with white marks, no accent. The pages set their own tint again.
        .tint(.white)
        .tabBarMinimizeBehavior(.onScrollDown)
        .overlay {
            if model.choosingProfile {
                PhoneProfilePicker { withAnimation(.snappy) { model.choosingProfile = false } }.transition(.opacity)
            }
        }
        .overlay {
            if !toured, !model.choosingProfile {
                PhoneTour { withAnimation(.snappy) { toured = true } }.transition(.opacity)
            }
        }
        .environment(model)
        .fullScreenCover(item: $model.multi) { PhoneMulti(watching: $0).environment(model) }
        .fullScreenCover(item: $model.watching) { one in
            Group {
                if one.choosing { PhoneSources(watching: one) } else { PhonePlayer(watching: one) }
            }
            .environment(model)
            .environment(\.motion, model.preferences.motion(still: still))
        }
        .onChange(of: PhoneTapped.shared.channel, initial: true) { _, _ in openReminded() }
        .onChange(of: model.loaded) { _, _ in openReminded() }
        // Outermost, so that sheets and the player take the accent and the shape of the buttons too.
        .tint(model.tint)
        .toggleStyle(PhoneSwitch(knob: model.onTint))
        .buttonBorderShape(.roundedRectangle(radius: PhoneShape.button))
        .task {
            model.brought = use
            await model.load()
        }
        .onChange(of: phase) { _, now in
            if now != .inactive { testLog(now == .active ? "In front" : "In the background") }
            if now == .active {
                model.cameBack()
                model.jelly.wake()
                model.sync.wake()
            } else if now == .background {
                model.left = true
                guard model.sync.isWaiting else { return }
                let stay = Stay()
                Task { await model.sync.now(model); stay.end() }
            }
        }
    }

    /// The channel of the reminder that was tapped, once the channels are there.
    private func openReminded() {
        guard let id = PhoneTapped.shared.channel, model.loaded else { return }
        PhoneTapped.shared.channel = nil
        model.open(channel: id)
    }
}
