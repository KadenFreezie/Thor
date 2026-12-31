import Foundation

/// What Thor did and when, for finding out why something doesn't work. It stays on the Apple TV: it is only read by a phone
/// that scans the code under Settings > Profiles and Help. Addresses, logins and links never get into it.
/// It deletes itself: only the newest lines stay, and none for longer than a few days.
final class TestLog: @unchecked Sendable {
    static let shared = TestLog(file: FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?.appendingPathComponent("testlog.txt"))

    static let most = 600, days = 3
    private let most: Int
    private let age: TimeInterval
    private let file: URL?
    private let queue = DispatchQueue(label: "testlog", qos: .utility)
    private let stamp: DateFormatter
    private var kept: [String] = []

    init(file: URL?, most: Int = TestLog.most, days: Int = TestLog.days) {
        self.file = file
        self.most = most
        age = Double(days) * 86400
        stamp = DateFormatter()
        stamp.locale = Locale(identifier: "en_US_POSIX")
        stamp.dateFormat = "yyyy-MM-dd HH:mm:ss.SSS"
        if let file, let old = try? String(contentsOf: file, encoding: .utf8) {
            kept = old.split(separator: "\n").map(String.init)
            tidy(Date())
        }
    }

    /// Can be called from anywhere. The file is written right away, so that a crash doesn't take the last lines along.
    func add(_ text: String) {
        let now = Date()
        queue.async { [self] in
            kept.append(stamp.string(from: now) + "  " + Self.clean(text))
            tidy(now)
            if let file { try? Data(kept.joined(separator: "\n").utf8).write(to: file, options: .atomic) }
        }
    }

    /// Lines start with their time, so the oldest ones come first and compare as text.
    private func tidy(_ now: Date) {
        let oldest = stamp.string(from: now.addingTimeInterval(-age))
        let gone = max(kept.count - most, kept.firstIndex { $0 >= oldest } ?? kept.count)
        if gone > 0 { kept.removeFirst(gone) }
    }

    var lines: [String] { queue.sync { kept } }

    func clear() { queue.sync { kept = []; if let file { try? FileManager.default.removeItem(at: file) } } }

    private static let hidden: [(NSRegularExpression, String)] = [
        (#"\b[a-zA-Z][a-zA-Z0-9+.\-]*://[^\s"')>]+"#, "[link]"),
        (#"[\w.+\-]+@[\w\-]+(\.[\w\-]+)+"#, "[email]"),
        (#"(?<![\d.])\d{1,3}(\.\d{1,3}){3}(?![\d.])(:\d+)?"#, "[address]"),
        (#"(?<![\w:])(?=[0-9a-fA-F:]*::|([0-9a-fA-F]{1,4}:){7})[0-9a-fA-F:]{3,}(%\w+)?"#, "[address]"),
        (#"(?i)\b(username|password|user|pass|token)=[^\s&]+"#, "$1=[hidden]"),
        (#"(?i)\b([a-z0-9\-]+\.)+(com|net|org|tv|io|me|xyz|co|cc|live|top|info|club|pro|online|site|app|dev|local)(:\d+)?\b"#, "[server]"),
    ].compactMap { pattern, with in (try? NSRegularExpression(pattern: pattern)).map { ($0, with) } }

    /// Takes out everything that says where someone is or how they sign in.
    static func clean(_ text: String) -> String {
        var out = text.replacingOccurrences(of: "\n", with: " ")
        for (find, with) in hidden {
            out = find.stringByReplacingMatches(in: out, range: NSRange(out.startIndex..., in: out), withTemplate: with)
        }
        return out
    }

    /// Where a problem can be reported.
    static let report = "https://github.com/KadenFreezie/Thor/issues/new?template=problem.yml"

    /// The page a phone gets, with a button that copies it all and a way to report a problem with it.
    static func page(_ lines: [String]) -> String {
        let text = lines.joined(separator: "\n").replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;")
        return """
        <!doctype html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
        <title>Thor test log</title><style>
        body{margin:0;padding:20px;background:#060606;color:#fff;font:17px -apple-system,system-ui,sans-serif}
        button,a{box-sizing:border-box;display:block;width:100%;text-align:center;text-decoration:none;margin:0 0 12px;padding:18px;border:0;border-radius:28px;background:#fff;color:#000;font:600 19px -apple-system,system-ui,sans-serif}
        textarea{box-sizing:border-box;width:100%;height:70vh;margin-top:16px;padding:14px;border:1px solid #333;border-radius:18px;background:#141414;color:#ddd;font:12px ui-monospace,monospace}
        p{color:#aaa;line-height:1.4}</style></head><body>
        <button id="copy">Copy the log</button>
        <a href="\(report)" target="_blank" rel="noopener">Report a problem</a>
        <p>Copy the log, open the report and paste it there. Reports are public. Addresses, links and logins are left out of the log; channel names are not.</p>
        <textarea id="log" readonly inputmode="none">\n\(text)</textarea>
        <script>
        // The usual way to copy needs a secure page, which this one on the home network is not.
        document.getElementById("copy").onclick = e => {
          const log = document.getElementById("log");
          // An iPhone marks a field that can't be typed in but copies nothing from it, so it can be for this moment.
          // The text is also handed over as the copy happens, and only then does the button say that it worked.
          let given = false;
          const give = c => { c.clipboardData.setData("text/plain", log.value); c.preventDefault(); given = true; };
          document.addEventListener("copy", give);
          log.readOnly = false;
          log.focus(); log.setSelectionRange(0, log.value.length);
          document.execCommand("copy");
          document.removeEventListener("copy", give);
          log.readOnly = true;
          if (given) log.blur();
          e.target.textContent = given ? "Copied. Paste it in the report" : "Hold the text, then Select All and Copy";
        };
        document.getElementById("log").scrollTop = 1e9;
        </script></body></html>
        """
    }
}

func testLog(_ text: String) { TestLog.shared.add(text) }
