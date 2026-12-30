import SwiftUI

/// Channels with what is on now and next.
struct PhoneLive: View {
    @Environment(PhoneModel.self) private var model
    /// Nil for favorites.
    @State private var group: String?
    @State private var chosen = false

    var body: some View {
        NavigationStack {
            let list = model.channels(in: group)
            List(list) { PhoneChannelRow(channel: $0, list: list) }
                .listStyle(.plain)
                .overlay {
                    if !model.loaded {
                        ProgressView()
                    } else if list.isEmpty {
                        ContentUnavailableView("No favorites yet", systemImage: "heart", description: Text("Tap the heart beside a channel."))
                    }
                }
                .safeAreaInset(edge: .top) { chips }
                .navigationTitle("Live TV")
                .refreshable { await model.load() }
                .onChange(of: model.loaded, initial: true) { _, loaded in
                    // Someone without favorites starts in the first group.
                    guard loaded, !chosen else { return }
                    chosen = true
                    if model.channels(in: nil).isEmpty { group = model.groups.first?.id }
                }
        }
    }

    private var chips: some View {
        HStack {
            chip("Favorites", nil)
            Menu {
                Picker("Group", selection: $group) {
                    ForEach(model.groups) { Text($0.name).tag(String?.some($0.id)) }
                }
            } label: {
                Label(model.groups.first { $0.id == group }?.name ?? "All groups", systemImage: "chevron.down").lineLimit(1)
            }
            .buttonStyle(.glass)
            Spacer()
        }
        .padding(.horizontal)
    }

    @ViewBuilder private func chip(_ name: String, _ id: String?) -> some View {
        if group == id {
            Button(name) { group = id }.buttonStyle(.glassProminent).foregroundStyle(.black)
        } else {
            Button(name) { group = id }.buttonStyle(.glass)
        }
    }
}

struct PhoneChannelRow: View {
    let channel: Playable
    let list: [Playable]
    @Environment(PhoneModel.self) private var model

    var body: some View {
        let on = model.guide(channel)
        HStack(spacing: 12) {
            Button { model.play(channel, in: list) } label: {
                HStack(spacing: 12) {
                    PhoneArt(address: channel.art)
                        .padding(5)
                        .frame(width: 66, height: 48)
                        .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
                    VStack(alignment: .leading, spacing: 3) {
                        Text(channel.title).font(.headline).lineLimit(1)
                        if let now = on.first {
                            Text(now.title).font(.subheadline).lineLimit(1)
                            PhoneBar(part: now.part)
                        }
                        if on.count > 1 {
                            Text("\(on[1].start.formatted(date: .omitted, time: .shortened)) · \(on[1].title)")
                                .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            Button { model.library.toggleFavourite(channel) } label: {
                Image(systemName: model.library.isFavourite(channel) ? "heart.fill" : "heart").frame(width: 30, height: 40)
            }
            .accessibilityLabel("Favorite")
        }
        .buttonStyle(.borderless)
        .foregroundStyle(.white)
        .task { await model.askGuide(channel) }
    }
}
