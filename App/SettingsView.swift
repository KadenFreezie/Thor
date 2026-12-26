import SwiftUI

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var confirming = false

    var body: some View {
        ZStack {
            AmbientBackground()
            RadialGradient(colors: [Theme.glowWarm.opacity(0.6), .clear], center: .topTrailing, startRadius: 0, endRadius: 1200)
                .ignoresSafeArea()
            VStack(alignment: .leading, spacing: 44) {
                Text("Settings").font(.system(size: 68, weight: .bold))
                VStack(alignment: .leading, spacing: 24) {
                    line("Server", model.account.flatMap { URLComponents(string: $0.server)?.host } ?? "–")
                    line("Username", model.account?.username ?? "–")
                    line("Status", model.info?.status ?? "–")
                    line("Expires", model.info?.expires.map { $0.formatted(date: .long, time: .omitted) } ?? "No end date sent")
                    line("Streams at once", model.info?.maxConnections.map(String.init) ?? "–")
                }
                .padding(44)
                .frame(width: 1000)
                .glassPanel()
                HStack(spacing: 26) {
                    Button { model.clearCaches() } label: { Label("Reload channels and titles", systemImage: "arrow.clockwise") }
                        .buttonStyle(PillStyle())
                    Button { confirming = true } label: { Label("Sign out", systemImage: "rectangle.portrait.and.arrow.right") }
                        .buttonStyle(PillStyle())
                }
                Text("Playback by VLCKit, © VideoLAN, LGPL 2.1").font(.system(size: 21)).foregroundStyle(Theme.faint)
            }
            .padding(Theme.edge)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .alert("Sign out?", isPresented: $confirming) {
            Button("Sign out", role: .destructive) { model.signOut() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This also clears favourites and resume points on this Apple TV.")
        }
    }

    private func line(_ name: String, _ value: String) -> some View {
        HStack {
            Text(name).foregroundStyle(Theme.secondary)
            Spacer()
            Text(value).fontWeight(.semibold)
        }
        .font(.system(size: 29))
    }
}
