import Foundation

// Xtream panels are sloppy: numbers arrive as strings, empty objects arrive as [],
// and one broken row can appear in a list of thousands. Everything here tolerates that.

struct AnyKey: CodingKey {
    let stringValue: String
    var intValue: Int? { Int(stringValue) }
    init(_ s: String) { stringValue = s }
    init?(stringValue: String) { self.stringValue = stringValue }
    init?(intValue: Int) { stringValue = String(intValue) }
}

extension KeyedDecodingContainer where Key == AnyKey {
    func string(_ names: String...) -> String? {
        for name in names {
            let key = AnyKey(name)
            if let s = try? decode(String.self, forKey: key) {
                let trimmed = s.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty { return trimmed }
            } else if let i = try? decode(Int.self, forKey: key) {
                return String(i)
            } else if let d = try? decode(Double.self, forKey: key) {
                return String(d)
            } else if let list = try? decode([String].self, forKey: key), let first = list.first(where: { !$0.isEmpty }) {
                return first
            }
        }
        return nil
    }

    func int(_ names: String...) -> Int? {
        for name in names {
            let key = AnyKey(name)
            if let i = try? decode(Int.self, forKey: key) { return i }
            if let s = try? decode(String.self, forKey: key),
               let i = Int(s.trimmingCharacters(in: .whitespaces)) { return i }
            if let d = try? decode(Double.self, forKey: key), abs(d) < 1e15 { return Int(d) }
        }
        return nil
    }

    func object(_ name: String) -> KeyedDecodingContainer<AnyKey>? {
        try? nestedContainer(keyedBy: AnyKey.self, forKey: AnyKey(name))
    }
}

/// Decodes a list, dropping rows that fail. Also accepts {"0": {...}, "1": {...}},
/// and treats null / false / {} as empty.
struct LossyList<Element: Decodable>: Decodable {
    let items: [Element]

    private struct Row: Decodable {
        let value: Element?
        init(from decoder: Decoder) throws { value = try? Element(from: decoder) }
    }

    init(from decoder: Decoder) throws {
        if let rows = try? decoder.singleValueContainer().decode([Row].self) {
            items = rows.compactMap(\.value)
        } else if let c = try? decoder.container(keyedBy: AnyKey.self) {
            items = c.allKeys
                .sorted { ($0.intValue ?? .max, $0.stringValue) < ($1.intValue ?? .max, $1.stringValue) }
                .compactMap { (try? c.decode(Row.self, forKey: $0))?.value }
        } else {
            items = []
        }
    }
}
