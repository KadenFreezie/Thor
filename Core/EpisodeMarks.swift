import Foundation

/// What happens to the start of an episode that everyone has seen before.
enum SkipIntros: String, Codable, CaseIterable {
    case off, button, automatic
    var name: String { self == .off ? "Off" : self == .button ? "Show a button" : "Automatically" }
    var note: String {
        switch self {
        case .off: return "Episodes play from start to end"
        case .button: return "Click it to jump over the intro or recap"
        case .automatic: return "Jumps over them by itself"
        }
    }
}

/// Where an episode's intro, recap and credits are, in seconds. From TheIntroDB, or from chapters in the file.
struct EpisodeMarks: Equatable {
    enum Kind: String, Equatable { case intro, recap, credits }
    struct Part: Equatable {
        let kind: Kind
        let start: Int
        /// Nil when it lasts to the end.
        let end: Int?
    }

    /// What the viewer is offered at some moment.
    enum Offer: Equatable {
        case skip(Kind, to: Int)
        /// `early` when the credits are known to be running, so that going on by itself cuts nothing off.
        case next(early: Bool)
        /// A version that asks less of a connection that keeps stopping.
        case lighter(String)
    }

    var parts: [Part] = []

    /// How long the next episode is announced before it starts by itself.
    static let wait = 12

    func offer(at now: Int, duration: Int, hasNext: Bool) -> Offer? {
        guard duration > 0 else { return nil }
        for part in parts where part.kind != .credits {
            // One that is about to end isn't worth a button, and a wrong one must not lead out of the episode.
            if let end = part.end, end - part.start >= 5, end < duration * 3 / 4, now >= part.start, now < end - 2 { return .skip(part.kind, to: end) }
        }
        for part in parts where part.kind == .credits && part.start > duration / 2 && now >= part.start {
            // There is more after these credits.
            if let end = part.end, duration - end > 30 { if now < end - 2 { return .skip(.credits, to: end) } else { continue } }
            return hasNext ? .next(early: true) : nil
        }
        return hasNext && duration >= 300 && duration - now <= 20 ? .next(early: false) : nil
    }

    /// Takes over the kinds this doesn't have yet.
    func adding(_ other: EpisodeMarks) -> EpisodeMarks {
        let known = Set(parts.map(\.kind.rawValue))
        return EpisodeMarks(parts: parts + other.parts.filter { !known.contains($0.kind.rawValue) })
    }

    /// What can be true of something this long. A short can be one chapter called "Intro" from start to end.
    func fitting(_ duration: Int) -> [Part] {
        guard duration > 0 else { return parts }
        return parts.filter { $0.kind == .credits ? $0.start > duration / 2 : ($0.end ?? duration) - $0.start <= duration / 2 }
    }

    // MARK: TheIntroDB

    /// The show's number at The Movie Database, the episode and its length. Nothing about the viewer.
    static func address(tmdb: Int, season: Int, number: Int, seconds: Int) -> URL? {
        guard tmdb > 0, season >= 0, number > 0 else { return nil }
        return URL(string: "https://api.theintrodb.org/v4/media?tmdb_id=\(tmdb)&season=\(season)&episode=\(number)&duration_ms=\(seconds * 1000)")
    }

    static func read(_ data: Data) -> EpisodeMarks {
        struct Span: Decodable { let start_ms, end_ms: Int? }
        struct Page: Decodable { let intro, recap, credits: LossyList<Span>? }
        guard let page = try? JSONDecoder().decode(Page.self, from: data) else { return EpisodeMarks() }
        func parts(_ kind: Kind, _ list: LossyList<Span>?) -> [Part] {
            (list?.items ?? []).compactMap { span in
                // Without a start it begins with the episode. Credits always need one.
                guard kind != .credits || span.start_ms != nil else { return nil }
                return Part(kind: kind, start: (span.start_ms ?? 0) / 1000, end: span.end_ms.map { $0 / 1000 })
            }
        }
        return EpisodeMarks(parts: parts(.recap, page.recap) + parts(.intro, page.intro) + parts(.credits, page.credits))
    }

    // MARK: Chapters

    static func chapters(_ list: [(name: String, start: Int)]) -> EpisodeMarks {
        let names: [Kind: Set<String>] = [.intro: ["intro", "opening", "op", "opening credits", "opening titles", "title sequence", "main title", "main titles", "theme song"],
                                          .recap: ["recap", "previously", "previously on"],
                                          .credits: ["credits", "end credits", "closing credits", "ending", "ed", "outro"]]
        let sorted = list.sorted { $0.start < $1.start }
        return EpisodeMarks(parts: sorted.indices.compactMap { i in
            let name = TitleWords.plain(sorted[i].name), end = i + 1 < sorted.count ? sorted[i + 1].start : nil
            guard let kind = names.first(where: { $0.value.contains(name) })?.key else { return nil }
            // Some files call their whole first act "Intro".
            if kind != .credits { guard let end, end - sorted[i].start <= 240 else { return nil } }
            return Part(kind: kind, start: sorted[i].start, end: end)
        })
    }
}

/// Which of a stream's sounds and subtitles fits what is set in Settings. Players only give them names, such as "Track 2 - [English]".
/// The sound and subtitles kept for one show, by what the player called them. Empty subtitles are off.
struct TrackMemory: Codable, Equatable {
    var sound: String?
    var text: String?
}

enum TrackChoice {
    /// The one that was kept, in another episode. Its numbers and wording may differ there, but never its language.
    static func again(_ kept: String, _ tracks: [(id: Int32, name: String)]) -> Int32? {
        if kept.isEmpty { return tracks.first { $0.id == -1 }?.id }
        let real = tracks.filter { $0.id >= 0 }
        if let same = real.first(where: { $0.name == kept }) { return same.id }
        let words = Set(TitleWords.of(kept))
        guard let tongue = TitleWords.of(kept).first(where: tongues.contains) else { return nil }
        let fitting = real.filter { TitleWords.of($0.name).contains(tongue) }
        return fitting.max { words.intersection(TitleWords.of($0.name)).count < words.intersection(TitleWords.of($1.name)).count }?.id
    }

    /// The names of languages, as track names have them: in English and in the Apple TV's own language.
    private static let tongues: Set<String> = {
        let locales = [Locale(identifier: "en_US"), Locale.current]
        return Set(Locale.LanguageCode.isoLanguageCodes.flatMap { code in
            locales.compactMap { $0.localizedString(forLanguageCode: code.identifier) }.flatMap { TitleWords.of($0).prefix(1) }
        })
    }()

    /// The subtitles to start with. Nil when none are in the right language: the wrong ones would be worse than none.
    static func subtitles(_ tracks: [(id: Int32, name: String)], _ language: PlayerSettings.Language) -> Int32? {
        let real = tracks.filter { $0.id >= 0 }, fitting = language == .automatic ? real : real.filter { language.fits($0.name) }
        return best(fitting, avoiding: ["forced", "signs", "songs", "commentary", "sdh", "cc"])
    }

    /// The sound to change to. Nil when the one that is on will do, or there is nothing better.
    static func sound(_ tracks: [(id: Int32, name: String)], now: Int32, _ language: PlayerSettings.Language) -> Int32? {
        guard language != .automatic, let current = tracks.first(where: { $0.id == now }), !language.fits(current.name) else { return nil }
        return best(tracks.filter { $0.id >= 0 && language.fits($0.name) }, avoiding: ["commentary", "description", "descriptive"])
    }

    struct Sound: Equatable { let id: Int32; let name: String; let language: String?; let codec: String }

    /// VLC shows the picture and plays nothing for these, by the names in StreamFacts. AetherEngine can decode them.
    static func isMute(_ codec: String) -> Bool { codec == "Dolby TrueHD" || codec == "MLP" }

    /// The sound to go to from one that can't be heard, such as the Dolby Digital that comes with most TrueHD. Never in another language.
    static func audible(insteadOf current: Int32, in tracks: [Sound], silent: Set<Int32>) -> Int32? {
        guard let now = tracks.first(where: { $0.id == current }) else { return nil }
        let others = tracks.filter { $0.id >= 0 && $0.id != current && !silent.contains($0.id) && !isMute($0.codec) && ($0.language == now.language || $0.language == nil || now.language == nil) }
        return best(others.map { (id: $0.id, name: $0.name) }, avoiding: ["commentary", "description", "descriptive"])
    }

    /// What to call a sound or subtitles where the player only says what they are made of: "English · Dolby TrueHD 7.1 · Commentary".
    /// The languages in Settings are found by their English names, so for comparing it has to be called in English.
    static func label(_ title: String?, language: String?, extras: [String] = [], number: Int, locale: Locale = .current) -> String {
        let code = language?.split(separator: "-").first.map { older[$0.lowercased()] ?? $0.lowercased() }
        let tongue = code.flatMap { ["und", "mis", "mul", "zxx"].contains($0) ? nil : locale.localizedString(forLanguageCode: $0) }
        let said = Set(TitleWords.of(title ?? ""))
        // What the title already says isn't said twice.
        func isNew(_ part: String) -> Bool { !Set(TitleWords.of(part)).isSubset(of: said) }
        let parts = [tongue].compactMap { $0 }.filter(isNew) + [title].compactMap { $0 }.filter { !$0.isEmpty } + extras.filter(isNew)
        return parts.isEmpty ? "Track \(number)" : parts.joined(separator: " · ")
    }

    /// Many files use codes that tvOS has no names for.
    private static let older = ["ger": "de", "fre": "fr", "dut": "nl", "chi": "zh", "gre": "el", "cze": "cs", "per": "fa", "rum": "ro", "slo": "sk", "ice": "is",
                                "alb": "sq", "arm": "hy", "baq": "eu", "bur": "my", "geo": "ka", "mac": "mk", "may": "ms", "wel": "cy"]

    struct Text: Equatable { let id: Int32; let language: String?; let isForced: Bool; let isDefault: Bool }

    /// With subtitles off: those for a few foreign words, if they go with the sound that is on.
    static func forced(_ texts: [Text], sound: String?) -> Int32? {
        let forced = texts.filter(\.isForced)
        return (forced.first { $0.language != nil && $0.language == sound } ?? forced.first { $0.language == nil && $0.isDefault })?.id
    }

    static func isForced(_ name: String) -> Bool { TitleWords.of(name).contains("forced") }

    private static func best(_ tracks: [(id: Int32, name: String)], avoiding: Set<String>) -> Int32? {
        (tracks.first { avoiding.isDisjoint(with: TitleWords.of($0.name)) } ?? tracks.first)?.id
    }
}
