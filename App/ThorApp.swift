import SwiftUI

@main
struct ThorApp: App {
    @State private var model = AppModel()
    @State private var sports = SportsModel()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .environment(sports)
                .preferredColorScheme(.dark)
        }
    }
}

struct RootView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        Group {
            if model.account == nil { LoginView() } else { MainView() }
        }
        .fullScreenCover(item: $model.playing) { request in
            Group {
                if request.multi { MultiScreen(request: request) } else { PlayerScreen(request: request) }
            }
            .id(request.token)
        }
        .fullScreenCover(isPresented: $model.addingPlaylist) { LoginView() }
    }
}

/// Sidebar on the left, the current page beside it, and one glass panel that can slide in from the right.
struct MainView: View {
    @Environment(AppModel.self) private var model
    @Environment(SportsModel.self) private var sports
    @State private var path = NavigationPath()
    @State private var leaving = false
    @FocusState private var side: Sidebar.Item?

    /// The sidebar is open only while it is in use, on every page.
    private var open: Bool { side != nil && side != .exit }

    var body: some View {
        ZStack(alignment: .leading) {
            NavigationStack(path: $path) {
                page
                    .environment(\.pageInset, Theme.railInset)
                    .environment(\.menuOpen, open)
                    .navigationDestination(for: Title.self) { DetailView(title: $0) }
                    .navigationDestination(for: Game.self) { GameView(opened: $0) }
            }
            .focusSection()
            .disabled(model.drawer != nil)
            if path.isEmpty {
                Sidebar(focus: $side, compact: !open, leave: leave)
                    .disabled(model.drawer != nil || leaving)
                    .transition(.move(edge: .leading).combined(with: .opacity))
            }
            if let drawer = model.drawer {
                DrawerView(drawer: drawer).transition(.move(edge: .trailing).combined(with: .opacity))
            }
        }
        .animation(Theme.spring, value: path.isEmpty)
        .animation(Theme.spring, value: model.drawer)
        .animation(Theme.spring, value: open)
        .onExitCommand(perform: back)
        .onChange(of: side) { _, now in if now == .exit { leave() } }
        .onAppear {
            side = .page(model.page)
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
            if Demo.foldsMenu { Task { try? await Task.sleep(for: .seconds(4)); leave() } }
        }
        .onChange(of: model.page) { _, _ in path = NavigationPath() }
        .onChange(of: model.drawer) { closed, now in
            guard now == nil else { return }
            if closed == .settings { side = .settings }
            model.applyHiding()
        }
        .task(id: model.account?.id) {
            await model.refreshInfo()
            while !Task.isCancelled {
                await model.loadGuide()
                try? await Task.sleep(for: .seconds(4 * 3600))
            }
        }
    }

    /// Hands the highlight to the page. With the sidebar switched off for a moment the page is the only place left
    /// for it to go, which works from every row and on every page.
    private func leave() {
        guard side != nil, !leaving else { return }
        leaving = true
        model.entries += 1
        Task {
            try? await Task.sleep(for: .milliseconds(400))
            leaving = false
        }
    }

    /// Back closes the panel, then returns to the sidebar, then leaves the app. Details pages close themselves.
    private var back: (() -> Void)? {
        switch model.drawer {
        case .follow(.some)?: return { model.drawer = .follow(nil) }
        case .some: return { model.drawer = nil }
        case nil: break
        }
        if !path.isEmpty || side != nil { return nil }
        return { side = .page(model.page) }
    }

    @ViewBuilder private var page: some View {
        switch model.page {
        case .home: HomeView()
        case .search: SearchView()
        case .favorites: FavoritesView()
        case .live: GuideView()
        case .sports: SportsView()
        case .series: BrowseView(section: .series).id(Catalogue.series)
        case .movies: BrowseView(section: .movies).id(Catalogue.movies)
        }
    }
}
