import Foundation

/// Faces for a cast that came as names only, as providers send it. From Trakt by the title, and then from TVmaze by the person's name.
enum CastPhotos {
    /// The cast in Trakt's answer to "movies/…/people" or "shows/…/people".
    static func trakt(_ data: Data) -> [CastMember] {
        struct Person: Decodable {
            struct Images: Decodable { let headshot: [String]? }
            let name: String
            let images: Images?
        }
        struct One: Decodable { let character: String?; let characters: [String]?; let person: Person }
        struct Page: Decodable { let cast: LossyList<One>? }
        var seen = Set<String>()
        return (try? JSONDecoder().decode(Page.self, from: data))?.cast?.items.filter { seen.insert($0.person.name).inserted }.map { one in
            // Its addresses come without the "https://".
            let photo = one.person.images?.headshot?.first { !$0.isEmpty }.map { $0.hasPrefix("http") ? $0 : "https://" + $0 }
            let role = one.characters?.first ?? one.character
            return CastMember(name: one.person.name, role: role.flatMap { $0.isEmpty ? nil : $0 }, photo: photo)
        } ?? []
    }

    /// The same cast with the faces and parts that were found. Where nothing named anyone, the found cast itself.
    static func fill(_ cast: [CastMember], from found: [CastMember]) -> [CastMember] {
        guard !cast.isEmpty else { return Array(found.prefix(20)) }
        let known = Dictionary(found.map { (TitleWords.plain($0.name), $0) }, uniquingKeysWith: { first, _ in first })
        return cast.map { one in
            var out = one
            let match = known[TitleWords.plain(one.name)]
            out.photo = one.photo ?? match?.photo
            out.role = one.role ?? match?.role
            return out
        }
    }

    static func search(_ name: String) -> URL? { URL(string: "https://api.tvmaze.com/search/people?q=\(XtreamClient.escape(name))") }

    /// The picture of the one person with this very name. Two of them, and there is no telling which: a wrong face is worse than none.
    static func picture(_ data: Data, of name: String) -> String? {
        struct Picture: Decodable { let medium, original: String? }
        struct Person: Decodable { let name: String; let image: Picture? }
        struct One: Decodable { let person: Person }
        let wanted = TitleWords.plain(name)
        let same = (try? JSONDecoder().decode(LossyList<One>.self, from: data))?.items.filter { TitleWords.plain($0.person.name) == wanted } ?? []
        guard !wanted.isEmpty, same.count == 1 else { return nil }
        return same[0].person.image?.original ?? same[0].person.image?.medium
    }
}
