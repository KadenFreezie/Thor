import Foundation

/// Lists from the provider, kept on disk so that the app starts with them instead of waiting for them.
struct ListCache: Sendable {
    let folder: URL

    private struct Sheet<T: Codable>: Codable { let saved: Date; let list: T }

    /// Named by a hash, since what a list is called holds the provider's address.
    private func file(_ name: String) -> URL {
        folder.appendingPathComponent(String(name.utf8.reduce(UInt64(14_695_981_039_346_656_037)) { ($0 ^ UInt64($1)) &* 1_099_511_628_211 }, radix: 36) + ".json")
    }

    func read<T: Codable>(_ name: String, as type: T.Type = T.self) -> (saved: Date, list: T)? {
        guard let data = try? Data(contentsOf: file(name)), let sheet = try? JSONDecoder().decode(Sheet<T>.self, from: data) else { return nil }
        return (sheet.saved, sheet.list)
    }

    func write<T: Codable>(_ list: T, _ name: String, at date: Date = Date()) {
        guard let data = try? JSONEncoder().encode(Sheet(saved: date, list: list)) else { return }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? data.write(to: file(name), options: .atomic)
    }

    func clear() { try? FileManager.default.removeItem(at: folder) }

    var size: Int64 { Self.size(of: (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []) }

    static func size(of files: [URL]) -> Int64 {
        files.reduce(0) { $0 + (((try? FileManager.default.attributesOfItem(atPath: $1.path))?[.size] as? NSNumber)?.int64Value ?? 0) }
    }
}
