import SwiftUI

/// Settings > TV Guide.
struct PhoneGuideSettings: View {
    @Environment(PhoneModel.self) private var model
    @State private var link = ""

    var body: some View {
        @Bindable var model = model
        ThorList {
            Picker("Time offset", selection: $model.preferences.guideShift) { hours }
            Picker("Past shows time correction", selection: $model.preferences.archiveShift) { hours }
            Picker("Remind me", selection: $model.preferences.remindEarly) {
                Text("When it starts").tag(0)
                ForEach([1, 5, 10, 15, 30], id: \.self) { Text("\($0) minutes before").tag($0) }
            }
            Picker("Update TV guide", selection: $model.preferences.guideRefresh) {
                ForEach(Refresh.allCases, id: \.self) { Text($0.name).tag($0) }
            }
            NavigationLink("Arrange channel groups") { PhoneGroups(section: .live) }
            Toggle("One entry per channel", isOn: $model.preferences.fold)
            Section {
                TextField("Link to an XMLTV guide", text: $link)
                    .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                    .onSubmit(keep)
            } header: {
                Text("Extra guide")
            } footer: {
                Text("For channels your provider has no guide for. To pick a channel's guide by hand, hold the channel.")
            }
            if !model.library.reminders.isEmpty {
                Section("Reminders") {
                    ForEach(model.library.reminders) { one in
                        VStack(alignment: .leading) {
                            Text(one.title)
                            Text(one.start.dayAndTime).font(.caption).foregroundStyle(.secondary)
                        }
                        .swipeActions { Button("Remove", role: .destructive) { model.library.toggle(one) } }
                    }
                }
            }
        }
        .onAppear { link = model.preferences.extraGuide }
        .onDisappear(perform: keep)
    }

    /// Only a change is written, so that nothing goes to the other devices for merely looking.
    private func keep() {
        let next = link.trimmingCharacters(in: .whitespaces)
        if next != model.preferences.extraGuide { model.preferences.extraGuide = next }
    }

    private var hours: some View {
        ForEach(-12...12, id: \.self) { Text($0 == 0 ? "On time" : ($0 > 0 ? "+\($0) h" : "\($0) h")).tag($0) }
    }
}

/// The order of the categories, and which are shown: channel groups, or those of movies and shows.
struct PhoneGroups: View {
    let section: Catalogue
    @Environment(PhoneModel.self) private var model

    var body: some View {
        let all = model.categories(section)
        let groups = model.library.arranged(section, all)
        ThorList {
            ForEach(groups) { group in
                Toggle(model.library.name(section, group).name, isOn: Binding(
                    get: { !model.library.isHidden(section, group: group.id) },
                    set: { model.library.setHidden(!$0, section, groups: [group.id]) }))
            }
            .onMove { from, to in
                var ids = groups.map(\.id)
                ids.move(fromOffsets: from, toOffset: to)
                model.library.arrange(section, groups: ids, original: all.map(\.id))
            }
        }
        .toolbar { EditButton() }
        .navigationTitle(section == .live ? "Channel Groups" : section == .movies ? "Movie Categories" : "Show Categories")
        .navigationBarTitleDisplayMode(.inline)
        .phoneWash()
    }
}

/// Picking a channel's guide by hand, when the provider's is wrong or missing.
struct PhoneGuideChoice: View {
    let channel: Playable
    @Environment(PhoneModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var words = ""
    @State private var options: [PhoneGuideOption]?

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ThorSearchField(prompt: "Search the guide", text: $words, submit: {})
                    .padding(.horizontal)
                ThorList {
                    Button("Automatic") { take(nil) }
                    if options == nil {
                        Text("Looking…").foregroundStyle(.secondary)
                    } else if options?.isEmpty == true {
                        Text("Nothing found.").foregroundStyle(.secondary)
                    }
                    ForEach(options ?? []) { one in
                        Button { take(one.choice.id) } label: {
                            VStack(alignment: .leading) {
                                Text((model.library.guides[channel.id] == one.choice.id ? "✓ " : "") + one.choice.name)
                                if let now = one.now { Text(now).font(.caption).foregroundStyle(.secondary) }
                            }
                        }
                    }
                }
            }
            .navigationTitle(channel.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() } }
        }
        .task(id: words) {
            let found = await model.guideOptions(for: channel, query: words)
            if !Task.isCancelled { options = found }
        }
    }

    private func take(_ id: String?) {
        model.library.setGuide(id, for: channel)
        dismiss()
    }
}

/// Settings > Connection.
struct PhoneConnection: View {
    @Environment(PhoneModel.self) private var model
    @State private var cleared = false

    var body: some View {
        @Bindable var model = model
        ThorList {
            Picker("Engine for movies and episodes", selection: $model.preferences.filmEngine) {
                ForEach(PlayEngine.allCases, id: \.self) { Text($0.name).tag($0) }
            }
            .onChange(of: model.preferences.filmEngine) { _, _ in EngineMemory.forget() }
            Picker("Buffer", selection: $model.preferences.buffer) {
                ForEach(Buffer.allCases, id: \.self) { Text($0.name).tag($0) }
            }
            Picker("Reconnect", selection: $model.preferences.patience) {
                Text("Automatic").tag(0)
                ForEach([5, 10, 20, 30], id: \.self) { Text("After \($0) s").tag($0) }
            }
            Picker("Live stream format", selection: $model.preferences.format) {
                ForEach(StreamFormat.allCases, id: \.self) { Text($0.name).tag($0) }
            }
            Picker("HLS quality", selection: $model.preferences.player.pieces) {
                ForEach(PlayerSettings.Pieces.allCases, id: \.self) { Text($0.name).tag($0) }
            }
            Button(cleared ? "Failovers cleared" : "Clear failovers (\(EngineMemory.count))") { EngineMemory.forget(); cleared = true }
                .disabled(cleared)
            Section {
                Picker("User-Agent", selection: $model.preferences.agent) {
                    ForEach(Agent.known, id: \.value) { Text($0.name).tag($0.value) }
                    if !Agent.known.contains(where: { $0.value == model.preferences.agent }) { Text("My own").tag(model.preferences.agent) }
                }
            } footer: {
                Text("What your provider is told Thor is. For providers that only let certain apps in.")
            }
        }
    }
}
