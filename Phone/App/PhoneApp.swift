import SwiftUI

@main
struct PhoneApp: App {
    /// Nil until someone has signed in.
    @State private var account = PhoneLogin.load()

    var body: some Scene {
        WindowGroup {
            Group {
                if let account {
                    PhoneTabs(model: PhoneModel(account: account)) { PhoneLogin.save(nil); self.account = nil }
                        .id(account.id)
                } else {
                    PhoneSignIn { PhoneLogin.save($0); account = $0 }
                }
            }
            .preferredColorScheme(.dark)
            .tint(.white)
        }
    }
}

extension Account {
    var provider: TVProvider { isList ? M3UProvider(account: self) : XtreamClient(account: self) }
}

/// The same pages and icons as the Apple TV's menu. Sports and Movies & TV come next.
struct PhoneTabs: View {
    @State var model: PhoneModel
    let signOut: () -> Void

    var body: some View {
        TabView {
            Tab("Home", systemImage: "house.fill") { PhoneHome(signOut: signOut) }
            Tab("Live TV", systemImage: "tv") { PhoneLive() }
            Tab("Search", systemImage: "magnifyingglass", role: .search) { PhoneSearch() }
        }
        .environment(model)
        .fullScreenCover(item: $model.watching) { PhonePlayer(watching: $0).environment(model) }
        .task { await model.load() }
    }
}
