import SwiftUI

/// What Thor keeps on the Apple TV to load faster. All of it comes back by itself.
enum Kept: CaseIterable, Identifiable {
    case lists, guide, art
    var id: Self { self }

    var name: String {
        switch self {
        case .lists: return "Channel and movie lists"
        case .guide: return "TV guide"
        case .art: return "Logos and pictures"
        }
    }
    var note: String {
        switch self {
        case .lists: return "Why channels are there the moment Thor opens"
        case .guide: return "The guide from your provider, kept until the next update"
        case .art: return "So they appear without downloading again"
        }
    }

    private static var caches: URL { FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first ?? FileManager.default.temporaryDirectory }
    static let shelf = ListCache(folder: caches.appendingPathComponent("lists", isDirectory: true))
    static var pictures: URL { caches.appendingPathComponent("art", isDirectory: true) }
    private static var guides: [URL] {
        ((try? FileManager.default.contentsOfDirectory(at: caches, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.lastPathComponent.hasPrefix("guide-") && $0.pathExtension == "xml" }
    }

    /// In bytes.
    var size: Int64 {
        switch self {
        case .lists: return Self.shelf.size
        case .guide: return ListCache.size(of: Self.guides)
        case .art: return Int64(ArtLoader.shared.kept)
        }
    }

    func delete() {
        switch self {
        case .lists: Self.shelf.clear()
        case .guide: for file in Self.guides { try? FileManager.default.removeItem(at: file) }
        case .art: ArtLoader.shared.forget()
        }
    }

    static func text(_ bytes: Int64) -> String {
        bytes < 1000 ? "Empty" : ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }
}

/// Settings > Connections > Storage: how much there is of each, and a click to delete it.
struct StorageRows: View {
    @Environment(AppModel.self) private var model
    @State private var sizes: [Kept: Int64] = [:]
    @State private var busy = false

    var body: some View {
        PanelHeading(text: "Kept to load faster. Click to delete")
        ForEach(Kept.allCases) { one in
            PanelRow(title: one.name, note: one.note, value: sizes[one].map(Kept.text), icon: "trash") { delete([one]) }
        }
        PanelRow(title: "Delete all of it", note: "Favorites, profiles and settings stay. Thor fetches the rest again", value: Kept.text(sizes.values.reduce(0, +)), icon: "trash") {
            delete(Kept.allCases)
        }
        Text("What pause and rewind records is deleted by itself when you change the channel.")
            .font(.system(size: 22, weight: .medium))
            .foregroundStyle(Theme.faint)
            .padding(.horizontal, 34)
            .padding(.top, 14)
            .task { await measure() }
    }

    private func delete(_ what: [Kept]) {
        guard !busy else { return }
        busy = true
        Task {
            await model.delete(what)
            await measure()
            busy = false
        }
    }

    private func measure() async {
        sizes = await Task.detached { Dictionary(uniqueKeysWithValues: Kept.allCases.map { ($0, $0.size) }) }.value
    }
}
