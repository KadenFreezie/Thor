import SwiftUI

/// Settings > Profiles and Help > About Thor > Privacy: docs/PRIVACY.md, which is copied into the app, so that both always say the same.
struct PrivacyRows: View {
    private static let parts: [(id: Int, heading: Bool, text: String)] = {
        guard let file = Bundle.main.url(forResource: "PRIVACY", withExtension: "md"), let text = try? String(contentsOf: file, encoding: .utf8) else { return [] }
        return text.components(separatedBy: "\n\n").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
            .enumerated().map { ($0.offset, $0.element.hasPrefix("#"), $0.element.drop { $0 == "#" }.trimmingCharacters(in: .whitespaces)) }
    }()

    var body: some View {
        ForEach(Self.parts, id: \.id) { part in
            if part.heading { PanelHeading(text: part.text) } else {
                // Rows rather than one text, so the remote can scroll through them.
                Button {} label: {
                    Text(part.text).font(.system(size: 26, weight: .medium)).multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(RowStyle(selected: true))
            }
        }
    }
}
