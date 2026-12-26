import Foundation

enum StreamFormat: String, Codable, CaseIterable {
    case automatic, ts, hls
    var name: String {
        switch self {
        case .automatic: return "Automatic"
        case .ts: return "MPEG-TS"
        case .hls: return "HLS"
        }
    }
}

enum Buffer: String, Codable, CaseIterable {
    case short, normal, long
    var name: String {
        switch self {
        case .short: return "Short"
        case .normal: return "Normal"
        case .long: return "Long"
        }
    }
    var note: String {
        switch self {
        case .short: return "Fastest channel changes"
        case .normal: return "Good for most connections"
        case .long: return "Steadier on slow connections"
        }
    }
    var milliseconds: Int {
        switch self {
        case .short: return 600
        case .normal: return 1500
        case .long: return 5000
        }
    }
}

struct Preferences: Codable, Equatable {
    var format = StreamFormat.automatic
    var buffer = Buffer.normal
    var autoplayNext = true
    /// For providers whose guide runs early or late.
    var guideShift = 0
    /// Play the highlighted channel, silently, in the guide's corner.
    var preview = true
    /// An extra XMLTV guide, used for channels the provider has no guide for.
    var extraGuide = ""

    init() {}

    init(from decoder: Decoder) throws {
        // Settings saved by an older version simply lack the newer ones.
        let c = try decoder.container(keyedBy: CodingKeys.self)
        format = (try? c.decode(StreamFormat.self, forKey: .format)) ?? .automatic
        buffer = (try? c.decode(Buffer.self, forKey: .buffer)) ?? .normal
        autoplayNext = (try? c.decode(Bool.self, forKey: .autoplayNext)) ?? true
        guideShift = (try? c.decode(Int.self, forKey: .guideShift)) ?? 0
        preview = (try? c.decode(Bool.self, forKey: .preview)) ?? true
        extraGuide = (try? c.decode(String.self, forKey: .extraGuide)) ?? ""
    }
}

/// The picture quality a provider writes into a channel's name.
enum Quality {
    static func of(_ name: String) -> String? {
        let words = Set(GuideFile.plain(name).uppercased().split { !$0.isLetter && !$0.isNumber }.map(String.init))
        if !words.isDisjoint(with: ["4K", "UHD"]) { return "4K" }
        if !words.isDisjoint(with: ["FHD", "1080P"]) { return "FHD" }
        if !words.isDisjoint(with: ["HD", "720P"]) { return "HD" }
        return nil
    }
}

/// Picks a card colour that a channel logo stays readable on.
enum LogoTone {
    /// `pixels` is a small square image in premultiplied RGBA.
    static func pick(_ pixels: [UInt8]) -> (red: Double, green: Double, blue: Double) {
        let count = pixels.count / 4
        let side = Int(Double(count).squareRoot())
        guard side > 1 else { return (0.16, 0.16, 0.16) }
        func at(_ i: Int) -> (r: Double, g: Double, b: Double, a: Double) {
            (Double(pixels[i * 4]) / 255, Double(pixels[i * 4 + 1]) / 255, Double(pixels[i * 4 + 2]) / 255, Double(pixels[i * 4 + 3]) / 255)
        }
        // A solid tile: carry its own corner colour across the card.
        let corners = [0, side - 1, count - side, count - 1].map(at)
        if corners.allSatisfy({ $0.a > 0.95 }) {
            return (corners.map(\.r).reduce(0, +) / 4, corners.map(\.g).reduce(0, +) / 4, corners.map(\.b).reduce(0, +) / 4)
        }
        var red = 0.0, green = 0.0, blue = 0.0, colour = 0.0, light = 0.0, cover = 0.0
        for i in 0..<count {
            let p = at(i)
            guard p.a > 0.05 else { continue }
            let spread = max(p.r, p.g, p.b) - min(p.r, p.g, p.b)
            red += p.r * spread; green += p.g * spread; blue += p.b * spread
            colour += spread
            light += 0.3 * p.r + 0.59 * p.g + 0.11 * p.b
            cover += p.a
        }
        guard cover > 0 else { return (0.16, 0.16, 0.16) }
        if colour / cover < 0.12 {
            // Black logos need a light card; white and grey ones a dark card.
            return light / cover < 0.25 ? (0.86, 0.86, 0.85) : (0.16, 0.16, 0.16)
        }
        // A coloured logo: a deep shade of the same colour.
        let peak = max(red, green, blue)
        return (0.06 + 0.20 * red / peak, 0.06 + 0.20 * green / peak, 0.06 + 0.20 * blue / peak)
    }
}
