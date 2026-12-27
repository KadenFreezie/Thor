import Foundation

/// What the project's releases on GitHub say about newer versions than the one that is running.
struct NewVersion: Equatable {
    /// "3.3.34"
    let name: String
    /// What changed since the running version, latest first.
    let notes: [String]

    /// Compares "3.3.9" and "3.3.10" by their numbers.
    static func isNewer(_ a: String, than b: String) -> Bool {
        let x = numbers(a), y = numbers(b)
        for i in 0..<max(x.count, y.count) {
            let p = i < x.count ? x[i] : 0, q = i < y.count ? y[i] : 0
            if p != q { return p > q }
        }
        return false
    }

    private static func numbers(_ text: String) -> [Int] { text.drop { $0 == "v" }.split(separator: ".").map { Int($0) ?? 0 } }

    /// Reads GitHub's list of releases. Nil when nothing in it is newer. Only a dev version hears of newer dev versions.
    static func parse(_ data: Data, running: String) -> NewVersion? {
        let all = releases(data), dev = all.first { $0.version.name == running }?.dev ?? false
        let newer = all.filter { dev || !$0.dev }.map(\.version).filter { isNewer($0.name, than: running) }.sorted { isNewer($0.name, than: $1.name) }
        return newer.first.map { NewVersion(name: $0.name, notes: newer.flatMap(\.notes)) }
    }

    /// What changed in the running version itself.
    static func notes(_ data: Data, for running: String) -> [String] { releases(data).first { $0.version.name == running }?.version.notes ?? [] }

    /// Versions from the dev branch are pre-releases on GitHub.
    private static func releases(_ data: Data) -> [(version: NewVersion, dev: Bool)] {
        struct Release: Decodable { let tag_name: String; let body: String?; let prerelease: Bool; let draft: Bool }
        let all = (try? JSONDecoder().decode(LossyList<Release>.self, from: data))?.items ?? []
        return all.filter { !$0.draft && $0.tag_name.hasPrefix("v") }.map { one in
            // Only the lines of the list. The rest is for people reading it on GitHub.
            let lines = (one.body ?? "").split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
            let notes = lines.filter { $0.hasPrefix("- ") }.map { String($0.dropFirst(2)) }
            return (NewVersion(name: String(one.tag_name.dropFirst()), notes: notes), one.prerelease)
        }
    }
}
