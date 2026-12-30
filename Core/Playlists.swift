import Foundation

/// Several TV logins used as one.
///
/// Providers number their channels and categories as they please, so two logins can both have a channel 7.
/// What comes from the main playlist keeps its number as it is. Everything from another one carries that playlist's mark.
enum Playlist {
    /// Short, and gives nothing about the login away: "~1a2b3c4d".
    static func mark(_ account: Account) -> String { "~" + String(Backup.fingerprint(account.id).suffix(8)) }

    /// A category number together with its playlist: "~1a2b3c4d/12".
    static func wrap(_ id: String, _ mark: String?) -> String { mark.map { "\($0)/\(id)" } ?? id }

    static func split(_ id: String) -> (mark: String?, id: String) {
        guard id.hasPrefix("~"), let cut = id.firstIndex(of: "/") else { return (nil, id) }
        return (String(id[..<cut]), String(id[id.index(after: cut)...]))
    }

    /// The main playlist's categories, then the others'. A name that is already taken says whose it is.
    static func merge(_ parts: [(mark: String?, name: String, list: [Category])]) -> [Category] {
        var taken = Set<String>()
        return parts.flatMap { part -> [Category] in
            let named = part.list.map { category -> Category in
                let twice = part.mark != nil && taken.contains(category.name.lowercased())
                return Category(id: wrap(category.id, part.mark), name: twice ? "\(category.name) · \(part.name)" : category.name)
            }
            taken.formUnion(part.list.map { $0.name.lowercased() })
            return named
        }
    }
}

extension Playable {
    /// The same thing as it is known when it comes from another playlist.
    func from(_ mark: String?) -> Playable {
        var copy = self
        copy.source = mark
        copy.group = group.map { Playlist.wrap(Playlist.split($0).id, mark) }
        copy.also = also?.map { Playlist.wrap(Playlist.split($0).id, mark) }
        return copy
    }
}

extension Series {
    func from(_ mark: String?) -> Series {
        var copy = Series(id: id, title: title, art: art, plot: plot, rating: rating, group: group.map { Playlist.wrap(Playlist.split($0).id, mark) }, source: mark)
        copy.genre = genre
        copy.year = year
        copy.added = added
        copy.remote = remote
        return copy
    }
}

extension GuideFile {
    /// Several guides as one. The first that knows a channel is believed.
    static func joined(_ files: [GuideFile]) -> GuideFile? {
        guard var all = files.first else { return nil }
        for file in files.dropFirst() { all.fill(from: file) }
        return all
    }
}
