import SwiftUI

/// Settings > Profiles and Help > Report a Problem: what Thor did lately, and a code that opens it on a phone to copy.
struct TestLogRows: View {
    @Environment(PhoneSetup.self) private var phone
    @State private var lines: [String] = []

    var body: some View {
        Group {
            PanelHeading(text: "Report a problem with your phone")
            HStack(spacing: 34) {
                PhoneCode(size: 230, page: "log")
                VStack(alignment: .leading, spacing: 12) {
                    Text(phone.note ?? "Scan, copy, report").font(.system(size: 30, weight: .bold))
                    Text("Use the same Wi-Fi. The log never leaves the Apple TV by itself, and has no addresses, links or logins in it.")
                        .font(.system(size: 24)).foregroundStyle(Theme.secondary)
                }
            }
            .padding(.horizontal, 22)
            .padding(.vertical, 14)
            PanelRow(title: "Refresh", icon: "arrow.clockwise") { load() }
            PanelRow(title: "Clear the log", note: "It also clears itself: the newest \(TestLog.most) lines stay, for \(TestLog.days) days at most", icon: "trash") { TestLog.shared.clear(); load() }
            PanelHeading(text: "Newest first")
            // Rows rather than one text, so the remote can scroll through them.
            ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                Button {} label: {
                    Text(line).font(.system(size: 20, weight: .medium, design: .monospaced)).multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(RowStyle(selected: false))
            }
        }
        .onAppear(perform: load)
    }

    private func load() { lines = Array(TestLog.shared.lines.suffix(80).reversed()) }
}
