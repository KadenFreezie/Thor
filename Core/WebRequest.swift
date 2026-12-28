import Foundation

/// One request from the phone's browser.
struct WebRequest: Equatable {
    let method: String
    let path: String
    let query: [String: String]
    let type: String
    let body: Data

    /// "/token/photo/abc" becomes ["token", "photo", "abc"].
    var parts: [String] { path.split(separator: "/").map { String($0).removingPercentEncoding ?? String($0) } }
}

/// Collects what arrives on a connection until there is a whole request.
struct WebInbox {
    enum Progress: Equatable { case waiting, ready(WebRequest), refused(Int) }

    static let longestHead = 16_384
    /// A little more than the phone page lets through (Resources/setup.html).
    static let largestBody = 64 * 1024 * 1024

    private var data = Data()
    private var head: (method: String, target: String, type: String, length: Int, start: Int)?

    /// How much of a large body has arrived, from 0 to 1. Nil for small ones.
    var progress: Double? {
        guard let head, head.length > 100_000 else { return nil }
        return min(1, Double(max(0, data.count - head.start)) / Double(head.length))
    }

    mutating func add(_ more: Data) -> Progress {
        data.append(more)
        if head == nil {
            guard let end = data.range(of: Data("\r\n\r\n".utf8)) else { return data.count > Self.longestHead ? .refused(431) : .waiting }
            guard end.lowerBound - data.startIndex <= Self.longestHead else { return .refused(431) }
            let lines = String(decoding: data[..<end.lowerBound], as: UTF8.self).components(separatedBy: "\r\n")
            let first = lines[0].split(separator: " ")
            guard first.count == 3, first[2].hasPrefix("HTTP/1"), first[1].hasPrefix("/") else { return .refused(400) }
            var length = 0, type = ""
            for line in lines.dropFirst() {
                guard let colon = line.firstIndex(of: ":") else { continue }
                let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
                switch line[..<colon].lowercased() {
                case "content-length":
                    guard let n = Int(value), n >= 0 else { return .refused(400) }
                    length = n
                case "content-type": type = value.lowercased()
                case "transfer-encoding": return .refused(411)
                default: break
                }
            }
            guard length <= Self.largestBody else { return .refused(413) }
            head = (String(first[0]), String(first[1]), type, length, end.upperBound - data.startIndex)
        }
        guard let head, data.count >= head.start + head.length else { return .waiting }
        let from = data.startIndex + head.start
        let halves = head.target.split(separator: "?", maxSplits: 1, omittingEmptySubsequences: false)
        var query: [String: String] = [:]
        for pair in halves.dropFirst().first?.split(separator: "&") ?? [] {
            let sides = pair.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            query[String(sides[0])] = sides.count > 1 ? String(sides[1]).removingPercentEncoding ?? "" : ""
        }
        return .ready(WebRequest(method: head.method, path: String(halves[0]), query: query, type: head.type,
                                 body: data.subdata(in: from..<from + head.length)))
    }
}

struct WebReply {
    var code = 200
    var type = "application/json"
    /// Set to have the browser save the answer as a file.
    var fileName: String?
    var body = Data()

    static func json(_ object: Any, code: Int = 200) -> WebReply {
        WebReply(code: code, body: (try? JSONSerialization.data(withJSONObject: object)) ?? Data("{}".utf8))
    }

    static func problem(_ text: String, code: Int = 400) -> WebReply { json(["error": text], code: code) }

    var bytes: Data {
        let words = [200: "OK", 400: "Bad Request", 404: "Not Found", 411: "Length Required", 413: "Too Large", 431: "Too Large"]
        let head = "HTTP/1.1 \(code) \(words[code] ?? "Error")\r\nContent-Type: \(type)\r\nContent-Length: \(body.count)\r\n"
            + (fileName.map { "Content-Disposition: attachment; filename=\"\($0)\"\r\n" } ?? "")
            + "Cache-Control: no-store\r\nReferrer-Policy: no-referrer\r\nX-Content-Type-Options: nosniff\r\nX-Frame-Options: DENY\r\nConnection: close\r\n\r\n"
        return Data(head.utf8) + body
    }
}
