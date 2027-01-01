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
    /// Subtitles less bright over an HDR picture. AetherEngine's only: VLC draws its own.
    var softText = false
    /// Movies and episodes read their subtitles aloud. AetherEngine's only.
    var readAloud = false
    /// "4K · Dolby Vision · Atmos" for a few seconds as a movie or episode starts.
    var showBadges = false
    var language = Language.automatic
    /// Lifts speech. AetherEngine raises the voices themselves, VLC the tones they are in.
    var voices = Voices.off
    /// AetherEngine only.
    var leveling = Leveling.off
    /// Start with 5.1 where a channel has it besides stereo.
    var surround = false
    /// Milliseconds the sound of every channel comes later, for a soundbar or receiver that is out of step.
    var soundDelay = 0
    /// Five steps each, from -2 to 2. VLC only.
    var brightness = 0
    var contrast = 0
    var color = 0
    /// Cleans and sharpens soft channels on the way to the TV. AetherEngine only.
    var upscale = Upscale.off
    /// Puts the second layer of a Profile 7 FEL movie back into the picture. AetherEngine only.
    var fullLayer = false
    /// TrueHD and DTS of a movie as they were made, up to 7.1, not as Dolby Digital Plus. AetherEngine only.
    var lossless = false
    /// The speakers that TrueHD Atmos and DTS:X of a movie are placed on. AetherEngine only.
    var speakers = Speakers.off
    /// Dolby and DTS sound of a movie, sent to the receiver as it is. AetherEngine only.
    var passthrough = false
    /// Automatic is the language of the sound.
    var textLanguage = Language.automatic
    var textStyle = TextStyle.white
    let pieces = Pieces.best

    /// Up from off, then around from the bottom.
    static func after(_ step: Int) -> Int { step >= 2 ? -2 : step + 1 }
    static func delay(before now: Int) -> Int { delays.last { $0 < now } ?? delays[0] }
    static func delay(after now: Int) -> Int { delays.first { $0 > now } ?? delays[delays.count - 1] }

    static let delays = [-400, -300, -200, -150, -100, -50, 0, 50, 100, 150, 200, 300, 400]

    /// "Off", "+1", "-2".
    static func step(_ value: Int) -> String { value == 0 ? "Off" : String(format: "%+d", value) }

    static func delay(_ milliseconds: Int) -> String { milliseconds == 0 ? "Off" : "\(abs(milliseconds)) ms \(milliseconds > 0 ? "later" : "earlier")" }

    /// The look and the steps together, as VLC takes them. 1 leaves a value alone.
    var tuning: (contrast: Double, brightness: Double, saturation: Double, gamma: Double) {
        let v = look.values
        return (v.contrast * (1 + 0.07 * Double(contrast)), v.brightness * (1 + 0.06 * Double(brightness)), v.saturation * (1 + 0.18 * Double(color)), v.gamma)
    }
    var isTuned: Bool { look != .standard || brightness != 0 || contrast != 0 || color != 0 }

    /// The tone and the lift for voices together, for VLC's equalizer.
    var bands: [Float]? {
        guard voices != .off else { return tone.bands }
        let lift: [Float] = [-6, -4, -1, 2, 4, 5, 4, 1, 0, 0], own = tone.bands ?? Array(repeating: 0, count: lift.count)
        return zip(own, lift).map { max(-20, min(20, $0 + $1 * voices.share)) }
    }

    /// A picture look is set, which only VLC can do. Tone and volume boost don't count: moving to VLC for them
    /// would cost surround and Dolby Atmos. Not with a receiver set up either, for the same reason.
    var wantsVLC: Bool {
        let tuned = look != .standard || brightness != 0 || contrast != 0 || color != 0
        return tuned && !passthrough && !lossless && speakers == .off
    }

    mutating func resetPicture() {
        shape = .original
        look = .standard
        brightness = 0
        contrast = 0
        color = 0
        upscale = .off
        fullLayer = false
    }

    enum Speakers: String, Codable, CaseIterable {
        case off, l512 = "5.1.2", l514 = "5.1.4", l712 = "7.1.2", l714 = "7.1.4", l916 = "9.1.6"
        var name: String { self == .off ? "Off" : rawValue }
    }

    enum Voices: String, Codable, CaseIterable {
        case off, light, medium, strong
        var name: String { rawValue.capitalized }
        /// For AetherEngine.
        var decibels: Double { self == .off ? 0 : self == .light ? 3 : self == .medium ? 6 : 9 }
        fileprivate var share: Float { self == .off ? 0 : self == .light ? 0.6 : self == .medium ? 1 : 1.5 }
    }

    enum Leveling: String, Codable, CaseIterable {
        case off, even, night
        var name: String { rawValue.capitalized }
        var note: String {
            switch self {
            case .off: return "Every channel as loud as it is sent"
            case .even: return "Brings quiet channels up to the others"
            case .night: return "Loud moments come down and quiet ones up"
            }
        }
        /// How loud a quiet channel is made, in LUFS.
        var target: Double? { self == .even ? -20 : nil }
    }

    enum TextStyle: String, Codable, CaseIterable {
        case white, yellow, boldWhite, boldYellow
        var name: String {
            switch self {
            case .white: return "White"
            case .yellow: return "Yellow"
            case .boldWhite: return "Bold white"
            case .boldYellow: return "Bold yellow"
            }
        }
        var color: Int { self == .white || self == .boldWhite ? 0xFFFFFF : 0xFFE34D }
        var isBold: Bool { self == .boldWhite || self == .boldYellow }
    }

    /// The most lines to ask for, where a channel comes in several sizes. That is only so with HLS.
    enum Pieces: String, Codable, CaseIterable {
        case best, full, saver
        var name: String { self == .best ? "Best" : self == .full ? "Up to 1080p" : "Up to 720p" }
        /// 0 for no limit.
        var height: Int { self == .best ? 0 : self == .full ? 1080 : 720 }
    }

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
        case normal, bass, soft
        var name: String {
            switch self {
            case .normal: return "Normal"
            case .bass: return "More bass"
            case .soft: return "Less bass"
            }
        }
        /// Decibels at 60, 170, 310, 600, 1k, 3k, 6k, 12k, 14k and 16k Hz. Nil leaves the sound alone.
        var bands: [Float]? {
            switch self {
            case .normal: return nil
            case .bass: return [6, 5, 3, 1, 0, 0, 0, 0, 0, 0]
            case .soft: return [-10, -8, -4, -1, 0, 0, -1, -2, -2, -2]
            }
        }
    }

    enum Loudness: String, Codable, CaseIterable {
        case normal, louder, loudest
        var name: String { self == .normal ? "Normal" : self == .louder ? "+50%" : "+100%" }
        var volume: Int32 { self == .normal ? 100 : self == .louder ? 150 : 200 }
        /// The same for AetherEngine.
        var decibels: Double { self == .normal ? 0 : self == .louder ? 3.5 : 6 }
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
        case arabic, chinese, dutch, greek, hindi, japanese, korean, polish, russian, swedish, turkish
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
            case .arabic: return "ara,ar"
            case .chinese: return "zho,chi,zh"
            case .dutch: return "nld,dut,nl"
            case .greek: return "ell,gre,el"
            case .hindi: return "hin,hi"
            case .japanese: return "jpn,ja"
            case .korean: return "kor,ko"
            case .polish: return "pol,pl"
            case .russian: return "rus,ru"
            case .swedish: return "swe,sv"
            case .turkish: return "tur,tr"
            }
        }
        /// What it calls itself, without accents.
        private var own: String? {
            switch self {
            case .spanish: return "espanol"
            case .french: return "francais"
            case .german: return "deutsch"
            case .italian: return "italiano"
            case .portuguese: return "portugues"
            case .dutch: return "nederlands"
            case .polish: return "polski"
            case .swedish: return "svenska"
            case .turkish: return "turkce"
            default: return nil
            }
        }
        /// Whether a track's name says it is in this language. The codes of two letters are words of their own in many names,
        /// so they only count when there is nothing else.
        func fits(_ track: String) -> Bool {
            guard self != .automatic else { return true }
            let words = TitleWords.of(track), codes = (self.codes ?? "").split(separator: ",").map(String.init)
            if words.count == 1, codes.contains(words[0]) { return true }
            return words.contains { $0 == rawValue || $0 == own || $0.count == 3 && codes.contains($0) }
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
        softText = (try? c.decode(Bool.self, forKey: .softText)) ?? false
        readAloud = (try? c.decode(Bool.self, forKey: .readAloud)) ?? false
        showBadges = (try? c.decode(Bool.self, forKey: .showBadges)) ?? false
        language = (try? c.decode(Language.self, forKey: .language)) ?? .automatic
        // Up to 4.0.116 this was one of the tones.
        voices = (try? c.decode(Voices.self, forKey: .voices)) ?? ((try? c.decode(String.self, forKey: .tone)) == "voices" ? .medium : .off)
        leveling = (try? c.decode(Leveling.self, forKey: .leveling)) ?? .off
        surround = (try? c.decode(Bool.self, forKey: .surround)) ?? false
        soundDelay = min(400, max(-400, (try? c.decode(Int.self, forKey: .soundDelay)) ?? 0))
        brightness = min(2, max(-2, (try? c.decode(Int.self, forKey: .brightness)) ?? 0))
        contrast = min(2, max(-2, (try? c.decode(Int.self, forKey: .contrast)) ?? 0))
        color = min(2, max(-2, (try? c.decode(Int.self, forKey: .color)) ?? 0))
        // On or off until it got levels. What on did then comes closest to light.
        upscale = (try? c.decode(Upscale.self, forKey: .upscale)) ?? ((try? c.decode(Bool.self, forKey: .upscale)) == true ? .light : .off)
        fullLayer = (try? c.decode(Bool.self, forKey: .fullLayer)) ?? false
        lossless = (try? c.decode(Bool.self, forKey: .lossless)) ?? false
        speakers = (try? c.decode(Speakers.self, forKey: .speakers)) ?? .off
        passthrough = (try? c.decode(Bool.self, forKey: .passthrough)) ?? false
        textLanguage = (try? c.decode(Language.self, forKey: .textLanguage)) ?? .automatic
        textStyle = (try? c.decode(TextStyle.self, forKey: .textStyle)) ?? .white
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
        case "dts", "dca": return "DTS"
        case "trhd", "truehd": return "Dolby TrueHD"
        case "mlp", "mlpa": return "MLP"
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
