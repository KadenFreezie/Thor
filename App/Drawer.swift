import SwiftUI

/// The glass panel on the right: settings, or every category of a page.
struct DrawerView: View {
    let drawer: Drawer

    var body: some View {
        ZStack(alignment: .trailing) {
            Color.black.opacity(0.55).ignoresSafeArea()
            Group {
                switch drawer {
                case .settings: SettingsPanel()
                case .categories(let section): CategoryPanel(section: section)
                }
            }
            .frame(width: 800)
            .frame(maxHeight: .infinity)
            .clipShape(RoundedRectangle(cornerRadius: 48, style: .continuous))
            .glassPanel(radius: 48)
            .padding(24)
            .ignoresSafeArea()
            .focusSection()
        }
    }
}

private struct PanelHeading: View {
    let text: String

    var body: some View {
        Text(text.uppercased())
            .font(.system(size: 23, weight: .bold))
            .foregroundStyle(Theme.faint)
            .padding(.leading, 22)
            .padding(.top, 26)
    }
}

private struct PanelRow: View {
    let title: String
    var note: String?
    var value: String?
    var icon: String?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 20) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.system(size: 28, weight: .semibold)).lineLimit(1)
                    if let note { Text(note).font(.system(size: 21, weight: .medium)).opacity(0.6).lineLimit(1) }
                }
                Spacer()
                if let value { Text(value).font(.system(size: 26, weight: .semibold)).opacity(0.75) }
                if let icon { Image(systemName: icon).font(.system(size: 28)) }
            }
        }
        .buttonStyle(RowStyle(selected: true))
    }
}

private func radio(_ on: Bool) -> String { on ? "largecircle.fill.circle" : "circle" }

private struct CategoryPanel: View {
    let section: Catalogue
    @Environment(AppModel.self) private var model
    @State private var categories: [Category] = []
    @FocusState private var focus: String?

    var body: some View {
        let chosen = model.category[section] ?? categories.first?.id
        ScrollViewReader { scroll in
            ScrollView(showsIndicators: false) {
                LazyVStack(alignment: .leading, spacing: 10) {
                    PanelHeading(text: section == .live ? "Channel groups" : section == .movies ? "Movie categories" : "Series categories")
                    ForEach(categories) { category in
                        PanelRow(title: category.name, icon: radio(category.id == chosen)) {
                            model.category[section] = category.id
                            model.drawer = nil
                        }
                        .focused($focus, equals: category.id)
                        .id(category.id)
                    }
                }
                .padding(36)
            }
            .task {
                categories = (try? await model.categories(section)) ?? []
                let start = model.category[section] ?? categories.first?.id
                scroll.scrollTo(start ?? "", anchor: .center)
                focus = start
            }
        }
    }
}

private struct SettingsPanel: View {
    @Environment(AppModel.self) private var model
    @State private var removing = false
    @State private var link = ""

    var body: some View {
        let preferences = model.preferences
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 10) {
                PanelHeading(text: "Guide")
                PanelRow(title: "Refresh guide", note: model.guideStatus, icon: "arrow.clockwise") {
                    Task { await model.loadGuide(force: true) }
                }
                HStack(spacing: 10) {
                    PanelRow(title: "Earlier", icon: "minus") { model.setPreferences { $0.guideShift = max(-12, $0.guideShift - 1) } }
                    Text(preferences.guideShift == 0 ? "On time" : String(format: "%+d h", preferences.guideShift))
                        .font(.system(size: 26, weight: .semibold))
                        .frame(width: 150)
                    PanelRow(title: "Later", icon: "plus") { model.setPreferences { $0.guideShift = min(12, $0.guideShift + 1) } }
                }
                TextField("Extra guide link (XMLTV), optional", text: $link)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .onSubmit {
                        model.setPreferences { $0.extraGuide = link.trimmingCharacters(in: .whitespaces) }
                        Task { await model.loadGuide(force: true) }
                    }
                PanelRow(title: "Preview channels in the guide", value: preferences.preview ? "ON" : "OFF") {
                    model.setPreferences { $0.preview.toggle() }
                }

                PanelHeading(text: "Buffer")
                ForEach(Buffer.allCases, id: \.self) { choice in
                    PanelRow(title: choice.name, note: choice.note, icon: radio(choice == preferences.buffer)) {
                        model.setPreferences { $0.buffer = choice }
                    }
                }

                PanelHeading(text: "Live stream format")
                ForEach(StreamFormat.allCases, id: \.self) { choice in
                    PanelRow(title: choice.name, icon: radio(choice == preferences.format)) {
                        model.setPreferences { $0.format = choice }
                    }
                }

                PanelHeading(text: "Episodes")
                PanelRow(title: "Play the next episode automatically", value: preferences.autoplayNext ? "ON" : "OFF") {
                    model.setPreferences { $0.autoplayNext.toggle() }
                }

                PanelHeading(text: "This playlist")
                VStack(spacing: 14) {
                    line("Provider", model.account?.name ?? "–")
                    line("Username", model.account?.username ?? "–")
                    line("Status", model.info?.status ?? "–")
                    line("Expires", model.info?.expires.map { $0.formatted(date: .long, time: .omitted) } ?? "No end date")
                    line("Streams at once", model.info?.maxConnections.map(String.init) ?? "–")
                }
                .padding(22)
                PanelRow(title: "Reload channels and titles", icon: "arrow.clockwise") { model.clearCaches(); model.drawer = nil }
                PanelRow(title: "Remove this playlist", icon: "trash") { removing = true }

                Text("Playback by VLCKit, © VideoLAN, LGPL 2.1").font(.system(size: 20)).foregroundStyle(Theme.faint).padding(22)
            }
            .padding(36)
        }
        .onAppear { link = model.preferences.extraGuide }
        .alert("Remove this playlist?", isPresented: $removing) {
            Button("Remove", role: .destructive) { model.removePlaylist() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Its login, favorites and resume points are removed from this Apple TV.")
        }
    }

    private func line(_ name: String, _ value: String) -> some View {
        HStack {
            Text(name).foregroundStyle(Theme.secondary)
            Spacer()
            Text(value).fontWeight(.semibold).lineLimit(1)
        }
        .font(.system(size: 25))
    }
}
