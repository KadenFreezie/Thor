import SwiftUI

/// Settings for how things play: the Apple TV's Picture and Sound, what of it means something on a phone.
struct PhonePlaybackSettings: View {
    @Environment(PhoneModel.self) private var model
    @AppStorage("phoneBackgroundSound") private var background = false
    @AppStorage("phonePip") private var pip = true

    var body: some View {
        @Bindable var model = model
        ThorList {
            Section("Live TV") {
                Picker("Engine for live channels", selection: $model.preferences.engine) {
                    ForEach(PlayEngine.allCases, id: \.self) { Text($0.name).tag($0) }
                }
                .onChange(of: model.preferences.engine) { _, _ in EngineMemory.forget() }
                Toggle("Pause and rewind live TV", isOn: $model.preferences.rewind)
            }
            Section("Picture") {
                Toggle("Picture in picture when you leave Thor", isOn: $pip)
                Picker("Smooth motion", selection: $model.preferences.player.smoothing) {
                    ForEach(PlayerSettings.Smoothing.allCases, id: \.self) { Text($0.name).tag($0) }
                }
                Picker("Aspect ratio", selection: $model.preferences.player.shape) {
                    ForEach(PlayerSettings.Shape.allCases, id: \.self) { Text($0.name).tag($0) }
                }
            }
            Section {
                Picker("Upscale", selection: $model.preferences.player.upscale) {
                    ForEach(PlayerSettings.Upscale.allCases, id: \.self) { Text($0.name).tag($0) }
                }
                Picker("Look", selection: $model.preferences.player.look) {
                    ForEach(PlayerSettings.Look.allCases, id: \.self) { Text($0.name).tag($0) }
                }
                steps("Brightness", $model.preferences.player.brightness)
                steps("Contrast", $model.preferences.player.contrast)
                steps("Color", $model.preferences.player.color)
                Button("Reset picture") { model.preferences.player.resetPicture() }
            } header: {
                Text("Picture colors")
            } footer: {
                Text("Upscale is for live channels in SD and 720p, with AetherEngine. Look, brightness, contrast and color are VLC's.")
            }
            Section("Sound") {
                Toggle("Keep playing when you leave Thor", isOn: $background)
                Picker("Preferred audio language", selection: $model.preferences.player.language) {
                    ForEach(PlayerSettings.Language.allCases, id: \.self) { Text($0.name).tag($0) }
                }
                Picker("Clearer voices", selection: $model.preferences.player.voices) {
                    ForEach(PlayerSettings.Voices.allCases, id: \.self) { Text($0.name).tag($0) }
                }
                Picker("Volume leveling", selection: $model.preferences.player.leveling) {
                    ForEach(PlayerSettings.Leveling.allCases, id: \.self) { Text($0.name).tag($0) }
                }
                Picker("Tone", selection: $model.preferences.player.tone) {
                    ForEach(PlayerSettings.Tone.allCases, id: \.self) { Text($0.name).tag($0) }
                }
                Picker("Volume boost", selection: $model.preferences.player.loudness) {
                    ForEach(PlayerSettings.Loudness.allCases, id: \.self) { Text($0.name).tag($0) }
                }
                Toggle("Surround by default", isOn: $model.preferences.player.surround)
                Picker("Audio delay", selection: $model.preferences.player.soundDelay) {
                    ForEach(Set(PlayerSettings.delays + [model.preferences.player.soundDelay]).sorted(), id: \.self) { Text(PlayerSettings.delay($0)).tag($0) }
                }
            }
            Section("Subtitles") {
                Toggle("Subtitles by default", isOn: $model.preferences.captions)
                Toggle("Read subtitles aloud", isOn: $model.preferences.player.readAloud)
                Toggle("Softer subtitles in HDR", isOn: $model.preferences.player.softText)
                Picker("Preferred subtitle language", selection: $model.preferences.player.textLanguage) {
                    ForEach(PlayerSettings.Language.allCases, id: \.self) { Text($0.name).tag($0) }
                }
                Picker("Subtitle size", selection: $model.preferences.player.textSize) {
                    ForEach(PlayerSettings.TextSize.allCases, id: \.self) { Text($0.name).tag($0) }
                }
                Picker("Subtitle style", selection: $model.preferences.player.textStyle) {
                    ForEach(PlayerSettings.TextStyle.allCases, id: \.self) { Text($0.name).tag($0) }
                }
            }
        }
        .navigationTitle("Picture and Sound")
    }

    private func steps(_ name: String, _ value: Binding<Int>) -> some View {
        Picker(name, selection: value) {
            ForEach(-2...2, id: \.self) { Text(PlayerSettings.step($0)).tag($0) }
        }
    }
}
