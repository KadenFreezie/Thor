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
                case .about: AboutPanel()
                case .categories(let section): CategoryPanel(section: section)
                case .manage(let section): ManagePanel(section: section)
                case .arrange(let section, let group): ArrangePanel(section: section, group: group)
                case .follow(let path): FollowPanel(league: path.flatMap(League.at)).id(path)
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

struct PanelHeading: View {
    let text: String

    var body: some View {
        Text(text.uppercased())
            .font(.system(size: 23, weight: .bold))
            .foregroundStyle(Theme.faint)
            .padding(.leading, 22)
            .padding(.top, 26)
    }
}

struct PanelRow: View {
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
                    if section == .live {
                        PanelRow(title: "Search the guide", icon: "magnifyingglass") { model.drawer = nil; model.page = .search }
                    }
                    ForEach(categories) { category in
                        PanelRow(title: category.name, icon: radio(category.id == chosen)) {
                            model.category[section] = category.id
                            model.drawer = nil
                        }
                        .focused($focus, equals: category.id)
                        .id(category.id)
                        .contextMenu {
                            Button { model.drawer = .arrange(section, nil) } label: { Label("Change the order", systemImage: "arrow.up.arrow.down") }
                            if section == .live {
                                Button { model.drawer = .arrange(section, category) } label: { Label("Arrange its channels", systemImage: "list.number") }
                            }
                            if category.id != AppModel.favoritesGroup.id, !model.profile.kids {
                                Button { hide(category) } label: { Label("Hide this group", systemImage: "eye.slash") }
                            }
                        }
                    }
                    if !model.profile.kids {
                        PanelRow(title: "Change the order", icon: "arrow.up.arrow.down") { model.drawer = .arrange(section, nil) }
                            .padding(.top, 16)
                        PanelRow(title: section == .live ? "Hide groups and channels" : "Hide categories", icon: "eye.slash") {
                            model.drawer = .manage(section)
                        }
                    }
                }
                .padding(36)
            }
            .task {
                categories = (try? await model.groups(section)) ?? []
                let start = model.category[section] ?? categories.first?.id
                scroll.scrollTo(start ?? "", anchor: .center)
                focus = start
            }
        }
    }

    private func hide(_ category: Category) {
        model.setHidden(true, section, groups: [category.id])
        categories.removeAll { $0.id == category.id }
    }
}

/// Click a row to pick it up, move it with up and down, click again to drop it.
private struct ArrangePanel: View {
    let section: Catalogue
    /// Nil to arrange the categories themselves.
    let group: Category?
    @Environment(AppModel.self) private var model
    @State private var rows: [Row] = []
    @State private var held: String?
    @State private var changed = false

    struct Row: Identifiable, Equatable { let id: String; let title: String }

    var body: some View {
        ScrollViewReader { scroll in
            ScrollView(showsIndicators: false) {
                LazyVStack(alignment: .leading, spacing: 10) {
                    PanelHeading(text: group?.name ?? "Change the order")
                    Text("Click to pick up, move up or down, click to drop. Hold for top or bottom.")
                        .font(.system(size: 22)).foregroundStyle(Theme.faint).padding(.horizontal, 22).padding(.bottom, 8)
                    ForEach(rows) { row in
                        PanelRow(title: row.title, icon: held == row.id ? "arrow.up.and.down" : "line.3.horizontal") {
                            held = held == row.id ? nil : row.id
                            if held == nil { save() }
                        }
                        .scaleEffect(held == row.id ? 1.03 : 1)
                        .opacity(held == nil || held == row.id ? 1 : 0.45)
                        // With the others switched off, up and down have nowhere to go and move the row instead.
                        .disabled(held != nil && held != row.id)
                        .onMoveCommand { move(row.id, $0) { scroll.scrollTo(row.id, anchor: .center) } }
                        .contextMenu {
                            Button { place(row.id, at: 0) } label: { Label("Move to the top", systemImage: "arrow.up.to.line") }
                            Button { place(row.id, at: rows.count - 1) } label: { Label("Move to the bottom", systemImage: "arrow.down.to.line") }
                        }
                        .id(row.id)
                    }
                }
                .padding(36)
            }
        }
        .animation(Theme.spring, value: rows)
        .task {
            if let group {
                rows = ((try? await model.channels(group.id)) ?? []).map { Row(id: $0.id, title: $0.title) }
            } else {
                rows = ((try? await model.groups(section)) ?? []).filter { $0.id != AppModel.favoritesGroup.id }.map { Row(id: $0.id, title: $0.name) }
            }
        }
        .onDisappear(perform: save)
    }

    private func move(_ id: String, _ direction: MoveCommandDirection, follow: () -> Void) {
        guard held == id, let at = rows.firstIndex(where: { $0.id == id }) else { return }
        let to = direction == .up ? at - 1 : direction == .down ? at + 1 : at
        guard to != at, rows.indices.contains(to) else { return }
        rows.swapAt(at, to)
        changed = true
        follow()
    }

    private func place(_ id: String, at to: Int) {
        guard let at = rows.firstIndex(where: { $0.id == id }) else { return }
        rows.insert(rows.remove(at: at), at: to)
        changed = true
        save()
    }

    private func save() {
        guard changed else { return }
        changed = false
        if let group { model.arrange(channels: rows.map(\.id), in: group.id) } else { model.arrange(section, groups: rows.map(\.id)) }
    }
}

/// One switch per category, and a way back for hidden channels.
private struct ManagePanel: View {
    let section: Catalogue
    @Environment(AppModel.self) private var model
    @State private var categories: [Category] = []

    var body: some View {
        let hidden = model.library.hiddenChannels
        ScrollView(showsIndicators: false) {
            LazyVStack(alignment: .leading, spacing: 10) {
                PanelHeading(text: section == .live ? "Show these groups" : "Show these categories")
                HStack(spacing: 10) {
                    PanelRow(title: "Show all", icon: "eye") { model.setHidden(false, section, groups: categories.map(\.id)) }
                    PanelRow(title: "Hide all", icon: "eye.slash") { model.setHidden(true, section, groups: categories.map(\.id)) }
                }
                ForEach(categories) { category in
                    let off = model.library.isHidden(section, group: category.id)
                    PanelRow(title: category.name, value: off ? "Hidden" : nil, icon: off ? "circle" : "checkmark.circle.fill") {
                        model.setHidden(!off, section, groups: [category.id])
                    }
                    .opacity(off ? 0.6 : 1)
                }
                if section == .live, !hidden.isEmpty {
                    PanelHeading(text: "Hidden channels")
                    ForEach(hidden) { channel in
                        PanelRow(title: channel.title, value: "Show", icon: "eye") { model.setHidden(false, channel: channel) }
                    }
                }
                Text(section == .live
                     ? "Hidden groups and channels also stay out of search, Home and Sports. To hide one channel, hold the click on it in the guide."
                     : "Hidden categories also stay out of search and Home.")
                    .font(.system(size: 22))
                    .foregroundStyle(Theme.faint)
                    .padding(22)
            }
            .padding(36)
        }
        .task { categories = (try? await model.categories(section)) ?? [] }
    }
}

/// Leagues first; opening one lists its teams.
private struct FollowPanel: View {
    let league: League?
    @Environment(AppModel.self) private var model
    @Environment(SportsModel.self) private var sports
    @State private var teams: [Team] = []
    @State private var failed = false

    var body: some View {
        ScrollView(showsIndicators: false) {
            LazyVStack(alignment: .leading, spacing: 10) {
                if let league {
                    let whole = sports.choices.leagues.contains(league.path)
                    PanelHeading(text: league.name)
                    PanelRow(title: "Every \(league.name) game", icon: whole ? "star.fill" : "star") { sports.edit { $0.toggle(league: league.path) } }
                    if !teams.isEmpty { PanelHeading(text: "Teams") }
                    ForEach(teams) { team in
                        TeamRow(team: team, on: sports.choices.follows(team)) { sports.edit { $0.toggle(team) } }
                    }
                    if league.style == .teams, teams.isEmpty {
                        if failed {
                            Text("The team list can't be reached right now.").font(.system(size: 26)).foregroundStyle(Theme.secondary).padding(22)
                        } else {
                            ProgressView().frame(maxWidth: .infinity).padding(60)
                        }
                    }
                } else {
                    if !sports.choices.teams.isEmpty {
                        PanelHeading(text: "Your teams")
                        ForEach(sports.choices.teams) { team in
                            TeamRow(team: team, on: true) { sports.edit { $0.toggle(team) } }
                        }
                    }
                    PanelHeading(text: "Leagues")
                    ForEach(League.all) { item in
                        PanelRow(title: item.name, note: sports.choices.leagues.contains(item.path) ? "Following every game" : nil,
                                 icon: "chevron.right") { model.drawer = .follow(item.path) }
                    }
                }
            }
            .padding(36)
        }
        .task {
            guard let league, league.style == .teams else { return }
            do { teams = try await sports.teams(league) } catch { failed = !Task.isCancelled }
        }
    }

    private struct TeamRow: View {
        let team: Team
        let on: Bool
        let action: () -> Void

        var body: some View {
            Button(action: action) {
                HStack(spacing: 20) {
                    TeamLogo(team: team, size: 50)
                    Text(team.name).font(.system(size: 28, weight: .semibold)).lineLimit(1)
                    Spacer(minLength: 0)
                    Image(systemName: on ? "star.fill" : "star").font(.system(size: 26))
                }
            }
            .buttonStyle(RowStyle(selected: true))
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
                    .fieldBase()
                    .onSubmit {
                        model.setPreferences { $0.extraGuide = link.trimmingCharacters(in: .whitespaces) }
                        Task { await model.loadGuide(force: true) }
                    }
                PanelRow(title: "Preview channels in the guide", value: preferences.preview ? "ON" : "OFF") {
                    model.setPreferences { $0.preview.toggle() }
                }

                PanelHeading(text: "People and phone")
                PanelRow(title: "Set up from your phone", note: "Logins, profiles, photos and the kids PIN", icon: "iphone") { model.settingUp = true }
                PanelRow(title: "Show on the home screen", note: model.homeRowWorks == false ? "This signing certificate doesn't allow it" : "Channels and games above your apps",
                         value: preferences.homeRow ? "ON" : "OFF") { model.setPreferences { $0.homeRow.toggle() } }

                PanelHeading(text: "Player")
                PanelRow(title: "Live scores over the picture", value: preferences.scores.name) { model.setPreferences { $0.scores = $0.scores.next } }
                PanelRow(title: "Preferred language", note: "Sound and subtitles, when a stream has several", value: preferences.player.language.name) {
                    model.setPlayer { $0.language = $0.language.next }
                }

                PanelHeading(text: "Your channels")
                PanelRow(title: "Order of the groups", icon: "chevron.right") { model.drawer = .arrange(.live, nil) }
                PanelRow(title: "TV groups and channels", icon: "chevron.right") { model.drawer = .manage(.live) }
                PanelRow(title: "Movies", value: preferences.movies ? "ON" : "OFF") { model.setPreferences { $0.movies.toggle() } }
                if preferences.movies {
                    PanelRow(title: "Movie categories", icon: "chevron.right") { model.drawer = .manage(.movies) }
                }
                PanelRow(title: "Series", value: preferences.series ? "ON" : "OFF") { model.setPreferences { $0.series.toggle() } }
                if preferences.series {
                    PanelRow(title: "Series categories", icon: "chevron.right") { model.drawer = .manage(.series) }
                    PanelRow(title: "Play the next episode automatically", value: preferences.autoplayNext ? "ON" : "OFF") {
                        model.setPreferences { $0.autoplayNext.toggle() }
                    }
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
                PanelRow(title: "Add another playlist", icon: "plus") { model.addingPlaylist = true }
                PanelRow(title: "Remove this playlist", icon: "trash") { removing = true }

                PanelHeading(text: "About")
                Button { model.drawer = .about } label: {
                    HStack(spacing: 24) {
                        MakerFace(size: 84)
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Made by Kaden Ward").font(.system(size: 28, weight: .semibold))
                            Text("About Thor").font(.system(size: 21, weight: .medium)).opacity(0.6)
                        }
                        Spacer()
                        Image(systemName: "chevron.right").font(.system(size: 28))
                    }
                }
                .buttonStyle(RowStyle(selected: true))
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
