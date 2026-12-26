import SwiftUI

@main
struct OdinTVApp: App {
    @State private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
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
            PlayerScreen(request: request)
        }
        .fullScreenCover(isPresented: $model.addingPlaylist) { LoginView() }
    }
}

/// Sidebar on the left, the current page beside it, and one glass panel that can slide in from the right.
struct MainView: View {
    @Environment(AppModel.self) private var model
    @State private var path: [Title] = []
    @FocusState private var side: Sidebar.Item?

    /// The guide needs the width, so there the sidebar folds to icons until it is used.
    private var compact: Bool { model.page == .live && side == nil }

    var body: some View {
        ZStack(alignment: .leading) {
            NavigationStack(path: $path) {
                page
                    .environment(\.pageInset, model.page == .live ? Theme.railInset : Theme.inset)
                    .navigationDestination(for: Title.self) { DetailView(title: $0) }
            }
            .focusSection()
            .disabled(model.drawer != nil)
            if path.isEmpty {
                if model.page == .live && side != nil {
                    LinearGradient(colors: [.black.opacity(0.85), .clear], startPoint: .leading, endPoint: .init(x: 0.5, y: 0.5))
                        .ignoresSafeArea()
                        .allowsHitTesting(false)
                        .transition(.opacity)
                }
                Sidebar(focus: $side, compact: compact)
                    .disabled(model.drawer != nil)
                    .transition(.move(edge: .leading).combined(with: .opacity))
            }
            if let drawer = model.drawer {
                DrawerView(drawer: drawer).transition(.move(edge: .trailing).combined(with: .opacity))
            }
        }
        .animation(Theme.spring, value: path.isEmpty)
        .animation(Theme.spring, value: model.drawer)
        .animation(Theme.spring, value: compact)
        .onExitCommand(perform: back)
        .onAppear {
            side = .page(model.page)
            model.drawer = Demo.drawer
            if Demo.showsPlayer, let item = Demo.playerItem { model.play(item) }
        }
        .onChange(of: model.page) { _, _ in path = [] }
        .onChange(of: model.drawer) { closed, now in if now == nil, closed == .settings { side = .settings } }
        .task(id: model.account?.id) {
            await model.refreshInfo()
            while !Task.isCancelled {
                await model.loadGuide()
                try? await Task.sleep(for: .seconds(4 * 3600))
            }
        }
    }

    /// Back closes the panel, then returns to the sidebar, then leaves the app. Details pages close themselves.
    private var back: (() -> Void)? {
        if model.drawer != nil { return { model.drawer = nil } }
        if !path.isEmpty || side != nil { return nil }
        return { side = .page(model.page) }
    }

    @ViewBuilder private var page: some View {
        switch model.page {
        case .home: HomeView()
        case .search: SearchView()
        case .favorites: FavoritesView()
        case .live: GuideView()
        case .series: BrowseView(section: .series).id(Catalogue.series)
        case .movies: BrowseView(section: .movies).id(Catalogue.movies)
        }
    }
}
