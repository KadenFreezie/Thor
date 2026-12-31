import SwiftUI
import ThorEngine

/// Who made it, what it is built with, and your privacy: the Apple TV's About Thor.
struct PhoneAbout: View {
    @State private var frames: [UIImage]?

    var body: some View {
        List {
            Section {
                VStack(spacing: 10) {
                    ZStack {
                        Color(white: 0.12)
                        if let frames { MovingImage(frames: frames, step: 7.63 / 92) }
                    }
                    .frame(width: 110, height: 110)
                    .clipShape(Circle())
                    .accessibilityHidden(true)
                    Text("Thor \(PhoneModel.version)").font(.title2.bold())
                    Text("Built by Kaden Ward").foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
            }
            .listRowBackground(Color.clear)
            Section("Built with") {
                row("VLCKit", "Playback. © VideoLAN, LGPL 2.1")
                row("AetherEngine \(EnginePlayer.version)", "Playback. © Vincent Herbst, LGPL 3. Uses FFmpeg")
                row("TheSportsDB", "Scores and schedules")
                row("TheIntroDB", "When intros and credits are")
                row("TVmaze", "Calendar, missing episode and cast pictures. tvmaze.com, CC BY-SA")
                row("Trakt", "Cast pictures")
            }
            Section {
                NavigationLink("Privacy") { PhonePrivacy() }
                NavigationLink("Licenses") { PhoneLicenses() }
            }
        }
        .navigationTitle("About Thor")
        .task {
            guard frames == nil, let file = Bundle.main.url(forResource: "about", withExtension: "jpg") else { return }
            frames = await Task.detached { (try? Data(contentsOf: file)).flatMap(ProfilePhoto.frames) }.value
        }
    }

    private func row(_ name: String, _ note: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(name)
            Text(note).font(.caption).foregroundStyle(.secondary)
        }
    }
}

/// docs/PRIVACY.md, which is copied into the app.
struct PhonePrivacy: View {
    private static let parts: [String] = {
        guard let file = Bundle.main.url(forResource: "PRIVACY", withExtension: "md"), let text = try? String(contentsOf: file, encoding: .utf8) else { return [] }
        return text.components(separatedBy: "\n\n").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
    }()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                ForEach(Array(Self.parts.enumerated()), id: \.offset) { _, part in
                    if part.hasPrefix("#") {
                        Text(part.drop { $0 == "#" }.trimmingCharacters(in: .whitespaces)).font(.headline)
                    } else {
                        Text(part).font(.subheadline)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
        }
        .navigationTitle("Privacy")
    }
}

/// A newer build than this one, if GitHub has it. It has to be signed and installed by hand, as this one was.
struct UpdateRow: View {
    @State private var newer: (number: Int, link: URL)?

    var body: some View {
        Group {
            if let newer { Link("Build \(newer.number) is out · Download", destination: newer.link) }
        }
        .task { newer = await Self.look() }
    }

    private static func look() async -> (number: Int, link: URL)? {
        struct Release: Decodable { let tag_name: String }
        guard let running = Int(PhoneModel.version.split(separator: ".").last ?? ""),
              let url = URL(string: "https://api.github.com/repos/KadenFreezie/Thor/releases?per_page=40"),
              let answer = try? await URLSession.shared.data(from: url),
              let all = try? JSONDecoder().decode([Release].self, from: answer.0) else { return nil }
        let numbers = all.compactMap { one in one.tag_name.hasPrefix("phone-") ? Int(one.tag_name.dropFirst(6)) : nil }
        guard let top = numbers.max(), top > running,
              let link = URL(string: "https://github.com/KadenFreezie/Thor/releases/download/phone-\(top)/ThorPhone.ipa") else { return nil }
        return (top, link)
    }
}

/// What changed in the last builds, from their releases on GitHub.
struct PhoneNews: View {
    @State private var builds: [(number: Int, notes: [String])]?

    var body: some View {
        ThorList {
            if let builds {
                if builds.isEmpty { Text("Nothing to show.").foregroundStyle(.secondary) }
                ForEach(builds, id: \.number) { build in
                    Section("Build \(build.number)") {
                        ForEach(Array(build.notes.enumerated()), id: \.offset) { Text($0.element) }
                    }
                }
            } else {
                Text("Looking…").foregroundStyle(.secondary)
            }
        }
        .navigationTitle("What's New")
        .navigationBarTitleDisplayMode(.inline)
        .task { builds = await Self.look() }
    }

    private static func look() async -> [(number: Int, notes: [String])] {
        struct Release: Decodable { let tag_name: String; let body: String? }
        guard let url = URL(string: "https://api.github.com/repos/KadenFreezie/Thor/releases?per_page=60"),
              let answer = try? await URLSession.shared.data(from: url),
              let all = try? JSONDecoder().decode([Release].self, from: answer.0) else { return [] }
        return all.compactMap { one -> (number: Int, notes: [String])? in
            guard one.tag_name.hasPrefix("phone-"), let number = Int(one.tag_name.dropFirst(6)) else { return nil }
            let notes = (one.body ?? "").split(whereSeparator: \.isNewline).filter { $0.hasPrefix("- ") }.map { String($0.dropFirst(2)) }
            return notes.isEmpty ? nil : (number, notes)
        }
        .sorted { $0.number > $1.number }
    }
}
