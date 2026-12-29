import SwiftUI

extension AppModel {
    static var version: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0" }

    /// Installed by Apple, through TestFlight or the App Store, which bring new versions themselves.
    /// Every other way of signing leaves this file in the app.
    static let isFromApple = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision") == nil

    /// Asks GitHub whether there is a newer Thor. It can't install one: no Apple TV app can sign or install anything.
    func lookForNewVersion() async {
        guard !Demo.isOn, let url = URL(string: "https://api.github.com/repos/KadenFreezie/Thor/releases?per_page=100") else { return }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        guard let (data, response) = try? await URLSession.shared.data(for: request), (response as? HTTPURLResponse)?.statusCode == 200 else { return }
        if !Self.isFromApple { newVersion = NewVersion.parse(data, running: Self.version) }
        versionNotes = NewVersion.notes(data, for: Self.version)
    }
}

/// Settings > Profiles and Help > What's New.
struct NewVersionRows: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if let new = model.newVersion {
            PanelHeading(text: "Thor \(new.name) is out")
            UpdateCode(name: new.name)
            notes(new.notes)
        } else {
            PanelHeading(text: AppModel.isFromApple ? "New in Thor \(AppModel.version)" : "Thor \(AppModel.version) is the latest")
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

/// Hands the new version to a phone, which can do what the Apple TV can't: sign it and send it back here.
private struct UpdateCode: View {
    let name: String

    var body: some View {
        HStack(spacing: 34) {
            if let code = PhoneCode.draw("https://github.com/KadenFreezie/Thor/releases/download/v\(name)/Thor.ipa") {
                Image(uiImage: code).interpolation(.none).resizable().aspectRatio(contentMode: .fit).padding(16)
                    .frame(width: 230, height: 230)
                    .background(Color.white, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .accessibilityLabel("Code for downloading Thor \(name) to your phone")
            }
            VStack(alignment: .leading, spacing: 12) {
                Text("Update from your phone").font(.system(size: 30, weight: .bold))
                Text("Point its camera at the code and download Thor. Open the file in FlareStore, or the app you sign with, and install it to this Apple TV.")
                    .font(.system(size: 24)).foregroundStyle(Theme.secondary)
                Text("You have \(AppModel.version). It goes over that one, and nothing is lost.")
                    .font(.system(size: 22)).foregroundStyle(Theme.faint)
            }
            Spacer(minLength: 0)
        }
        .padding(26)
        .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 42, style: .continuous))
        .padding(.bottom, 14)
    }
}
