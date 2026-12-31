import Foundation

/// The colour of whatever is highlighted, and of the timeline. The page behind it stays black and graphite.
struct Accent: Equatable, Identifiable {
    let name: String
    let red: Double
    let green: Double
    let blue: Double
    var id: String { name }

    private init(_ name: String, _ hex: Int) {
        self.name = name
        red = Double(hex >> 16 & 255) / 255
        green = Double(hex >> 8 & 255) / 255
        blue = Double(hex & 255) / 255
    }

    /// In the order of the rainbow, after the quiet ones.
    static let all = [
        Accent("White", 0xFFFFFF), Accent("Silver", 0xC4CAD3), Accent("Sand", 0xE3CFA4), Accent("Copper", 0xD98A56),
        Accent("Bronze", 0xC79A4B), Accent("Tangerine", 0xFF6A2B), Accent("Olive", 0xB5B84A), Accent("Jade", 0x45C9A0),
        Accent("Aqua", 0x7FF0F0), Accent("Periwinkle", 0xA3B1FF), Accent("Lavender", 0xCBB4FF), Accent("Orchid", 0xD98CF0),
        Accent("Peach", 0xFFC2A1), Accent("Coral", 0xFF8272), Accent("Red", 0xFF4B4B), Accent("Crimson", 0xE5304F),
        Accent("Orange", 0xFF8A2B), Accent("Amber", 0xFFA928), Accent("Gold", 0xF5C33B), Accent("Yellow", 0xFFE14D),
        Accent("Lime", 0xA8E84A), Accent("Green", 0x4FD35F), Accent("Emerald", 0x2FD18A), Accent("Mint", 0x9CF0CF),
        Accent("Teal", 0x2FCFC0), Accent("Cyan", 0x3FD9F5), Accent("Ice", 0xB8E2FF), Accent("Sky", 0x63B8FF),
        Accent("Blue", 0x4D8DFF), Accent("Indigo", 0x7580FF), Accent("Violet", 0x9279FF), Accent("Purple", 0xB46BFF),
        Accent("Magenta", 0xE85BE8), Accent("Pink", 0xFF8FC7), Accent("Hot Pink", 0xFF4FA8), Accent("Rose", 0xFF6F91),
    ]

    private static let few = ["White", "Silver", "Sand", "Coral", "Red", "Gold", "Green", "Sky", "Blue", "Purple"]

    /// The ones to pick from, and the one already in use where it isn't among them.
    static func offered(with name: String) -> [Accent] {
        let now = named(name).name
        return all.filter { few.contains($0.name) || $0.name == now }
    }

    static func named(_ name: String) -> Accent { all.first { $0.name == name } ?? all[0] }

    /// How bright it looks, from 0 to 1.
    var light: Double {
        func part(_ v: Double) -> Double { v <= 0.03928 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
        return 0.2126 * part(red) + 0.7152 * part(green) + 0.0722 * part(blue)
    }
    /// Words on it are black or white, whichever reads better.
    var darkWords: Bool { (light + 0.05) / 0.05 >= 1.05 / (light + 0.05) }
    var contrast: Double { darkWords ? (light + 0.05) / 0.05 : 1.05 / (light + 0.05) }
}
