import SwiftUI

/// Settings for how things play: the Apple TV's Picture and Sound, what of it means something on a phone.
struct PhonePlaybackSettings: View {
    @Environment(PhoneModel.self) private var model
    @State private var key = OnlineSubtitles.key
    @AppStorage("phoneBackgroundSound") private var background = false
    @AppStorage("phonePip") private var pip = true

    var body: some View {
        @Bindable var model = model
        ThorList {
            Section("Live TV") {
                Picker("Player", selection: $model.preferences.engine) {
                    ForEach(PlayEngine.allCases, id: \.self) { Text($0.name).tag($0) }
                }
                .onChange(of: model.preferences.engine) { _, _ in EngineMemory.forget() }
                Toggle("Pause and rewind", isOn: $model.preferences.rewind)
            }
            Section("Picture") {
                Toggle("Picture in picture when you leave Thor", isOn: $pip)
                Picker("Smooth motion", selection: $model.preferences.player.smoothing) {
                    ForEach(PlayerSettings.Smoothing.allCases, id: \.self) { Text($0.name).tag($0) }
                }
                Picker("Shape", selection: $model.preferences.player.shape) {
                    ForEach(PlayerSettings.Shape.allCases, id: \.self) { Text($0.name).tag($0) }
                }
            }
            Section("Sound") {
                Toggle("Keep playing when you leave Thor", isOn: $background)
                Picker("Language", selection: $model.preferences.player.language) {
                    ForEach(PlayerSettings.Language.allCases, id: \.self) { Text($0.name).tag($0) }
                }
                Picker("Clearer voices", selection: $model.preferences.player.voices) {
                    ForEach(PlayerSettings.Voices.allCases, id: \.self) { Text($0.name).tag($0) }
                }
                Picker("Even loudness", selection: $model.preferences.player.leveling) {
                    ForEach(PlayerSettings.Leveling.allCases, id: \.self) { Text($0.name).tag($0) }
                }
                Picker("Tone (VLC)", selection: $model.preferences.player.tone) {
                    ForEach(PlayerSettings.Tone.allCases, id: \.self) { Text($0.name).tag($0) }
                }
                Picker("Volume boost (VLC)", selection: $model.preferences.player.loudness) {
                    ForEach(PlayerSettings.Loudness.allCases, id: \.self) { Text($0.name).tag($0) }
                }
                Toggle("Surround sound when there is some", isOn: $model.preferences.player.surround)
            }
            Section("Subtitles") {
                Toggle("Subtitles on", isOn: $model.preferences.captions)
                Toggle("Read them aloud", isOn: $model.preferences.player.readAloud)
                Picker("Language", selection: $model.preferences.player.textLanguage) {
                    ForEach(PlayerSettings.Language.allCases, id: \.self) { Text($0.name).tag($0) }
                }
                Picker("Size", selection: $model.preferences.player.textSize) {
                    ForEach(PlayerSettings.TextSize.allCases, id: \.self) { Text($0.name).tag($0) }
                }
                Picker("Color", selection: $model.preferences.player.textStyle) {
                    ForEach(PlayerSettings.TextStyle.allCases, id: \.self) { Text($0.name).tag($0) }
                }
            }
            Section {
                SecureField("OpenSubtitles key", text: $key)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                    .onChange(of: key) { _, new in OnlineSubtitles.key = new }
            } footer: { Text("With your own key, Thor can also find subtitles online. It stays on this device.") }
        }
        .navigationTitle("Picture and Sound")
    }
}

/// Subtitles from the Jellyfin server, or with your key from OpenSubtitles.
struct PhoneSubtitleSearch: View {
    let player: PlayerModel
    @Environment(PhoneModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var language = ""
    @State private var results: [SubtitleSearch.Found]?
    @State private var trouble: String?

    private var wanted: String { language.isEmpty ? player.subtitleLanguage : language }

    var body: some View {
        NavigationStack {
            List {
                Picker("Language", selection: Binding(get: { wanted }, set: { language = $0 })) {
                    ForEach(SubtitleSearch.languages, id: \.self) { code in
                        Text(Locale.current.localizedString(forIdentifier: code) ?? code).tag(code)
                    }
                }
                if let trouble {
                    Text(trouble).foregroundStyle(.secondary)
                } else if results == nil {
                    Text("Looking…").foregroundStyle(.secondary)
                } else if results?.isEmpty == true {
                    Text("None found in this language.").foregroundStyle(.secondary)
                }
                ForEach(results ?? []) { one in
                    Button { fetch(one) } label: {
                        VStack(alignment: .leading) {
                            Text(one.name)
                            Text((one.forDeaf ? "For the hard of hearing · " : "") + "\(one.downloads) downloads").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .navigationTitle("Find Subtitles")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() } }
        }
        .task(id: wanted) { await search() }
    }

    private func search() async {
        results = nil
        trouble = nil
        let item = player.item, language = wanted
        if item.remote != nil {
            let found = await model.jelly.subtitles(item, language: language)
            if Task.isCancelled { return }
            if !found.isEmpty { results = found; return }
        }
        guard !OnlineSubtitles.key.isEmpty, let url = player.subtitleSearch(language: language) else {
            trouble = "With your own OpenSubtitles key, in Settings > Picture and Sound, Thor can look online."
            return
        }
        do {
            let found = try await OnlineSubtitles.search(url)
            if !Task.isCancelled { results = found }
        } catch { if !Task.isCancelled { trouble = error.localizedDescription } }
    }

    private func fetch(_ one: SubtitleSearch.Found) {
        let item = player.item.id, language = wanted
        trouble = nil
        Task {
            do {
                let file = one.server == nil ? try await OnlineSubtitles.fetch(one.id) : try await model.jelly.subtitleFile(one)
                guard player.item.id == item else { return }
                player.show(found: one, at: file, language: language)
                dismiss()
            } catch { trouble = error.localizedDescription }
        }
    }
}
