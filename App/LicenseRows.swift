import SwiftUI

/// The software by others inside Thor. The texts are in the Licenses folder, which is copied into the app.
enum Licenses {
    static let parts: [(name: String, owner: String, license: String)] = [
        ("VLCKit and VLC", "VideoLAN and the VLC authors", "LGPL 2.1"),
        ("AetherEngine", "Vincent Herbst, changed for Thor", "LGPL 3"),
        ("FFmpeg", "The FFmpeg developers", "LGPL 2.1"),
        ("libzvbi", "Michael H. Schimek and others", "LGPL 2.1"),
        ("dav1d", "VideoLAN and dav1d authors", "BSD"),
        ("libdovi", "quietvoid and contributors", "MIT"),
        ("LibTrueHD", "Rainbaby and contributors, packaged by superuser404notfound", "MIT, Apache 2.0"),
        ("Anime4K", "bloc97", "MIT"),
        ("zimg", "Sekrit-Twc", "WTFPL"),
    ]

    /// Every text on one page, for a phone.
    static func page() -> String {
        let files = (Bundle.main.urls(forResourcesWithExtension: "txt", subdirectory: "Licenses") ?? [])
            .sorted { ($0.lastPathComponent == "NOTICE.txt" ? "" : $0.lastPathComponent) < ($1.lastPathComponent == "NOTICE.txt" ? "" : $1.lastPathComponent) }
        let texts = files.compactMap { file in
            (try? String(contentsOf: file, encoding: .utf8)).map { "<h2>\(file.lastPathComponent)</h2><pre>\(escape($0))</pre>" }
        }
        return """
        <!doctype html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
        <title>Licenses in Thor</title><style>
        body{margin:0;padding:20px;background:#060606;color:#ddd;font:17px -apple-system,system-ui,sans-serif}
        h2{font-size:17px;color:#fff;margin:32px 0 8px}
        pre{white-space:pre-wrap;overflow-wrap:anywhere;font:12px/1.45 ui-monospace,monospace}</style></head><body>
        \(texts.joined(separator: "\n"))
        </body></html>
        """
    }

    private static func escape(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;")
    }
}

/// Settings > Profiles and Help > About Thor > Licenses.
struct LicenseRows: View {
    var body: some View {
        PanelHeading(text: "Software by others in Thor")
        ForEach(Licenses.parts, id: \.name) { part in
            PanelRow(title: part.name, note: "© \(part.owner)", value: part.license) {}
        }
        PanelHeading(text: "Read them on your phone")
        HStack(spacing: 34) {
            PhoneCode(size: 230, page: "licenses")
            VStack(alignment: .leading, spacing: 12) {
                Text("All licenses in full").font(.system(size: 30, weight: .bold))
                Text("Use the same Wi-Fi. The source code of these parts is at github.com/KadenFreezie/Thor, under Releases.")
                    .font(.system(size: 24)).foregroundStyle(Theme.secondary)
            }
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 14)
    }
}
