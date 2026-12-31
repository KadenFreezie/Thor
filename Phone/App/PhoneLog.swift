import SwiftUI

/// Settings > Report a Problem: what Thor did lately, to read, copy or send. The Apple TV's test log.
struct PhoneLog: View {
    @State private var lines: [String] = []
    @State private var copied = false

    var body: some View {
        List {
            Section {
                ShareLink("Send the log", item: all)
                Button(copied ? "Copied" : "Copy the log", systemImage: "doc.on.doc") { UIPasteboard.general.string = all; copied = true }
                if let report = URL(string: TestLog.report) { Link(destination: report) { Label("Report a problem", systemImage: "exclamationmark.bubble") } }
                Button("Clear the log", systemImage: "trash", role: .destructive) { TestLog.shared.clear(); load() }
            } footer: {
                Text("It has no addresses, links or logins in it; channel names are there. Reports are public. It also clears itself: the newest \(TestLog.most) lines stay, for \(TestLog.days) days at most.")
            }
            Section("Newest first") {
                if lines.isEmpty { Text("Nothing yet").foregroundStyle(.secondary) }
                ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                    Text(line).font(.caption2.monospaced()).textSelection(.enabled)
                }
            }
        }
        .navigationTitle("Report a Problem")
        .onAppear(perform: load)
        .refreshable { load() }
    }

    private var all: String { TestLog.shared.lines.joined(separator: "\n") }

    private func load() {
        lines = Array(TestLog.shared.lines.suffix(200).reversed())
        copied = false
    }
}
