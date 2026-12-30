import Foundation

/// Many providers decorate names with raised or tiny letters, as in "SPORT ᴿᴬᵂ ⁶⁰ᶠᵖˢ". The system font has few of those, so each one
/// has to be looked for in other fonts, again for every size that is tried. On a list's way down that costs more than all else in a row.
/// So they are drawn as ordinary letters, small.
enum SmallPrint {
    enum Look { case normal, raised, small }
    struct Part: Equatable {
        var text: String
        let look: Look
    }

    private static let letters: [Character: (plain: Character, look: Look)] = {
        var all: [Character: (plain: Character, look: Look)] = [:]
        let rows: [(from: String, to: String, look: Look)] = [
            ("ᴬᴮᴰᴱᴳᴴᴵᴶᴷᴸᴹᴺᴼᴾᴿᵀᵁⱽᵂ", "ABDEGHIJKLMNOPRTUVW", .raised),
            ("ᵃᵇᶜᵈᵉᶠᵍʰⁱʲᵏˡᵐⁿᵒᵖʳˢᵗᵘᵛʷˣʸᶻ", "abcdefghijklmnoprstuvwxyz", .raised),
            ("⁰¹²³⁴⁵⁶⁷⁸⁹⁺⁻", "0123456789+-", .raised),
            ("ᴀʙᴄᴅᴇꜰɢʜɪᴊᴋʟᴍɴᴏᴘʀꜱᴛᴜᴠᴡʏᴢ", "ABCDEFGHIJKLMNOPRSTUVWYZ", .small),
        ]
        for row in rows { for (a, b) in zip(row.from, row.to) { all[a] = (plain: b, look: row.look) } }
        return all
    }()

    /// Bold, italic and other "math" letters, and the wide ones of Asian keyboards, which are used as decoration. Nil for all else.
    private static func ordinary(_ one: Character) -> Character? {
        let scalars = one.unicodeScalars
        guard scalars.count == 1, let value = scalars.first?.value else { return nil }
        guard (0x1D400...0x1D7FF).contains(value) || (0xFF10...0xFF19).contains(value) || (0xFF21...0xFF3A).contains(value) || (0xFF41...0xFF5A).contains(value) else { return nil }
        let plain = String(one).precomposedStringWithCompatibilityMapping
        return plain.count == 1 && plain != String(one) ? plain.first : nil
    }

    /// The name in pieces of one look each. A name without any such letters is one piece.
    static func parts(_ name: String) -> [Part] {
        if name.utf8.allSatisfy({ $0 < 128 }) { return [Part(text: name, look: .normal)] }
        var parts: [Part] = []
        for one in name {
            let known = letters[one], plain = known?.plain ?? ordinary(one) ?? one, look = known?.look ?? .normal
            if parts.last?.look == look { parts[parts.count - 1].text.append(plain) } else { parts.append(Part(text: String(plain), look: look)) }
        }
        return parts
    }

    /// Neither one of those nor what the system font has: Latin with its accents, Greek, Cyrillic, dashes and quotes.
    static func isRare(_ one: Character) -> Bool {
        letters[one] == nil && ordinary(one) == nil && one.unicodeScalars.contains { $0.value >= 0x250 && !(0x370...0x52F).contains($0.value) && !(0x2010...0x2026).contains($0.value) }
    }
}
