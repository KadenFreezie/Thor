import SwiftUI

/// Recorded, recording and still to come. As on the Apple TV, it only runs while Thor is on screen.
struct PhoneRecordings: View {
    @Environment(PhoneModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let recordings = model.recordings
        List {
            section("Recording now", recordings.running)
            section("Planned", recordings.planned)
            section("Recorded", recordings.finished)
        }
        .overlay {
            if recordings.list.isEmpty {
                ContentUnavailableView("Nothing recorded yet", systemImage: "record.circle",
                                       description: Text("Hold a channel, or open its schedule. Recordings only run while Thor is open."))
            }
        }
        .navigationTitle("Recordings")
    }

    @ViewBuilder private func section(_ name: String, _ list: [Recording]) -> some View {
        if !list.isEmpty {
            Section(name) {
                ForEach(list) { one in
                    Button {
                        guard one.state == .done || one.state == .running else { return }
                        // Settings has to close before the player can open over the page.
                        dismiss()
                        Task {
                            try? await Task.sleep(for: .seconds(0.6))
                            model.play(one.state == .done ? one.playable : one.channel)
                        }
                    } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(one.title).font(.headline)
                            Text("\(one.channel.title) · \(one.start.formatted(.dateTime.weekday().hour().minute()))").font(.caption).foregroundStyle(.secondary)
                            if let why = one.why { Text(why).font(.caption).foregroundStyle(.secondary) }
                        }
                    }
                    .foregroundStyle(.white)
                    .swipeActions {
                        if one.state == .running || one.state == .planned {
                            Button("Stop", systemImage: "stop.fill") { model.recordings.stop(one.id) }
                        }
                        Button("Delete", systemImage: "trash", role: .destructive) { model.recordings.delete(one.id) }
                    }
                }
            }
        }
    }
}

/// Record what is on now, or stop it.
struct RecordButton: View {
    let channel: Playable
    @Environment(PhoneModel.self) private var model

    var body: some View {
        if let one = model.recordings.running(on: channel) {
            Button("Stop Recording", systemImage: "stop.circle") { model.recordings.stop(one.id) }
        } else {
            Button("Record", systemImage: "record.circle") { model.recordings.record(channel, model.guide(channel).first, model) }
        }
    }
}
