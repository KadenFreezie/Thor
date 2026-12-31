import SwiftUI

/// Settings > Movies and TV > Trakt and Simkl.
struct TrackingRows: View {
    @Environment(AppModel.self) private var model
    @State private var asked = false
    @State private var leaving: TrackService?

    var body: some View {
        let tracker = model.tracker, profile = model.profile
        VStack(alignment: .leading, spacing: 12) {
            PanelHeading(text: "Accounts for \(profile.name)")
            ForEach(TrackService.offered) { service in
                let on = tracker.isOn(service, profile.id), waiting = tracker.linking?.service == service
                PanelRow(title: service.name,
                         note: waiting ? "Click to cancel" : tracker.word(service, profile.id) ?? (on ? "Click to disconnect" : "Click to connect your account"),
                         value: waiting ? "Waiting" : on ? "On" : "Off") {
                    if waiting { tracker.cancel() } else if on { leaving = service; asked = true } else { tracker.connect(service, profile.id) }
                }
                if waiting { invitation(service, tracker.linking?.code) }
            }
            Group {
                Text("Once connected, Thor sends the movie or episode you're playing, how far you are, and when you pause or stop. From 80 percent on it counts as watched. Live TV is never sent.")
                Text("Thor uses Trakt but is not endorsed or certified by Trakt.")
            }
            .font(.system(size: 22)).foregroundStyle(Theme.faint).padding(.horizontal, 34).padding(.top, 10)
        }
        .onDisappear { tracker.cancel() }
        .alert("Disconnect \(leaving?.name ?? "")?", isPresented: $asked) {
            Button("Disconnect", role: .destructive) { if let leaving { tracker.disconnect(leaving, profile.id) } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Thor stops adding what you watch. What is already in your profile there stays.")
        }
    }

    private func invitation(_ service: TrackService, _ code: TrackCode?) -> some View {
        HStack(spacing: 34) {
            ZStack {
                if let code, let picture = PhoneCode.draw(code.link) {
                    Image(uiImage: picture).interpolation(.none).resizable().aspectRatio(contentMode: .fit).padding(17)
                        .background(Color.white, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                        .accessibilityLabel("Code for connecting \(service.name)")
                } else { ProgressView() }
            }
            .frame(width: 240, height: 240)
            if let code {
                VStack(alignment: .leading, spacing: 10) {
                    Text(code.whole == nil ? "Scan this with your phone, then type" : "Scan this with your phone, and check that it says")
                        .font(.system(size: 24)).foregroundStyle(Theme.secondary)
                    Text(code.user).font(.system(size: 50, weight: .heavy, design: .monospaced)).lineLimit(1).minimumScaleFactor(0.6)
                    Text("Or go to \(code.page.replacingOccurrences(of: "https://", with: ""))").font(.system(size: 24)).foregroundStyle(Theme.secondary)
                }
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 14)
    }
}
