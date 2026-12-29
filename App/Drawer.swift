import SwiftUI

/// The glass panel on the right: the categories of a page, and what can be done with them.
struct DrawerView: View {
    let drawer: Drawer
    /// The league opened last, for the way back to the list.
    @State private var league: String?

    var body: some View {
        ZStack(alignment: .trailing) {
            Color.black.opacity(0.55).ignoresSafeArea()
            Group {
                switch drawer {
                case .categories(let section): CategoryPanel(section: section)
                case .manage(let section): ManagePanel(section: section)
                case .arrange(let section, let group, let start): ArrangePanel(section: section, group: group, start: start)
                case .follow(let path): FollowPanel(league: path.flatMap(League.at), last: $league).id(path)
                case .leagues(let sport): LeagueList(sport: sport, grabs: true)
                case .guide(let channel): GuidePickPanel(channel: channel)
                case .versions(let channel): VersionPanel(channel: channel)
                case .files(let item): FilePanel(item: item)
                case .past(let channel): PastPanel(channel: channel)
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
    @Environment(\.sought) private var sought
    @Environment(\.helpLine) private var help
    @FocusState private var here: Bool

    var body: some View {
        Button(action: action) {
            HStack(spacing: 20) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.system(size: 28, weight: .semibold)).lineLimit(1)
                    if let note, help == nil { Text(note).font(.system(size: 21, weight: .medium)).opacity(0.6).lineLimit(1) }
                }
                Spacer()
                if let value { Text(value).font(.system(size: 26, weight: .semibold)).opacity(0.75) }
                if let icon { MovingSymbol(icon).font(.system(size: 28)) }
            }
        }
        .buttonStyle(RowStyle(selected: true))
        .focused($here)
        .onChange(of: here ? note ?? "" : nil) { _, words in if let words { help?.text = words } }
        .task(id: sought) {
            guard sought == title else { return }
            // Once the list is on screen. It scrolls to the row by itself.
            try? await Task.sleep(for: .milliseconds(150))
            if !Task.isCancelled { here = true }
        }
    }
}

func radio(_ on: Bool) -> String { on ? "largecircle.fill.circle" : "circle" }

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
                    PanelHeading(text: section == .live ? "Channel groups" : section == .movies ? "Movie categories" : "TV show categories")
                    if section == .live {
                        PanelRow(title: "Search the guide", icon: "magnifyingglass") { model.drawer = nil; model.page = .search }
                    }
                    if !model.profile.kids {
                        HStack(spacing: 10) {
                            PanelRow(title: "Reorder", icon: "arrow.up.arrow.down") { model.drawer = .arrange(section, nil) }
                            PanelRow(title: section == .live ? "Hide groups" : "Hide", icon: "eye.slash") { model.drawer = .manage(section) }
                        }
                        .padding(.bottom, 16)
                    }
                    ForEach(categories) { category in
                        PanelRow(title: category.name, icon: radio(category.id == chosen)) {
                            model.category[section] = category.id
                            model.drawer = nil
                        }
                        .focused($focus, equals: category.id)
                        .id(category.id)
                        .contextMenu {
                            if category.id != AppModel.favoritesGroup.id {
                                Button { model.drawer = .arrange(section, nil, at: category.id) } label: { Label("Move this group", systemImage: "arrow.up.arrow.down") }
                            }
                            if section == .live {
                                Button { model.drawer = .arrange(section, category) } label: { Label("Arrange its channels", systemImage: "list.number") }
                            }
                            if category.id != AppModel.favoritesGroup.id, !model.profile.kids {
                                Button { hide(category) } label: { Label("Hide this group", systemImage: "eye.slash") }
                            }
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

/// Click a row to pick it up, and it follows the highlight until the next click.
/// The rows stand for places in the list, not for what is in them. So the highlight moves as in any other list, fast swipes
/// and scrolling included, and only the names change places.
struct ArrangePanel: View {
    let section: Catalogue
    /// Nil to arrange the categories themselves.
    let group: Category?
    /// Opens with this one picked up.
    var start: String?
    @Environment(AppModel.self) private var model
    @State private var list = Arranging<Row>()
    @FocusState private var slot: Int?

    struct Row { let id: String; let title: String }

    var body: some View {
        ScrollViewReader { scroll in
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 10) {
                    PanelHeading(text: group?.name ?? "Change the order")
                    Text(list.held == nil ? "Click picks a row up. Play/Pause sends it to the top." : "Up and down move it. Click drops it, Back cancels.")
                        .font(.system(size: 22)).foregroundStyle(Theme.faint).lineLimit(1).padding(.leading, 22)
                }
                .padding(.horizontal, 36)
                .padding(.top, 20)
                ScrollView(showsIndicators: false) {
                    LazyVStack(alignment: .leading, spacing: 10) {
                        ForEach(list.rows.indices, id: \.self) { i in
                            let held = list.held == i
                            PanelRow(title: list.rows[i].title, value: held ? "\(i + 1) of \(list.rows.count)" : nil,
                                     icon: held ? "arrow.up.and.down" : "line.3.horizontal") { click(i) }
                                .focused($slot, equals: i)
                                .scaleEffect(held ? 1.02 : 1)
                                .opacity(list.held == nil || held ? 1 : 0.55)
                                .contextMenu {
                                    Button { place(i, at: 0) } label: { Label("Move to the top", systemImage: "arrow.up.to.line") }
                                    Button { place(i, at: list.rows.count - 1) } label: { Label("Move to the bottom", systemImage: "arrow.down.to.line") }
                                }
                                .id(i)
                        }
                    }
                    .padding(36)
                }
            }
            .onChange(of: slot) { _, now in if let now { list.carry(to: now) } }
            .onPlayPauseCommand {
                guard let slot else { return }
                list.drop()
                list.send(slot)
                save()
            }
            // Only while a row is picked up. Otherwise Back closes the panel, as everywhere.
            .onExitCommand(perform: list.held == nil ? nil : {
                guard let origin = list.putBack() else { return }
                save()
                Task { await highlight(origin, scroll) }
            })
            .task {
                if let group {
                    list = Arranging(((try? await model.channels(group.id)) ?? []).map { Row(id: $0.id, title: $0.title) })
                } else {
                    list = Arranging(((try? await model.groups(section)) ?? []).filter { $0.id != AppModel.favoritesGroup.id }.map { Row(id: $0.id, title: $0.name) })
                }
                guard let start, let at = list.rows.firstIndex(where: { $0.id == start }) else { return }
                await highlight(at, scroll)
                if slot == at, list.held == nil { list.pick(at) }
            }
        }
        .onDisappear(perform: save)
    }

    /// The menu this may have been opened from takes a moment to let go of the highlight.
    private func highlight(_ at: Int, _ scroll: ScrollViewProxy) async {
        scroll.scrollTo(at, anchor: .center)
        for wait in [60, 200, 300, 300] {
            slot = at
            try? await Task.sleep(for: .milliseconds(wait))
            if Task.isCancelled || slot == at && wait > 60 { return }
        }
    }

    private func click(_ i: Int) {
        if list.held == nil { list.pick(i) } else { list.drop(); save() }
    }

    private func place(_ i: Int, at to: Int) {
        list.drop()
        list.move(i, to: to)
        save()
    }

    private func save() {
        guard list.changed else { return }
        list.saved()
        let ids = list.rows.map(\.id)
        if let group { model.arrange(channels: ids, in: group.id) } else { model.arrange(section, groups: ids) }
    }
}

/// One switch per category, and a way back for hidden channels.
struct ManagePanel: View {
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

/// The copies behind one entry, and which of them it plays.
private struct VersionPanel: View {
    let channel: Playable
    @Environment(AppModel.self) private var model
    @FocusState private var focus: String?

    var body: some View {
        let all = model.versions(of: channel), picked = model.library.picks.first { pick in all.contains { $0.id == pick.id } }
        ScrollView(showsIndicators: false) {
            LazyVStack(alignment: .leading, spacing: 10) {
                PanelHeading(text: "Versions of \(channel.title)")
                PanelRow(title: "Automatic", note: "The sharpest one here", icon: radio(picked == nil)) { model.pick(nil, of: channel); model.drawer = nil }
                    .focused($focus, equals: "auto")
                ForEach(all) { one in
                    PanelRow(title: one.title, note: model.place(of: one), value: Quality.of(one.title), icon: radio(picked?.id == one.id)) {
                        model.pick(one, of: channel)
                        model.drawer = nil
                    }
                    .focused($focus, equals: one.id)
                }
                PanelRow(title: "Split this channel", note: "Lists every copy on its own again", icon: "square.stack.3d.up.slash") { model.split(channel); model.drawer = nil }
                    .padding(.top, 16)
                Text("If a version stops working while you watch, Thor tries the next one.")
                    .font(.system(size: 22)).foregroundStyle(Theme.faint).padding(22)
            }
            .padding(36)
        }
        .onAppear { focus = picked?.id ?? "auto" }
        .task { await model.findCopies() }
    }
}

/// The versions a Jellyfin server has of a movie or episode. Clicking one plays it.
private struct FilePanel: View {
    let item: Playable
    @Environment(AppModel.self) private var model
    @State private var sources: [JellyfinSource]?
    @State private var trouble: String?
    @FocusState private var focus: String?

    var body: some View {
        let picked = model.jelly.picked(item)
        ScrollView(showsIndicators: false) {
            LazyVStack(alignment: .leading, spacing: 10) {
                PanelHeading(text: "Versions of \(item.title)")
                if let place = item.subtitle, item.kind == .episode { Text(place).font(.system(size: 24)).foregroundStyle(Theme.secondary).padding(.leading, 22) }
                if let sources {
                    ForEach(sources) { one in
                        let facts = one.facts
                        PanelRow(title: one.name, note: facts.isEmpty ? one.about : facts, icon: radio(one.id == (picked ?? sources.first?.id))) {
                            model.jelly.pick(one, of: item)
                            model.drawer = nil
                            model.carryOn(item)
                        }
                        .focused($focus, equals: one.id)
                    }
                    if sources.isEmpty { words("Your Jellyfin server has nothing to play for this title.") }
                } else if let trouble { words(trouble) } else {
                    // Something has to have the highlight meanwhile, or Back would leave the page behind the panel.
                    PanelRow(title: "Looking for versions", note: "Some servers need a moment for this") {}
                        .focused($focus, equals: "wait")
                    ProgressView().frame(maxWidth: .infinity).padding(50)
                }
                if sources?.isEmpty != false, sources != nil || trouble != nil {
                    PanelRow(title: "Close") { model.drawer = nil }.focused($focus, equals: "close")
                } else if sources != nil {
                    words("If the first one doesn't play, Thor tries the next.")
                }
            }
            .padding(36)
        }
        .task {
            do {
                let found = try await model.jelly.versions(of: item).sources
                sources = found
                await highlight(picked ?? found.first?.id ?? "close")
            } catch {
                guard !Task.isCancelled else { return }
                trouble = error.localizedDescription
                await highlight("close")
            }
        }
        .task { if sources == nil { await highlight("wait") } }
    }

    private func words(_ text: String) -> some View { Text(text).font(.system(size: 24)).foregroundStyle(Theme.faint).padding(22) }

    /// The panel can't take the highlight before it is on screen.
    private func highlight(_ row: String) async {
        for wait in [60, 200, 300, 300] {
            try? await Task.sleep(for: .milliseconds(wait))
            if Task.isCancelled || focus == row { return }
            // The answer came while this was still trying.
            if row == "wait", sources != nil || trouble != nil { return }
            focus = row
        }
    }
}

/// Which guide belongs to a channel. What is on there now tells at a glance whether it fits.
private struct GuidePickPanel: View {
    let channel: Playable
    @Environment(AppModel.self) private var model
    @State private var query = ""
    @State private var options: [AppModel.GuideOption] = []
    @State private var loading = true

    var body: some View {
        let chosen = model.library.guides[channel.id]
        ScrollView(showsIndicators: false) {
            LazyVStack(alignment: .leading, spacing: 10) {
                PanelHeading(text: "Guide for \(channel.title)")
                PanelRow(title: "Automatic", note: "Thor finds the guide itself", icon: radio(chosen == nil)) { pick(nil) }
                TextField("Search all guides", text: $query).autocorrectionDisabled().fieldBase().padding(.vertical, 8)
                if loading {
                    ProgressView().frame(maxWidth: .infinity).padding(60)
                } else if options.isEmpty {
                    Text(query.isEmpty ? "Nothing in the guide looks like this channel. Try a search." : "No guide channel by that name.")
                        .font(.system(size: 26)).foregroundStyle(Theme.secondary).padding(22)
                }
                ForEach(options) { option in
                    PanelRow(title: option.choice.name, note: option.now.map { "On now: \($0)" } ?? "Nothing listed right now", icon: radio(option.id == chosen)) { pick(option.id) }
                }
            }
            .padding(36)
        }
        .task(id: query) {
            if !query.isEmpty { try? await Task.sleep(for: .milliseconds(350)) }
            guard !Task.isCancelled else { return }
            let found = await model.guideOptions(for: channel, query: query)
            guard !Task.isCancelled else { return }
            options = found
            loading = false
        }
    }

    private func pick(_ id: String?) {
        model.setGuide(id, for: channel)
        model.drawer = nil
    }
}

/// Leagues first; opening one lists its teams.
private struct FollowPanel: View {
    let league: League?
    @Binding var last: String?
    @Environment(AppModel.self) private var model
    @Environment(SportsModel.self) private var sports
    @State private var teams: [Team] = []
    @State private var failed = false
    @FocusState private var focus: String?

    /// The league just left, or else the first row.
    private var start: String? {
        if let league { return league.path }
        return last ?? sports.choices.teams.first?.id ?? leagues.first?.path
    }

    private var leagues: [League] {
        let followed = Set(sports.choices.needed)
        return League.all.filter { sports.choices.shows($0) || followed.contains($0) }
    }

    var body: some View {
        ScrollViewReader { scroll in
            ScrollView(showsIndicators: false) {
                LazyVStack(alignment: .leading, spacing: 10) {
                    if let league {
                        let whole = sports.choices.leagues.contains(league.path)
                        PanelHeading(text: league.name)
                        PanelRow(title: "Every \(league.name) game", icon: whole ? "star.fill" : "star") { sports.edit { $0.toggle(league: league.path) } }
                            .focused($focus, equals: league.path)
                        if !teams.isEmpty { PanelHeading(text: "Teams") }
                        ForEach(teams) { team in
                            TeamRow(team: team, on: sports.choices.follows(team)) { sports.edit { $0.toggle(team) } }
                                .focused($focus, equals: team.id)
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
                                    .focused($focus, equals: team.id)
                            }
                        }
                        PanelHeading(text: "Leagues")
                        ForEach(leagues) { item in
                            PanelRow(title: item.name, note: sports.choices.leagues.contains(item.path) ? "Following every game" : nil,
                                     icon: "chevron.right") {
                                last = item.path
                                model.drawer = .follow(item.path)
                            }
                            .focused($focus, equals: item.path)
                            .id(item.path)
                        }
                        Text("There are more to switch on under Leagues, on the Sports page.")
                            .font(.system(size: 22)).foregroundStyle(Theme.faint).padding(22)
                    }
                }
                .padding(36)
            }
            .task { await highlight(scroll) }
        }
        .task {
            guard let league, league.style == .teams else { return }
            do { teams = try await sports.teams(league) } catch { failed = !Task.isCancelled }
        }
    }

    /// The highlight doesn't come along from the page by itself, and the panel can't take it before it is on screen.
    private func highlight(_ scroll: ScrollViewProxy) async {
        guard let start else { return }
        if league == nil, last != nil { scroll.scrollTo(start, anchor: .center) }
        for (turn, wait) in [60, 200, 300, 300].enumerated() {
            try? await Task.sleep(for: .milliseconds(wait))
            if Task.isCancelled { return }
            if turn == 0 || focus == nil { focus = start }
        }
    }

    private struct TeamRow: View {
        let team: Team
        let on: Bool
        let action: () -> Void

        var body: some View {
            Button(action: action) {
                HStack(spacing: 20) {
                    TeamLine(team: team, height: 38)
                    Text(team.name).font(.system(size: 28, weight: .semibold)).lineLimit(1)
                    Spacer(minLength: 0)
                    MovingSymbol(on ? "star.fill" : "star").font(.system(size: 26))
                }
            }
            .buttonStyle(RowStyle(selected: true))
        }
    }
}

/// What was on a channel, day by day, for as long as the provider keeps it.
private struct PastPanel: View {
    let channel: Playable
    @Environment(AppModel.self) private var model
    @State private var days: [(day: Date, shows: [Programme])] = []
    @State private var searched = false
    @FocusState private var focus: Date?

    var body: some View {
        ScrollView(showsIndicators: false) {
            LazyVStack(alignment: .leading, spacing: 10) {
                PanelHeading(text: "Past shows on \(channel.title)")
                if days.isEmpty {
                    if searched {
                        Text("Your provider has nothing for this channel.").font(.system(size: 26)).foregroundStyle(Theme.faint).padding(22)
                        PanelRow(title: "Close", icon: "xmark") { model.drawer = nil }.focused($focus, equals: .distantPast)
                    } else { ShieldWait().frame(maxWidth: .infinity, minHeight: 400) }
                }
                ForEach(days, id: \.day) { day in
                    PanelHeading(text: name(day.day))
                    ForEach(day.shows) { show in
                        PanelRow(title: show.title, value: show.start.formatted(date: .omitted, time: .shortened)) {
                            model.drawer = nil
                            Task {
                                // The panel has to be gone before the player can open.
                                try? await Task.sleep(for: .milliseconds(250))
                                model.startOver(show, on: channel)
                            }
                        }
                        .focused($focus, equals: show.start)
                    }
                }
            }
            .padding(36)
        }
        .task {
            let found = await model.pastShows(channel)
            guard !Task.isCancelled else { return }
            days = Dictionary(grouping: found) { Calendar.current.startOfDay(for: $0.start) }
                .map { (day: $0.key, shows: $0.value.sorted { $0.start > $1.start }) }.sorted { $0.day > $1.day }
            searched = true
            for wait in [60, 200, 300, 300] {
                try? await Task.sleep(for: .milliseconds(wait))
                guard !Task.isCancelled, focus == nil else { return }
                focus = days.first?.shows.first?.start ?? .distantPast
            }
        }
    }

    private func name(_ day: Date) -> String {
        if Calendar.current.isDateInToday(day) { return "Today" }
        if Calendar.current.isDateInYesterday(day) { return "Yesterday" }
        return day.formatted(.dateTime.weekday(.wide).month(.abbreviated).day())
    }
}
