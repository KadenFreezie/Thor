import SwiftUI

/// What a Jellyfin server found for a movie or episode, to pick from, as on the Apple TV. The player takes its place.
struct PhoneSources: View {
    let watching: PhoneWatching
    @Environment(PhoneModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var answer: JellyfinHome.Answer?
    @State private var face: JellyfinHome.Face?
    @State private var trouble: String?
    @State private var busy = true
    /// A sharpness, or who found it. Nil for everything.
    @State private var filter: String?
    /// How often the server was asked to look anew.
    @State private var looks = 0

    private var item: Playable { watching.item }
    private var sources: [JellyfinSource] { answer?.sources ?? [] }
    private var shown: [JellyfinSource] {
        guard let filter else { return sources }
        return sources.filter { $0.sharpness == filter || $0.finder == filter }
    }
    private var filters: [String] {
        var seen = Set<String>()
        let sharp = ["4K", "1080p", "720p"].filter { one in sources.contains { $0.sharpness == one } }
        let finders: [String] = sources.compactMap { $0.finder }.filter { seen.insert($0).inserted }
        return (sharp.count > 1 ? sharp : []) + (finders.count > 1 ? finders : [])
    }

    var body: some View {
        NavigationStack {
            ThorList {
                VStack(alignment: .leading, spacing: 4) {
                    Text(face?.name ?? item.title).font(.title3.bold())
                    if let line = item.subtitle { Text(line).font(.subheadline).foregroundStyle(.secondary) }
                }
                if answer == nil, trouble == nil {
                    HStack(spacing: 12) {
                        ProgressView()
                        Text("Looking for sources. This can take a moment.").foregroundStyle(.secondary)
                    }
                }
                ForEach(shown) { one in
                    Button { play(one) } label: {
                        HStack(alignment: .top) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(one.name).font(.headline)
                                if let about = one.about ?? (one.facts.isEmpty ? nil : one.facts), !about.isEmpty {
                                    Text(about).font(.caption).foregroundStyle(.secondary).lineLimit(8)
                                }
                            }
                            Spacer(minLength: 0)
                            if one.id == model.jelly.picked(item) { Image(systemName: "checkmark") }
                        }
                        .contentShape(Rectangle())
                    }
                    .foregroundStyle(.white)
                }
                if let trouble { Text(trouble).foregroundStyle(.secondary) } else if answer != nil, sources.isEmpty {
                    Text("Your Jellyfin server has nothing to play for this title.").foregroundStyle(.secondary)
                }
                ForEach(answer?.notes ?? [], id: \.self) { Text($0).font(.footnote).foregroundStyle(.secondary) }
            }
            .safeAreaInset(edge: .top) {
                if filters.count > 1 {
                    ScrollView(.horizontal) {
                        HStack {
                            chip("All", nil)
                            ForEach(filters, id: \.self) { chip($0, $0) }
                        }
                        .padding(.horizontal)
                    }
                    .scrollIndicators(.hidden)
                }
            }
            .navigationTitle("Choose a source")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close", systemImage: "xmark") { dismiss() } }
                ToolbarItem(placement: .primaryAction) { Button("Look Again", systemImage: "arrow.clockwise") { looks += 1 }.disabled(busy) }
            }
            .phoneWash()
        }
        .task { face = await model.jelly.face(item) }
        .task(id: looks) { await look(again: looks > 0) }
    }

    @ViewBuilder private func chip(_ name: String, _ one: String?) -> some View {
        if filter == one {
            Button(name) { filter = one }.buttonStyle(.glassProminent).tint(model.tint).foregroundStyle(model.onTint)
        } else {
            Button(name) { filter = one }.buttonStyle(.glass)
        }
    }

    private func look(again: Bool) async {
        busy = true
        do {
            let found = try await model.jelly.versions(of: item, again: again)
            guard !Task.isCancelled else { return }
            trouble = nil
            answer = found
            if let filter, !filters.contains(filter) { self.filter = nil }
        } catch {
            guard !Task.isCancelled else { return }
            trouble = error is CancellationError ? JellyfinError.unreachable.localizedDescription : error.localizedDescription
        }
        busy = false
    }

    private func play(_ source: JellyfinSource) {
        model.jelly.pick(source, of: item)
        var next = watching
        next.choosing = false
        next.picked = true
        model.watching = next
    }
}
