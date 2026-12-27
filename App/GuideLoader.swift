import Foundation

/// Fetches guide files, keeps them on disk for eight hours and reads them off the main thread.
enum GuideLoader {
    struct Result {
        var providers: [(mark: String?, file: GuideFile)] = []
        var extra: GuideFile?
        /// Something is missing or older than it should be.
        var stale = false
    }

    enum Way {
        /// What is on disk, however old. Asks nobody.
        case kept
        case normal
        /// Everything anew.
        case fresh
    }

    static func load(_ sources: [(mark: String?, provider: any TVProvider)], extra: String, _ way: Way) async -> Result {
        var result = Result()
        // One after the other: reading a large guide takes a lot of memory for a moment.
        for source in sources {
            var files: [GuideFile] = []
            for url in await source.provider.guideFiles() { if let file = await read(url, way, &result.stale) { files.append(file) } }
            if let all = GuideFile.joined(files) { result.providers.append((source.mark, all)) }
        }
        if let url = URL(string: extra), url.scheme != nil { result.extra = await read(url, way, &result.stale) }
        return result
    }

    private static func read(_ url: URL, _ way: Way, _ stale: inout Bool) async -> GuideFile? {
        let files = FileManager.default
        guard let folder = files.urls(for: .cachesDirectory, in: .userDomainMask).first else { return nil }
        // Named by a hash, so the login in the address never ends up in a file name.
        let hash = url.absoluteString.utf8.reduce(UInt64(5381)) { $0 &* 33 &+ UInt64($1) }
        let file = folder.appendingPathComponent("guide-\(hash).xml")
        let changed = (try? files.attributesOfItem(atPath: file.path))?[.modificationDate] as? Date
        let old = changed.map { Date().timeIntervalSince($0) > 8 * 3600 } ?? true
        if old { stale = true }
        if way == .kept, changed == nil { return nil }
        if way == .fresh || way == .normal && old {
            do {
                try await XtreamClient.download(url, to: file, .shared)
                try unpack(file)
                try files.setAttributes([.modificationDate: Date()], ofItemAtPath: file.path)
            } catch {
                // An older guide is better than none.
                guard files.fileExists(atPath: file.path) else { return nil }
            }
        }
        let now = Date()
        let guide = try? GuideFile(contentsOf: file, window: now.addingTimeInterval(-2 * 3600)...now.addingTimeInterval(32 * 3600))
        guard let guide, !guide.channels.isEmpty else {
            try? files.removeItem(at: file)
            stale = true
            return nil
        }
        return guide
    }

    /// Guide links often point at .xml.gz files.
    private static func unpack(_ file: URL) throws {
        let data = try Data(contentsOf: file, options: .mappedIfSafe)
        guard let body = GuideFile.gzipBody(data) else { return }
        let plain = try (body as NSData).decompressed(using: .zlib) as Data
        try plain.write(to: file)
    }
}
