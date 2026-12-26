import SwiftUI

@main
struct CouchTVApp: App {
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
    }
}

enum Page: String { case home, live, movies, series, search, settings }

struct MainView: View {
    @Environment(AppModel.self) private var model
    @State private var page = Demo.page ?? .home

    var body: some View {
        TabView(selection: $page) {
            Tab("Home", systemImage: "house", value: Page.home) { HomeView() }
            Tab("Live TV", systemImage: "tv", value: Page.live) { LiveView() }
            Tab("Movies", systemImage: "film", value: Page.movies) { BrowseView(section: .movies) }
            Tab("Series", systemImage: "rectangle.stack", value: Page.series) { BrowseView(section: .series) }
            Tab("Search", systemImage: "magnifyingglass", value: Page.search) { SearchView() }
            Tab("Settings", systemImage: "gearshape", value: Page.settings) { SettingsView() }
        }
        .tabViewStyle(.sidebarAdaptable) // tvOS 26 draws this as the floating Liquid Glass side rail.
        .task { await model.refreshInfo() }
        .onAppear { if Demo.showsPlayer { model.play(Demo.library.recentChannels, at: 0) } }
    }
}
