import SwiftUI

/// Recordings, on a page of their own: what is being recorded, what is still to come, and what there is to watch.
struct RecordingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.pageInset) private var inset
    /// The one somebody clicked that can't simply be played.
    @State private var asked: Recording?

    var body: some View {
        let all = model.recordings
        ZStack {
            Theme.canvas.ignoresSafeArea()
            if all.list.isEmpty {
                Notice(icon: "record.circle", title: "No recordings yet",
                       message: "Hold the click on a show in the guide and choose Record, or open Options while you watch.",
                       button: "Open the guide") { model.page = .live }
                    .padding(.leading, inset - Theme.edge)
                    .besideMenu()
            } else {
                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 50) {
                        PageHeader(title: "Recordings") {
                            Text("\(Kept.text(Recordings.free)) free").font(.system(size: 25, weight: .medium)).foregroundStyle(Theme.secondary)
                        }
                        .entrance(0)
                        section("Recording now", all.running) { "Until \(AppModel.moment($0.until)) · \($0.channel.title)" }.entrance(1)
                        section("Coming up", all.planned) { "\(AppModel.moment($0.start)) · \($0.channel.title)" }.entrance(2)
                        if !all.finished.isEmpty {
                            grid("Recorded") {
                                ForEach(all.finished) { one in
                                    if one.state == .done { RecordedCard(one: one) } else { card(one, "Failed · \(one.channel.title)") }
                                }
                            }
                            .entrance(4)
                        }
                    }
                    .padding(.leading, inset)
                    .padding(.trailing, Theme.edge)
                    .padding(.vertical, 60)
                }
                .ignoresSafeArea()
                .besideMenu()
            }
        }
        .alert(asked?.title ?? "", isPresented: Binding(get: { asked != nil }, set: { if !$0 { asked = nil } }), presenting: asked) { one in
            answers(one)
        } message: { one in
            Text(words(one))
        }
    }

    @ViewBuilder private func answers(_ one: Recording) -> some View {
        switch one.state {
        case .running:
            Button("Watch") {
                Task {
                    // The question has to be gone before the player can open.
                    try? await Task.sleep(for: .seconds(0.6))
                    model.play(one.channel)
                }
            }
            Button("Stop recording", role: .destructive) { model.rearrange(); model.recordings.stop(one.id) }
            Button("Keep recording", role: .cancel) {}
        case .planned:
            Button("Don't record", role: .destructive) { model.rearrange(); model.recordings.stop(one.id) }
            Button("Keep it", role: .cancel) {}
        case .done, .failed:
            Button("Remove", role: .destructive) { model.rearrange(); model.recordings.delete(one.id) }
            Button("Cancel", role: .cancel) {}
        }
    }

    private func words(_ one: Recording) -> String {
        switch one.state {
        case .running: return "Recording from \(one.channel.title) until \(AppModel.moment(one.until)). If you stop it, what there is so far is kept."
        case .planned: return "\(one.channel.title), \(AppModel.moment(one.start)). Thor has to be open at that time."
        case .done, .failed: return one.why ?? "It didn't work."
        }
    }

    @ViewBuilder private func section(_ name: String, _ list: [Recording], _ note: @escaping (Recording) -> String) -> some View {
        if !list.isEmpty { grid(name) { ForEach(list) { card($0, note($0)) } } }
    }

    private func grid<Content: View>(_ name: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 24) {
            Text(name).font(.system(size: 32, weight: .bold)).foregroundStyle(.white.opacity(0.85))
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(ChannelCard.width), spacing: 45, alignment: .top), count: 5), alignment: .leading, spacing: 50) { content() }
        }
        .focusSection()
    }

    private func card(_ one: Recording, _ note: String) -> some View {
        Button { asked = one } label: {
            ChannelCard(item: one.channel, programme: one.programme, note: note)
                .overlay(alignment: .topLeading) { if one.state == .running { RecordingBadge().padding(12) } }
        }
        .buttonStyle(CardStyle())
        .passing()
    }
}

/// Something that was recorded, on Home and on the page above. A click plays it from where it was left.
struct RecordedCard: View {
    let one: Recording
    @Environment(AppModel.self) private var model

    var body: some View {
        Button { model.play(one.playable) } label: {
            ChannelCard(item: one.channel, programme: one.programme, note: "\(day) · \(one.channel.title)")
                .modifier(Lights(title: nil, poster: nil))
        }
        .buttonStyle(CardStyle())
        .contextMenu {
            Button("Start from the beginning") { model.play(one.playable, fromStart: true) }
            Button("Delete", role: .destructive) { model.rearrange(); model.recordings.delete(one.id) }
        }
        .passing()
    }

    private var day: String {
        if Calendar.current.isDateInToday(one.start) { return "Today" }
        if Calendar.current.isDateInYesterday(one.start) { return "Yesterday" }
        return one.start.formatted(.dateTime.month(.abbreviated).day())
    }
}
