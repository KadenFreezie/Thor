import SwiftUI

/// What is coming on a channel, with a bell to be reminded, and what was on, to watch again.
struct PhoneSchedule: View {
    let channel: Playable
    @Environment(PhoneModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var past: [Programme] = []

    var body: some View {
        NavigationStack {
            let coming = model.guide(channel, count: 30)
            ThorList {
                Section {
                    ForEach(coming) { programme in
                        HStack {
                            row(programme)
                            Spacer()
                            if programme.start > Date() {
                                let reminder = Reminder(programme, on: channel)
                                let on = model.library.reminds(reminder.id)
                                Button { model.library.toggle(reminder) } label: {
                                    Image(systemName: on ? "bell.fill" : "bell").contentTransition(.symbolEffect(.replace))
                                }
                                .buttonStyle(.borderless)
                                .sensoryFeedback(.selection, trigger: on)
                                .accessibilityLabel("Remind me")
                            } else if CatchUp.reaches(channel, programme.start) {
                                Button { watch(programme) } label: { Image(systemName: "arrow.counterclockwise") }
                                    .buttonStyle(.borderless)
                                    .accessibilityLabel("Play from the start")
                            }
                        }
                    }
                }
                if !past.isEmpty {
                    Section("Watch again") {
                        ForEach(past.prefix(60)) { programme in
                            Button { watch(programme) } label: { row(programme) }.foregroundStyle(.white)
                        }
                    }
                }
            }
            .overlay { if coming.isEmpty, past.isEmpty { ContentUnavailableView("No guide for this channel", systemImage: "calendar") } }
            .navigationTitle(channel.title)
            .navigationBarTitleDisplayMode(.inline)
        }
        .task {
            await model.askGuide(channel)
            past = await model.pastShows(channel)
        }
    }

    private func row(_ programme: Programme) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(programme.start.formatted(.dateTime.weekday().hour().minute())).font(.caption).foregroundStyle(.secondary)
            Text(programme.title).font(.headline)
            if let summary = programme.summary { Text(summary).font(.subheadline).foregroundStyle(.secondary).lineLimit(3) }
        }
    }

    private func watch(_ programme: Programme) {
        dismiss()
        // The player can't come up while this sheet is still going.
        let show = CatchUp.show(programme, on: channel), model = model
        Task {
            try? await Task.sleep(for: .milliseconds(600))
            model.play(show, fromStart: true)
        }
    }
}
