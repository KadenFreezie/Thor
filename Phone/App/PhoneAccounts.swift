import SwiftUI

/// Trakt and Simkl: Thor shows a code, and the service's own page takes it.
struct PhoneTracking: View {
    let model: PhoneModel
    @Environment(\.openURL) private var open

    var body: some View {
        let tracker = model.tracker, profile = model.household.activeID
        ThorList {
            ForEach(TrackService.offered, id: \.self) { service in
                Section(service.name) {
                    if tracker.isOn(service, profile) {
                        LabeledContent("Connected", value: tracker.word(service, profile) ?? "")
                        Button("Disconnect", role: .destructive) { tracker.disconnect(service, profile) }
                    } else if let linking = tracker.linking, linking.service == service {
                        if let code = linking.code {
                            LabeledContent("Code", value: code.user).font(.title3.monospaced()).textSelection(.enabled)
                            Button("Open \(service.name)") { if let page = URL(string: code.whole ?? code.page) { open(page) } }
                        } else {
                            ShieldWait(height: 60).frame(maxWidth: .infinity)
                        }
                        Button("Cancel") { tracker.cancel() }
                    } else {
                        Button("Connect") { tracker.connect(service, profile) }
                        if let word = tracker.word(service, profile) { Text(word).foregroundStyle(.secondary) }
                    }
                }
            }
        }
        .navigationTitle("Trakt and Simkl")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// What the viewer has hidden, for bringing it back.
struct PhoneHidden: View {
    let model: PhoneModel

    var body: some View {
        ThorList {
            Section("Channels") {
                ForEach(model.library.hiddenChannels) { channel in
                    Button { model.library.setHidden(false, channel: channel) } label: { LabeledContent(channel.title, value: "Show") }
                }
            }
            Section("Groups") {
                ForEach(model.groups.filter { model.library.isHidden(.live, group: $0.id) }) { group in
                    Button { model.library.setHidden(false, .live, groups: [group.id]) } label: { LabeledContent(model.library.name(.live, group).name, value: "Show") }
                }
            }
        }
        .foregroundStyle(.white)
        .navigationTitle("Hidden")
        .navigationBarTitleDisplayMode(.inline)
    }
}
