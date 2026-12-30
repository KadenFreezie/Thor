import SwiftUI

/// Settings > TV Guide.
struct PhoneGuideSettings: View {
    @Environment(PhoneModel.self) private var model

    var body: some View {
        @Bindable var model = model
        ThorList {
            Picker("Time offset", selection: $model.preferences.guideShift) { hours }
            Picker("Past shows time correction", selection: $model.preferences.archiveShift) { hours }
            Picker("Remind me", selection: $model.preferences.remindEarly) {
                Text("When it starts").tag(0)
                ForEach([1, 5, 10, 15, 30], id: \.self) { Text("\($0) minutes before").tag($0) }
            }
            NavigationLink("Arrange channel groups") { PhoneGroups() }
            if !model.library.reminders.isEmpty {
                Section("Reminders") {
                    ForEach(model.library.reminders) { one in
                        VStack(alignment: .leading) {
                            Text(one.title)
                            Text(one.start.formatted(.dateTime.weekday().month().day().hour().minute())).font(.caption).foregroundStyle(.secondary)
                        }
                        .swipeActions { Button("Remove", role: .destructive) { model.library.toggle(one) } }
                    }
                }
            }
        }
    }

    private var hours: some View {
        ForEach(-12...12, id: \.self) { Text($0 == 0 ? "On time" : ($0 > 0 ? "+\($0) h" : "\($0) h")).tag($0) }
    }
}

/// The order of the channel groups, and which are shown.
struct PhoneGroups: View {
    @Environment(PhoneModel.self) private var model

    var body: some View {
        let groups = model.library.arranged(.live, model.groups)
        ThorList {
            ForEach(groups) { group in
                Toggle(model.library.name(.live, group).name, isOn: Binding(
                    get: { !model.library.isHidden(.live, group: group.id) },
                    set: { model.library.setHidden(!$0, .live, groups: [group.id]) }))
            }
            .onMove { from, to in
                var ids = groups.map(\.id)
                ids.move(fromOffsets: from, toOffset: to)
                model.library.arrange(.live, groups: ids, original: model.groups.map(\.id))
            }
        }
        .toolbar { EditButton() }
        .navigationTitle("Channel Groups")
        .navigationBarTitleDisplayMode(.inline)
        .phoneWash()
    }
}

/// Settings > Connection.
struct PhoneConnection: View {
    @Environment(PhoneModel.self) private var model

    var body: some View {
        @Bindable var model = model
        ThorList {
            Picker("Movies and episodes", selection: $model.preferences.filmEngine) {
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
