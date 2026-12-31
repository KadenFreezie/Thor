import Foundation

/// Subtitles from OpenSubtitles, with the viewer's own key: what to ask, and what the answer says.
enum SubtitleSearch {
    struct Found: Equatable, Identifiable, Sendable {
        let id: Int
        let name: String
        let downloads: Int
        let forDeaf: Bool
        /// What a Jellyfin server calls it, where the server's own plugin found it.
        var server: String? = nil
        var format = "srt"
    }

    /// What a Jellyfin server's subtitle plugin answers. The most fetched first.
    static func readServer(_ data: Data) -> [Found]? {
        struct One: Decodable { let Id: String?; let Name: String?; let Format: String?; let DownloadCount: Int?; let HearingImpaired: Bool? }
        guard let all = try? JSONDecoder().decode([One].self, from: data) else { return nil }
        return all.enumerated().compactMap { place, one -> Found? in
            guard let id = one.Id, !id.isEmpty else { return nil }
            // It becomes part of a file's name.
            let format = one.Format?.lowercased() ?? ""
            return Found(id: place, name: one.Name ?? "Subtitles", downloads: one.DownloadCount ?? 0, forDeaf: one.HearingImpaired == true,
                         server: id, format: ["srt", "ass", "ssa", "vtt"].contains(format) ? format : "srt")
        }
        .sorted { $0.downloads > $1.downloads }
    }

    static let languages = ["en", "es", "fr", "de", "it", "pt-br", "pt-pt", "nl", "pl", "sv", "no", "da", "fi", "ar", "he", "tr", "el", "hi", "ja", "ko", "ru", "zh-cn"]

    /// The one that goes with a language as Thor's Settings word it, such as "eng,en".
    static func language(_ codes: String?) -> String {
        let wanted = (codes ?? "en").split(separator: ",").map(String.init)
        return languages.first { one in wanted.contains { one == $0 || one.hasPrefix($0 + "-") } } ?? "en"
    }

    /// Their server wants the names in order and everything small, or it sends the asker elsewhere first.
    static func address(title: String, year: Int?, season: Int?, episode: Int?, tmdb: Int?, language: String) -> URL? {
        var query = ["languages": language]
        if let season, let episode {
            query["season_number"] = String(season)
            query["episode_number"] = String(episode)
            if let tmdb { query["parent_tmdb_id"] = String(tmdb) } else { query["query"] = title.lowercased() }
        } else if let tmdb {
            query["tmdb_id"] = String(tmdb)
        } else {
            query["query"] = title.lowercased()
            if let year { query["year"] = String(year) }
        }
        var parts = URLComponents(string: "https://api.opensubtitles.com/api/v1/subtitles")
        parts?.queryItems = query.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
        return parts?.url
    }

    /// The most fetched first.
    static func read(_ data: Data) -> [Found]? {
        struct Page: Decodable {
            struct File: Decodable { let file_id: Int; let file_name: String? }
            struct About: Decodable { let release: String?; let download_count: Int?; let hearing_impaired: Bool?; let files: [File]? }
            struct One: Decodable { let attributes: About }
            let data: [One]
        }
        guard let page = try? JSONDecoder().decode(Page.self, from: data) else { return nil }
        return page.data.compactMap { one -> Found? in
            let about = one.attributes
            // One in several parts would need them joined.
            guard let files = about.files, files.count == 1, let file = files.first else { return nil }
            let name = [about.release, file.file_name].compactMap { $0 }.first { !$0.isEmpty } ?? "Subtitles"
            return Found(id: file.file_id, name: name, downloads: about.download_count ?? 0, forDeaf: about.hearing_impaired == true)
        }
        .sorted { $0.downloads > $1.downloads }
    }
}
