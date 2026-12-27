import SwiftUI

extension AppModel {
    static var version: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0" }

    /// Asks GitHub whether there is a newer Thor. It can't install one: that is the sideloading tool's job.
    func lookForNewVersion() async {
        guard !Demo.isOn, let url = URL(string: "https://api.github.com/repos/KadenFreezie/Thor/releases?per_page=20") else { return }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        guard let (data, response) = try? await URLSession.shared.data(for: request), (response as? HTTPURLResponse)?.statusCode == 200 else { return }
        newVersion = NewVersion.parse(data, running: Self.version)
        versionNotes = NewVersion.notes(data, for: Self.version)
    }
}

/// Settings > What's New.
struct NewVersionRows: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if let new = model.newVersion {
            PanelHeading(text: "Thor \(new.name) is out")
            notes(new.notes)
            Text("You have \(AppModel.version). Install the new one with atvloadly, over this one. Nothing is lost.")
                .font(.system(size: 24, weight: .medium)).foregroundStyle(Theme.faint)
                .padding(.horizontal, 34).padding(.top, 14)
        } else {
            PanelHeading(text: "Thor \(AppModel.version) is the latest")
            notes(model.versionNotes)
        }
    }

    // Rows rather than one text, so the remote can scroll through them.
    @ViewBuilder private func notes(_ list: [String]) -> some View {
        if list.isEmpty { PanelRow(title: "Small improvements") {} }
        ForEach(Array(list.enumerated()), id: \.offset) { _, note in
            Button {} label: {
                Text(note).font(.system(size: 26, weight: .medium)).multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(RowStyle(selected: true))
        }
    }
}
