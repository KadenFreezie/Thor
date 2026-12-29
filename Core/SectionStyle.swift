import Foundation

/// How the list of sections opens in the guide. Closed, each of them leaves the guide as it is without it.
enum SectionStyle: String, Codable, CaseIterable {
    case unfold, push, logos, drop
    var name: String {
        switch self {
        case .unfold: return "Unfolds from the name"
        case .push: return "Slides out"
        case .logos: return "Beside the logos"
        case .drop: return "Drop over the guide"
        }
    }
    var note: String {
        switch self {
        case .unfold: return "Opens downward from the section's name. The guide stays where it is"
        case .push: return "Comes in from the left, and the whole guide makes room"
        case .logos: return "The channel names step aside, and only their logos stay"
        case .drop: return "A drop of glass grows over the darkened guide"
        }
    }
}

/// Sections that stand together under one heading. Many providers write the country into every name, as in "US | News".
struct SectionRun: Equatable, Identifiable {
    struct Row: Equatable, Identifiable {
        let id: String
        let name: String
    }
    let heading: String?
    var rows: [Row]
    var id: String { rows.first?.id ?? "" }

    private static let marks: Set<Character> = ["|", "┃", "│", "▎", "▏", "❘", "｜"]

    /// Keeps the order. A heading needs at least two in a row, so nothing is cut from a name that stands alone.
    static func of(_ groups: [Category]) -> [SectionRun] {
        var all: [SectionRun] = []
        var waiting: [(group: Category, parts: (head: String, tail: String))] = []
        func finish() {
            if waiting.count > 1 {
                all.append(SectionRun(heading: waiting[0].parts.head, rows: waiting.map { Row(id: $0.group.id, name: $0.parts.tail) }))
            } else if let one = waiting.first {
                alone(one.group)
            }
            waiting = []
        }
        func alone(_ group: Category) {
            let row = Row(id: group.id, name: group.name)
            if let last = all.last, last.heading == nil { all[all.count - 1].rows.append(row) } else { all.append(SectionRun(heading: nil, rows: [row])) }
        }
        for group in groups {
            guard let parts = split(group.name) else { finish(); alone(group); continue }
            if let first = waiting.first, first.parts.head.caseInsensitiveCompare(parts.head) != .orderedSame { finish() }
            waiting.append((group, parts))
        }
        finish()
        return all
    }

    /// "US | News" is News, under US.
    static func split(_ name: String) -> (head: String, tail: String)? {
        guard let mark = name.firstIndex(where: { marks.contains($0) }) else { return nil }
        let head = name[..<mark].trimmingCharacters(in: .whitespaces)
        let tail = String(name[mark...].drop { marks.contains($0) || $0.isWhitespace }).trimmingCharacters(in: .whitespaces)
        guard (1...12).contains(head.count), !tail.isEmpty else { return nil }
        return (head, tail)
    }
}
