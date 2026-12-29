import Compression
import Foundation

/// Fetches guide files, keeps them on disk until the next update and reads them off the main thread.
enum GuideLoader {
    struct Result {
        var providers: [(mark: String?, file: GuideFile)] = []
        var extra: GuideFile?
        /// Something is missing or older than it should be.
        var stale = false
        /// A download failed and the guide from before is used.
        var failed = false
        /// When the oldest of them was downloaded.
        var date: Date?

        fileprivate mutating func note(_ one: Date) { date = date.map { min($0, one) } ?? one }
    }

    /// What Settings says about it.
    struct Terms: Sendable {
        let extra: String
        let span: GuideSpan
        let refresh: Refresh
        let opened: Date
    }

    enum Way {
        /// What is on disk, however old. Asks nobody.
        case kept
        case normal
        /// Everything anew.
        case fresh
    }

    static func load(_ sources: [(mark: String?, provider: any TVProvider)], _ terms: Terms, _ way: Way) async -> Result {
        var result = Result()
        // One after the other: reading a large guide takes a lot of memory for a moment.
        for source in sources {
            var files: [GuideFile] = []
            for url in await source.provider.guideFiles() { if let file = await read(url, terms, way, &result) { files.append(file) } }
            if let all = GuideFile.joined(files) { result.providers.append((source.mark, all)) }
        }
        if let url = URL(string: terms.extra), url.scheme != nil { result.extra = await read(url, terms, way, &result) }
        return result
    }

    private static func read(_ url: URL, _ terms: Terms, _ way: Way, _ result: inout Result) async -> GuideFile? {
        let files = FileManager.default
        guard let folder = files.urls(for: .cachesDirectory, in: .userDomainMask).first else { return nil }
        // Named by a hash, so the login in the address never ends up in a file name.
        let hash = url.absoluteString.utf8.reduce(UInt64(5381)) { $0 &* 33 &+ UInt64($1) }
        let file = folder.appendingPathComponent("guide-\(hash).xml")
        let changed = (try? files.attributesOfItem(atPath: file.path))?[.modificationDate] as? Date
        let old = terms.refresh.isDue(changed, opened: terms.opened)
        if old { result.stale = true }
        if way == .kept, changed == nil { return nil }
        if way == .fresh || way == .normal && old {
            // It takes the old one's place only once it has turned out to be a guide. Until then, and if it isn't one, the old one is better than none.
            let new = files.temporaryDirectory.appendingPathComponent("guide-\(UUID().uuidString)")
            defer { try? files.removeItem(at: new) }
            if (try? await XtreamClient.download(url, to: new, .shared)) != nil, (try? unpack(new)) != nil, let guide = parse(new, terms.span) {
                try? files.setAttributes([.modificationDate: Date()], ofItemAtPath: new.path)
                rename(new.path, file.path)
                result.note(Date())
                return guide
            }
            guard files.fileExists(atPath: file.path) else { return nil }
            result.failed = true
        }
        guard let guide = parse(file, terms.span) else {
            try? files.removeItem(at: file)
            result.stale = true
            return nil
        }
        if let changed { result.note(changed) }
        return guide
    }

    /// Nil when there is nothing in it for today.
    private static func parse(_ file: URL, _ span: GuideSpan) -> GuideFile? {
        let now = Date(), guide = try? GuideFile(contentsOf: file, window: span.window(now))
        // One that keeps the past could hold nothing but the past.
        return guide.flatMap { $0.channels.values.contains { ($0.last?.end ?? .distantPast) > now } ? $0 : nil }
    }

    /// Guide links often point at .xml.gz files. A piece at a time: some hold hundreds of megabytes, more than an app may have in memory.
    private static func unpack(_ file: URL) throws {
        guard let body = GuideFile.gzipBody(try Data(contentsOf: file, options: .mappedIfSafe)) else { return }
        let plain = file.appendingPathExtension("plain")
        defer { try? FileManager.default.removeItem(at: plain) }
        guard FileManager.default.createFile(atPath: plain.path, contents: nil) else { throw CocoaError(.fileWriteUnknown) }
        let out = try FileHandle(forWritingTo: plain)
        defer { try? out.close() }
        let filter = try OutputFilter(.decompress, using: .zlib) { part in if let part { try out.write(contentsOf: part) } }
        var at = body.startIndex
        while at < body.endIndex {
            let next = min(at + 1 << 18, body.endIndex)
            try autoreleasepool { try filter.write(body[at..<next]) }
            at = next
        }
        try filter.finalize()
        guard rename(plain.path, file.path) == 0 else { throw CocoaError(.fileWriteUnknown) }
    }
}
