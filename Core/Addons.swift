import Foundation

// Add-ons that speak Stremio's protocol: a page about itself (manifest.json), then lists, titles, streams and subtitles,
// each at an address of its own. They are written by all sorts of people, so one odd field or row never loses the rest.

/// What an add-on answers for, and for which titles.
struct AddonResource: Equatable, Sendable {
    let name: String
    let types: [String]
    /// Empty for every number.
    let prefixes: [String]
}

struct AddonCatalog: Equatable, Sendable {
    struct Extra: Equatable, Sendable {
        let name: String
        var required = false
        var options: [String] = []
    }

    let type: String
    let id: String
    let name: String
    var extras: [Extra] = []

    func extra(_ name: String) -> Extra? { extras.first { $0.name == name } }
    var searches: Bool { extra("search") != nil }
    /// Gives more than its first hundred.
    var pages: Bool { extra("skip") != nil }
    /// A TV guide, asked day by day.
    var dated: Bool { extra("date") != nil }
    var genres: [String] { extra("genre")?.options ?? [] }

    /// What it wants to be told that Thor has no way to answer.
    var unanswered: [String] {
        extras.filter { $0.required && !["search", "date", "skip"].contains($0.name) && $0.options.isEmpty }.map(\.name)
    }
    /// Only found by searching.
    var onlySearches: Bool { extra("search")?.required == true }
    /// What must be picked before it shows anything, such as a genre or a year.
    var picks: [Extra] { extras.filter { $0.required && !$0.options.isEmpty && !["search", "date", "skip"].contains($0.name) } }
    /// Can stand as a row. Those that want something picked stand with their first choice.
    var isRow: Bool { !onlySearches && unanswered.isEmpty }
}

struct AddonManifest: Equatable, Sendable {
    let id: String
    let name: String
    let version: String?
    let about: String?
    let logo: String?
    let types: [String]
    let resources: [AddonResource]
    let catalogs: [AddonCatalog]
    /// Lists of other add-ons.
    let directories: [AddonCatalog]
    let configurable: Bool
    /// Gives nothing until it is set up on its own web page.
    let needsSetup: Bool
    let adult: Bool
    /// Says of itself that it hands out torrents.
    let torrents: Bool

    /// Nil when it isn't an add-on's page.
    static func read(_ data: Data) -> AddonManifest? {
        guard let page = AddonJSON.object(data), let id = page.string("id"), let name = page.string("name") else { return nil }
        let types = page.words("types")
        let prefixes = page.words("idPrefixes")
        var resources: [AddonResource] = []
        // Either just a name, which goes for everything the add-on has, or a name with types and numbers of its own.
        for entry in page.list("resources", of: ResourceRow.self) {
            resources.append(AddonResource(name: entry.name, types: entry.types ?? types, prefixes: entry.plain ? prefixes : entry.prefixes))
        }
        let catalogs = page.list("catalogs", of: CatalogRow.self).map(\.catalog)
        let directories = page.list("addonCatalogs", of: CatalogRow.self).map(\.catalog)
        // A page with neither is something else that happens to have a name.
        guard !resources.isEmpty || !catalogs.isEmpty || !directories.isEmpty else { return nil }
        let hints = page.object("behaviorHints")
        return AddonManifest(id: id, name: name, version: page.string("version"), about: page.string("description"), logo: page.string("logo"),
                             types: types, resources: resources, catalogs: unique(catalogs), directories: unique(directories),
                             configurable: hints?.truth("configurable") ?? false, needsSetup: hints?.truth("configurationRequired") ?? false,
                             adult: hints?.truth("adult") ?? false, torrents: hints?.truth("p2p") ?? false)
    }

    private static func unique(_ all: [AddonCatalog]) -> [AddonCatalog] {
        var seen = Set<String>()
        return all.filter { seen.insert($0.type + "|" + $0.id).inserted }
    }

    /// Whether it is worth asking about this title.
    func answers(_ resource: String, type: String, id: String) -> Bool {
        resources.contains { one in
            one.name == resource && (one.types.isEmpty || one.types.contains(type)) && (one.prefixes.isEmpty || one.prefixes.contains { id.hasPrefix($0) })
        }
    }

    func gives(_ resource: String) -> Bool { resources.contains { $0.name == resource } }

    /// "Lists, details, streams", for Settings.
    var offers: [String] {
        var out: [String] = []
        if !catalogs.isEmpty { out.append(catalogs.count == 1 ? "1 list" : "\(catalogs.count) lists") }
        if catalogs.contains(where: \.searches) { out.append("search") }
        if gives("meta") { out.append("details") }
        if gives("stream") { out.append("streams") }
        if gives("subtitles") { out.append("subtitles") }
        if !directories.isEmpty { out.append("other add-ons") }
        return out
    }

    private struct ResourceRow: Decodable {
        let name: String
        let types: [String]?
        let prefixes: [String]
        let plain: Bool

        init(from decoder: Decoder) throws {
            if let word = try? decoder.singleValueContainer().decode(String.self) {
                (name, types, prefixes, plain) = (word, nil, [], true)
                return
            }
            let c = try decoder.container(keyedBy: AnyKey.self)
            guard let word = c.string("name") else { throw AddonJSON.Skip() }
            name = word
            types = c.contains(AnyKey("types")) ? c.words("types") : nil
            prefixes = c.words("idPrefixes")
            plain = false
        }
    }

    private struct CatalogRow: Decodable {
        let catalog: AddonCatalog

        private struct ExtraRow: Decodable {
            let extra: AddonCatalog.Extra
            init(from decoder: Decoder) throws {
                let c = try decoder.container(keyedBy: AnyKey.self)
                guard let name = c.string("name") else { throw AddonJSON.Skip() }
                extra = .init(name: name, required: c.truth("isRequired") ?? false, options: c.words("options"))
            }
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: AnyKey.self)
            guard let type = c.string("type"), let id = c.string("id") else { throw AddonJSON.Skip() }
            var extras = c.list("extra", of: ExtraRow.self).map(\.extra)
            // The older way of saying the same.
            if extras.isEmpty {
                let required = c.words("extraRequired")
                var names = c.words("extraSupported")
                names += required.filter { !names.contains($0) }
                extras = names.map { .init(name: $0, required: required.contains($0)) }
            }
            let genres = c.words("genres")
            if !genres.isEmpty {
                if let place = extras.firstIndex(where: { $0.name == "genre" }) {
                    if extras[place].options.isEmpty { extras[place].options = genres }
                } else {
                    extras.append(.init(name: "genre", options: genres))
                }
            }
            catalog = AddonCatalog(type: type, id: id, name: c.string("name") ?? id, extras: extras)
        }
    }
}

/// Where things are asked for. An add-on's address is its manifest's, without the file's name. It can hold keys.
enum AddonAddress {
    /// What was typed or pasted. `stremio://` links and the setup page's address work too.
    static func clean(_ typed: String) -> String? { ListLink.clean(typed) }

    static func manifest(_ address: String) -> URL? { URL(string: address + "/manifest.json") }
    static func setup(_ address: String) -> URL? { URL(string: address + "/configure") }

    /// `address/resource/type/id.json`, or with `.../id/search=x&skip=100.json`.
    static func page(_ address: String, _ resource: String, type: String, id: String, extra: [(String, String)] = []) -> URL? {
        var parts = [resource, part(type), part(id)]
        if !extra.isEmpty { parts.append(extra.map { "\(value($0.0))=\(value($0.1))" }.joined(separator: "&")) }
        return URL(string: "\(address)/\(parts.joined(separator: "/")).json")
    }

    /// As a web page writes one piece of an address. A colon stays, as in an episode's number.
    private static func part(_ text: String) -> String { encoded(text, keeping: ":") }
    private static func value(_ text: String) -> String { encoded(text, keeping: "") }
    private static func encoded(_ text: String, keeping: String) -> String {
        let plain = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_.!~*'()" + keeping)
        return text.addingPercentEncoding(withAllowedCharacters: plain) ?? text
    }
}

/// An episode of a show, a video of a channel or a programme of a station.
struct AddonVideo: Equatable, Sendable {
    let id: String
    let title: String
    let season: Int?
    let episode: Int?
    let released: String?
    let art: String?
    let plot: String?
    /// Some add-ons name the streams right here. Then nobody else is asked.
    let streams: [AddonStream]
}

/// A title, from a list (with little in it) or from its own page (with all there is).
struct AddonTitle: Equatable, Sendable {
    let id: String
    let type: String
    let name: String
    let poster: String?
    /// "poster", "square" or "landscape".
    let shape: String
    let backdrop: String?
    let logo: String?
    let plot: String?
    /// "2010" or "2010-2013".
    let years: String?
    let rating: String?
    let runtime: String?
    let genres: [String]
    let cast: [String]
    let directors: [String]
    let imdb: String?
    /// At YouTube.
    let trailer: String?
    let videos: [AddonVideo]
    /// For a title that is one video under another number.
    let mainVideo: String?

    var year: Int? { years.flatMap { Int($0.prefix(4)) } }
}

/// The answers to what was asked.
enum AddonPage {
    /// A list. Anything without a number or a name is left out, and so are doubles.
    static func titles(_ data: Data, type: String) -> [AddonTitle] {
        guard let page = AddonJSON.object(data) else { return [] }
        var seen = Set<String>()
        var rows = page.list("metas", of: TitleRow.self)
        // A guide's answer for a day goes by another name.
        if rows.isEmpty { rows = page.list("metasDetailed", of: TitleRow.self) }
        return rows.compactMap { $0.title(type) }.filter { seen.insert($0.id).inserted }
    }

    static func title(_ data: Data, type: String) -> AddonTitle? {
        guard let row = (AddonJSON.object(data)?.value("meta", as: TitleRow.self)) else { return nil }
        return row.title(type)
    }

    /// Other add-ons that a directory names, each with its address.
    static func addons(_ data: Data) -> [(address: String, manifest: AddonManifest)] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let all = root["addons"] as? [Any] else { return [] }
        return all.compactMap { entry in
            guard let entry = entry as? [String: Any], let url = entry["transportUrl"] as? String, let address = AddonAddress.clean(url),
                  let page = entry["manifest"], JSONSerialization.isValidJSONObject(page),
                  let raw = try? JSONSerialization.data(withJSONObject: page), let manifest = AddonManifest.read(raw) else { return nil }
            return (address, manifest)
        }
    }

    private struct VideoRow: Decodable {
        let video: AddonVideo
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: AnyKey.self)
            guard let id = c.string("id") else { throw AddonJSON.Skip() }
            let episode = c.int("episode", "number")
            video = AddonVideo(id: id, title: c.string("title", "name") ?? episode.map { "Episode \($0)" } ?? id,
                               season: c.int("season"), episode: episode, released: c.string("released", "firstAired"),
                               art: c.string("thumbnail"), plot: c.string("overview", "description"), streams: AddonStream.rows(c, "streams"))
        }
    }

    private struct LinkRow: Decodable {
        let name: String
        let category: String
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: AnyKey.self)
            guard let name = c.string("name"), let category = c.string("category") else { throw AddonJSON.Skip() }
            (self.name, self.category) = (name, category.lowercased())
        }
    }

    private struct TrailerRow: Decodable {
        let id: String
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: AnyKey.self)
            guard let id = c.string("source", "ytId") else { throw AddonJSON.Skip() }
            self.id = id
        }
    }

    private struct TitleRow: Decodable {
        let c: KeyedDecodingContainer<AnyKey>
        init(from decoder: Decoder) throws { c = try decoder.container(keyedBy: AnyKey.self) }

        func title(_ asked: String) -> AddonTitle? {
            guard let id = c.string("id"), let name = c.string("name") else { return nil }
            let links = c.list("links", of: LinkRow.self)
            func linked(_ categories: String...) -> [String] { links.filter { categories.contains($0.category) }.map(\.name) }
            let genres = c.words("genres").isEmpty ? c.words("genre") : c.words("genres")
            let cast = c.words("cast")
            let directors = c.words("director")
            let number = c.string("imdb_id", "imdbId") ?? id
            return AddonTitle(id: id, type: c.string("type") ?? asked, name: name, poster: c.string("poster"),
                              shape: c.string("posterShape") ?? "poster", backdrop: c.string("background"), logo: c.string("logo"),
                              plot: c.string("description"), years: c.string("releaseInfo", "year"), rating: c.string("imdbRating"),
                              runtime: c.string("runtime"), genres: genres.isEmpty ? linked("genres", "genre") : genres,
                              cast: cast.isEmpty ? linked("cast", "actor") : cast,
                              directors: directors.isEmpty ? linked("directors", "director") : directors,
                              imdb: number.hasPrefix("tt") ? number : nil,
                              trailer: c.list("trailers", of: TrailerRow.self).first?.id,
                              videos: c.list("videos", of: VideoRow.self).map(\.video),
                              mainVideo: c.object("behaviorHints")?.string("defaultVideoId"))
        }
    }
}

/// An add-on that was added. Its page is kept as it came, so a later Thor can read more of it.
struct InstalledAddon: Codable, Equatable, Sendable, Identifiable {
    /// Holds keys of the viewer's: keychain only, never in backups or the log.
    let address: String
    var page: Data
    var on = true
    /// Gives nothing of the address away.
    var id: String { String(Backup.fingerprint(address).suffix(10)) }
    var manifest: AddonManifest? { AddonManifest.read(page) }
}

extension [InstalledAddon] {
    /// The same address again takes the old one's place. The same add-on set up differently stands beside it.
    mutating func add(_ one: InstalledAddon) {
        if let place = firstIndex(where: { $0.address == one.address }) { self[place] = one } else { append(one) }
    }

    mutating func move(_ id: String, by step: Int) {
        guard let from = firstIndex(where: { $0.id == id }), indices.contains(from + step) else { return }
        swapAt(from, from + step)
    }
}

/// Reading JSON that may be anything.
enum AddonJSON {
    struct Skip: Error {}

    private struct Root: Decodable {
        let c: KeyedDecodingContainer<AnyKey>
        init(from decoder: Decoder) throws { c = try decoder.container(keyedBy: AnyKey.self) }
    }

    static func object(_ data: Data) -> KeyedDecodingContainer<AnyKey>? { (try? JSONDecoder().decode(Root.self, from: data))?.c }
}

extension KeyedDecodingContainer where Key == AnyKey {
    /// A list of words, also where only one word stands.
    func words(_ name: String) -> [String] {
        let key = AnyKey(name)
        if let list = try? decode(LossyList<String>.self, forKey: key), !list.items.isEmpty { return list.items.filter { !$0.isEmpty } }
        if let one = try? decode(String.self, forKey: key), !one.isEmpty { return [one] }
        return []
    }

    /// Yes or no, also where it is written as a word.
    func truth(_ name: String) -> Bool? {
        if let yes = try? decode(Bool.self, forKey: AnyKey(name)) { return yes }
        return string(name).map { ["true", "1", "on", "yes"].contains($0.lowercased()) }
    }

    func list<Row: Decodable>(_ name: String, of: Row.Type) -> [Row] {
        (try? decode(LossyList<Row>.self, forKey: AnyKey(name)))?.items ?? []
    }

    func value<One: Decodable>(_ name: String, as: One.Type) -> One? { try? decode(One.self, forKey: AnyKey(name)) }
}
