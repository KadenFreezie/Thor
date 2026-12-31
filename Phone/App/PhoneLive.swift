import SwiftUI

/// Channels with what is on now and next.
struct PhoneLive: View {
    @Environment(PhoneModel.self) private var model
    /// Nil for favorites.
    @State private var group: String?
    @State private var chosen = false
    @Environment(\.horizontalSizeClass) private var size
    /// The guide or the list, as last picked. The guide is where there is room for it.
    @AppStorage("phoneLiveLook") private var look = ""
    private var grid: Bool { look.isEmpty ? size == .regular : look == "guide" }

    var body: some View {
        NavigationStack {
            let list = model.channels(in: group)
            Group {
                // An empty guide would show nothing but the times.
                if grid, !list.isEmpty {
                    VStack(spacing: 0) {
                        chips.padding(.vertical, 8)
                        PhoneGuide(list: list)
                    }
                } else {
                    List(list) { PhoneChannelRow(channel: $0, list: list) }
                        .listStyle(.plain)
                        .safeAreaInset(edge: .top) { chips.padding(.bottom, 8).background(.black) }
                }
            }
                .overlay {
                    if !model.loaded {
                        ShieldWait(height: 100)
                    } else if list.isEmpty {
                        ContentUnavailableView("No favorites yet", systemImage: "heart", description: Text("Tap the heart beside a channel."))
                    }
                }
                .navigationTitle("Live TV")
                .phoneWash()
                // The large title doesn't draw over a guide that scrolls both ways.
                .navigationBarTitleDisplayMode(grid && !list.isEmpty ? .inline : .large)
                .toolbarBackground(.black, for: .navigationBar)
                .toolbarBackgroundVisibility(grid && !list.isEmpty ? .visible : .automatic, for: .navigationBar)
                .refreshable { await model.load() }
                .onChange(of: model.loaded, initial: true) { _, loaded in
                    // Someone without favorites starts in the first group.
                    guard loaded, !chosen else { return }
                    chosen = true
                    if model.channels(in: nil).isEmpty { group = model.shownGroups.first?.id }
                }
        }
    }

    private var chips: some View {
        HStack {
            chip("Favorites", nil)
            Menu {
                Picker("Group", selection: $group) {
                    ForEach(model.shownGroups) { Text($0.name).tag(String?.some($0.id)) }
                }
            } label: {
                Label(model.shownGroups.first { $0.id == group }?.name ?? "All groups", systemImage: "chevron.down").lineLimit(1)
            }
            .buttonStyle(.glass)
            Spacer()
            Button(grid ? "List" : "Guide", systemImage: grid ? "list.bullet" : "calendar.day.timeline.left") { look = grid ? "list" : "guide" }
                .buttonStyle(.glass)
        }
        .padding(.horizontal)
    }

    @ViewBuilder private func chip(_ name: String, _ id: String?) -> some View {
        if group == id {
            Button(name) { group = id }.buttonStyle(.glassProminent).tint(model.tint).foregroundStyle(model.onTint)
        } else {
            Button(name) { group = id }.buttonStyle(.glass)
        }
    }
}

struct PhoneChannelRow: View {
    let channel: Playable
    let list: [Playable]
    @Environment(PhoneModel.self) private var model
    @State private var schedule = false
    @State private var renaming = false
    @State private var guides = false
    @State private var name = ""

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
                            Text("\(on[1].start.timeOfDay) · \(on[1].title)")
                                .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            Button { model.toggleFavourite(channel) } label: {
                Image(systemName: model.isFavourite(channel) ? "heart.fill" : "heart").frame(width: 30, height: 40)
                    .foregroundStyle(model.isFavourite(channel) ? model.tint : .white)
                    .contentTransition(.symbolEffect(.replace))
            }
            .sensoryFeedback(.selection, trigger: model.isFavourite(channel))
            .accessibilityLabel("Favorite")
        }
        .buttonStyle(.borderless)
        .foregroundStyle(.white)
        .task { await model.askGuide(channel) }
        .contextMenu {
            Button("Schedule", systemImage: "calendar") { schedule = true }
            Button("Watch Several", systemImage: "rectangle.split.2x2") { model.multi = PhoneWatching(item: channel, list: list) }
            Button("Rename", systemImage: "pencil") { name = channel.title; renaming = true }
            Button("Choose Guide", systemImage: "list.bullet.rectangle") { guides = true }
            if model.versions(of: channel).count > 1 {
                Button("Treat Copies as Separate Channels", systemImage: "square.on.square") { model.split(channel) }
            } else if model.library.splits.contains(channel.id) {
                Button("Fold Copies Together Again", systemImage: "square.stack") { model.unsplit(channel) }
            }
            Button("Hide Channel", systemImage: "eye.slash", role: .destructive) { model.library.setHidden(true, channel: channel) }
        }
        .alert("Rename channel", isPresented: $renaming) {
            TextField("Name", text: $name)
            Button("Save") { model.library.rename(channel: channel, to: name) }
            Button("Cancel", role: .cancel) {}
        }
        .sheet(isPresented: $guides) { PhoneGuideChoice(channel: channel).environment(model) }
        .sheet(isPresented: $schedule) { PhoneSchedule(channel: channel).environment(model).presentationDetents([.medium, .large]) }
    }
}
