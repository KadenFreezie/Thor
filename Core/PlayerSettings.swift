import Foundation

extension CaseIterable where Self: Equatable {
    /// The choice after this one, back to the first at the end.
    var next: Self {
        let all = Array(Self.allCases)
        return all[((all.firstIndex(of: self) ?? 0) + 1) % all.count]
    }
}

/// How the player shows and plays everything. Remembered between channels and between days.
struct PlayerSettings: Codable, Equatable {
    var shape = Shape.original
    var look = Look.standard
    var smoothing = Smoothing.automatic
    var tone = Tone.normal
    var loudness = Loudness.normal
    var textSize = TextSize.normal
    var language = Language.automatic

    enum Shape: String, Codable, CaseIterable {
        case original, fill, stretch, classic
        var name: String {
            switch self {
            case .original: return "Original"
            case .fill: return "Fill the screen"
            case .stretch: return "Stretch"
            case .classic: return "4:3"
            }
        }
        /// Cuts the picture's edges to this shape.
        var crop: String? { self == .fill ? "16:9" : nil }
        /// Squeezes the whole picture into this shape.
        var aspect: String? { self == .stretch ? "16:9" : self == .classic ? "4:3" : nil }
    }

    enum Look: String, Codable, CaseIterable {
        case standard, vivid, cinema, bright
        var name: String { rawValue.capitalized }
        var values: (contrast: Double, brightness: Double, saturation: Double, gamma: Double) {
            switch self {
            case .standard: return (1, 1, 1, 1)
            case .vivid: return (1.12, 1, 1.3, 1)
            case .cinema: return (1.05, 0.96, 0.94, 0.95)
            case .bright: return (1.02, 1.08, 1.05, 1.18)
            }
        }
    }

    /// Channels sent in 1080i take every second line of a picture 60 times a second. This is how they become whole pictures again.
    enum Smoothing: String, Codable, CaseIterable {
        case automatic, on, off
        var name: String { rawValue.capitalized }
    }

    enum Tone: String, Codable, CaseIterable {
        case normal, voices, bass, soft
        var name: String {
            switch self {
            case .normal: return "Normal"
            case .voices: return "Clear voices"
            case .bass: return "More bass"
            case .soft: return "Less bass"
            }
        }
        /// Decibels at 60, 170, 310, 600, 1k, 3k, 6k, 12k, 14k and 16k Hz. Nil leaves the sound alone.
        var bands: [Float]? {
            switch self {
            case .normal: return nil
            case .voices: return [-6, -4, -1, 2, 4, 5, 4, 1, 0, 0]
            case .bass: return [6, 5, 3, 1, 0, 0, 0, 0, 0, 0]
            case .soft: return [-10, -8, -4, -1, 0, 0, -1, -2, -2, -2]
            }
        }
    }

    enum Loudness: String, Codable, CaseIterable {
        case normal, louder, loudest
        var name: String { self == .normal ? "Normal" : self == .louder ? "+50%" : "+100%" }
        var volume: Int32 { self == .normal ? 100 : self == .louder ? 150 : 200 }
    }

    enum TextSize: String, Codable, CaseIterable {
        case small, normal, large, huge
        var name: String { self == .huge ? "Extra large" : rawValue.capitalized }
        /// How many lines would fit the screen, so smaller means bigger text.
        var lines: Int { self == .small ? 20 : self == .normal ? 16 : self == .large ? 12 : 9 }
    }

    /// The sound and subtitles to start with when a stream carries several.
    enum Language: String, Codable, CaseIterable {
        case automatic, english, spanish, french, german, italian, portuguese
        var name: String { rawValue.capitalized }
        var codes: String? {
            switch self {
            case .automatic: return nil
            case .english: return "eng,en"
            case .spanish: return "spa,es"
            case .french: return "fra,fre,fr"
            case .german: return "deu,ger,de"
            case .italian: return "ita,it"
            case .portuguese: return "por,pt"
            }
        }
    }

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        shape = (try? c.decode(Shape.self, forKey: .shape)) ?? .original
        look = (try? c.decode(Look.self, forKey: .look)) ?? .standard
        smoothing = (try? c.decode(Smoothing.self, forKey: .smoothing)) ?? .automatic
        tone = (try? c.decode(Tone.self, forKey: .tone)) ?? .normal
        loudness = (try? c.decode(Loudness.self, forKey: .loudness)) ?? .normal
        textSize = (try? c.decode(TextSize.self, forKey: .textSize)) ?? .normal
        language = (try? c.decode(Language.self, forKey: .language)) ?? .automatic
    }
}

/// The bar of live scores over the picture.
enum ScoresBar: String, Codable, CaseIterable {
    case off, controls, always
    var title: String { self == .off ? "Never" : self == .controls ? "With the controls" : "Always" }
}

/// What a stream is made of, in words.
enum StreamFacts {
    /// VLC names codecs with four letters packed into a number, first letter lowest.
    static func codec(_ code: UInt32) -> String {
        let letters = (0..<4).map { UInt8(truncatingIfNeeded: code >> ($0 * 8)) }
        return codec(named: String(decoding: letters, as: UTF8.self))
    }

    /// Players differ in what they call these.
    static func codec(named text: String) -> String {
        let name = text.trimmingCharacters(in: .whitespaces.union(.controlCharacters)).lowercased()
        switch name {
        case "h264", "avc1": return "H.264"
        case "hevc", "hvc1", "h265": return "HEVC"
        case "mpgv", "mp2v", "mpeg2video": return "MPEG-2"
        case "av01", "av1": return "AV1"
        case "vp90", "vp9": return "VP9"
        case "mp4a", "aac": return "AAC"
        case "a52", "ac-3", "ac3": return "Dolby Digital"
        case "eac3", "ec-3": return "Dolby Digital Plus"
        case "mpga", "mp2a", "mp3", "mp2": return "MPEG audio"
        case "dts": return "DTS"
        default: return name.uppercased()
        }
    }

    static func channels(_ count: Int) -> String {
        switch count {
        case 1: return "Mono"
        case 2: return "Stereo"
        case 6: return "5.1"
        case 8: return "7.1"
        default: return "\(count) channels"
        }
    }

    static func rate(bytes: Int, over seconds: Double) -> String? {
        guard bytes > 0, seconds > 0 else { return nil }
        return String(format: "%.1f Mbps", Double(bytes) * 8 / seconds / 1_000_000)
    }
}

/// Where each picture goes when several share the screen.
enum MultiLayout {
    struct Box: Equatable { var x, y, width, height: Double }

    /// With `big`, the first box is the large one and the rest line up beside it.
    static func boxes(_ count: Int, big: Bool, width: Double = 1920, height: Double = 1080, gap: Double = 12) -> [Box] {
        guard count > 1 else { return count == 1 ? [Box(x: 0, y: 0, width: width, height: height)] : [] }
        if big {
            let side = (width - gap) / 3, main = width - gap - side
            let mainHeight = main * 9 / 16, small = min(side * 9 / 16, (height - gap * Double(count - 2)) / Double(count - 1))
            let stack = small * Double(count - 1) + gap * Double(count - 2)
            return [Box(x: 0, y: (height - mainHeight) / 2, width: main, height: mainHeight)] + (0..<(count - 1)).map {
                Box(x: main + gap, y: (height - stack) / 2 + Double($0) * (small + gap), width: side, height: small)
            }
        }
        let w = (width - gap) / 2, h = w * 9 / 16
        if count == 2 { return [0, 1].map { Box(x: Double($0) * (w + gap), y: (height - h) / 2, width: w, height: h) } }
        let row = min(h, (height - gap) / 2), top = (height - row * 2 - gap) / 2
        return (0..<min(4, count)).map { i in
            let alone = count == 3 && i == 2
            return Box(x: alone ? (width - w) / 2 : Double(i % 2) * (w + gap), y: top + Double(i / 2) * (row + gap), width: w, height: row)
        }
    }
}
