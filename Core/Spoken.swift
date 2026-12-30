import Foundation

/// A subtitle as it is read aloud: without what is only there to be seen.
enum Spoken {
    static func line(_ text: String) -> String? {
        var out = text
        // "[door slams]", "(sighs)", "<i>" and "{\an8}".
        for pattern in [#"\[[^\]]*\]"#, #"\([^)]*\)"#, #"<[^>]*>"#, #"\{[^}]*\}"#, "[♪♫]"] {
            out = out.replacingOccurrences(of: pattern, with: " ", options: .regularExpression)
        }
        // "JOHN: Hello" and the dash before a second speaker.
        out = out.replacingOccurrences(of: #"(?m)^\s*-?\s*[A-Z][A-Z .']{1,20}:"#, with: " ", options: .regularExpression)
        out = out.replacingOccurrences(of: #"(?m)^\s*-\s*"#, with: " ", options: .regularExpression)
        let words = out.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return words.contains { $0.isLetter || $0.isNumber } ? words : nil
    }
}
