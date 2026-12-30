import SwiftUI

@main
struct PhoneApp: App {
    /// Nil until someone has signed in.
    @State private var account = PhoneLogin.load()

    var body: some Scene {
        WindowGroup {
            Group {
                if let account {
                    PhoneGroups(account: account) { PhoneLogin.save(nil); self.account = nil }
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
