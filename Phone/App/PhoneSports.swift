import SwiftUI

/// Scores by day, with what the viewer follows first.
struct PhoneSports: View {
    @Environment(PhoneModel.self) private var model
    /// Days from today.
    @State private var offset = 0
    @State private var leagues = false

    private var day: Date { Calendar.current.date(byAdding: .day, value: offset, to: Date()) ?? Date() }

    var body: some View {
        NavigationStack {
            let sports = model.sports
            let games = sports.day(day)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 18) {
                    days
                    if let news = sports.news { Text(news).font(.footnote).foregroundStyle(.secondary) }
                    let mine = sports.mine.filter { Calendar.current.isDate($0.start, inSameDayAs: day) }
                    if !sports.choices.isEmpty, !mine.isEmpty { section("My Sports", mine) }
                    ForEach(games, id: \.league.path) { section($0.league.name, $0.games) }
                }
                .padding()
                .animation(.snappy, value: offset)
            }
            .overlay {
                if games.isEmpty {
                    if !ScoresFeed.isOn, !sports.samples {
                        ContentUnavailableView("No scores in this version", systemImage: "trophy")
                    } else if sports.loading {
                        ShieldWait(height: 100)
                    } else {
                        ContentUnavailableView(sports.unreachable ? "Scores can't be reached" : "No games this day", systemImage: "trophy")
                    }
                }
            }
            .navigationTitle("Sports")
            .phoneWash()
            .navigationDestination(for: Game.self) { PhoneGame(game: $0) }
            .toolbar {
                Button("Leagues and teams", systemImage: "slider.horizontal.3") { leagues = true }
            }
            .sheet(isPresented: $leagues) {
                NavigationStack { PhoneLeagues() }.environment(model)
            }
            .refreshable { await load() }
            // Kept fresh while the page is up. The model decides what is due.
            .task(id: offset) {
                while !Task.isCancelled {
                    await load()
                    try? await Task.sleep(for: .seconds(30))
                }
            }
        }
    }

    private func load() async {
        await model.sports.findTables()
        await model.sports.load(day: day)
        await model.sports.loadMine()
    }

    private var days: some View {
        ScrollView(.horizontal) {
            HStack {
                ForEach(-1...6, id: \.self) { n in
                    let date = Calendar.current.date(byAdding: .day, value: n, to: Date()) ?? Date()
                    let name = n == 0 ? "Today" : n == -1 ? "Yesterday" : n == 1 ? "Tomorrow" : date.formatted(.dateTime.weekday(.abbreviated).day())
                    if n == offset {
                        Button(name) { offset = n }.buttonStyle(.glassProminent).tint(model.tint).foregroundStyle(model.onTint)
                    } else {
                        Button(name) { offset = n }.buttonStyle(.glass)
                    }
                }
            }
        }
        .scrollIndicators(.hidden)
        .sensoryFeedback(.selection, trigger: offset)
    }

    private func section(_ name: String, _ games: [Game]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            PhoneHeading(name: name)
            // Side by side where there is room, as on an iPad.
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 320), spacing: 10)], spacing: 10) {
                ForEach(games) { game in
                    NavigationLink(value: game) { PhoneGameCard(game: game) }
                        .buttonStyle(PhonePress())
                        .arrives()
                }
            }
        }
    }
}

/// Games on Home: what the viewer follows that is on or still to come, or today's.
struct PhoneGamesRow: View {
    @Environment(PhoneModel.self) private var model

    var body: some View {
        Group {
            let games = Array(model.sports.ahead.prefix(12))
            if !games.isEmpty {
                PhoneRow(name: "Games") {
                    ForEach(games) { game in
                        NavigationLink(value: game) { PhoneGameCard(game: game).frame(width: 270) }.buttonStyle(PhonePress())
                    }
                }
            } else {
                // Something to hang the loading on while there is nothing to show.
                Color.clear.frame(height: 0)
            }
        }
        .task {
            while !Task.isCancelled {
                await model.sports.loadAhead()
                try? await Task.sleep(for: .seconds(60))
            }
        }
    }
}

struct PhoneBadge: View {
    let team: Team
    var size: CGFloat = 30

    var body: some View {
        Text(team.letters)
            .font(.system(size: size * 0.32, weight: .heavy))
            .minimumScaleFactor(0.6)
            .lineLimit(1)
            .padding(2)
            .frame(width: size, height: size)
            .background(color.gradient, in: Circle())
            .overlay(Circle().strokeBorder(.white.opacity(0.25)))
    }

    private var color: Color {
        guard let hex = team.color.flatMap({ Int($0, radix: 16) }) else { return Color(white: 0.22) }
        return Color(red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255)
    }
}

/// A red dot that breathes while a game is on.
struct PhoneLiveDot: View {
    var body: some View {
        Image(systemName: "circle.fill").font(.system(size: 8)).foregroundStyle(.red).symbolEffect(.pulse)
    }
}

struct PhoneGameCard: View {
    let game: Game

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                if game.state == .live { PhoneLiveDot() }
                Text(game.state == .upcoming ? game.start.timeOfDay : game.status)
                    .font(.caption.bold()).foregroundStyle(game.state == .live ? .primary : .secondary)
                    .contentTransition(.numericText())
                Spacer()
                Text(game.league.name).font(.caption.weight(.semibold)).foregroundStyle(.secondary).lineLimit(1)
            }
            if game.sides.isEmpty {
                Text(game.title).font(.headline).lineLimit(2)
            } else {
                ForEach(game.sides, id: \.team.id) { side in
                    HStack(spacing: 10) {
                        PhoneBadge(team: side.team)
                        Text(side.team.headline).font(.headline).lineLimit(1)
                        Spacer()
                        if let score = side.score, game.state != .upcoming {
                            Text(score).font(.title3.bold().monospacedDigit()).contentTransition(.numericText())
                        }
                    }
                    .opacity(game.state == .final && !side.winner ? 0.6 : 1)
                }
            }
            if let network = game.networks.first {
                Label(network, systemImage: "tv.fill").font(.caption.weight(.semibold)).foregroundStyle(.secondary).lineLimit(1)
            }
        }
        .padding(14)
        .background(Color(white: 0.086))
        .phoneCard()
        .animation(.snappy, value: game)
    }
}

/// One game, and the viewer's own channels that show it.
struct PhoneGame: View {
    let game: Game
    @Environment(PhoneModel.self) private var model
    @State private var matches: [ChannelMatch]?

    var body: some View {
        let now = model.sports.latest(game)
        ScrollView {
            VStack(spacing: 18) {
                PhoneGameCard(game: now)
                watch
                periods(now)
                VStack(spacing: 4) {
                    Text(now.start.dayAndTime)
                    if let venue = now.venue { Text(venue) }
                    if let note = now.note { Text(note) }
                    if !now.networks.isEmpty { Text(now.networks.joined(separator: ", ")) }
                }
                .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
                if now.state == .upcoming {
                    let reminder = Reminder(now), on = model.library.reminds(now.id)
                    Button(on ? "Reminder Set" : "Remind Me", systemImage: on ? "bell.fill" : "bell") { model.library.toggle(reminder) }
                        .buttonStyle(.glass)
                        .contentTransition(.symbolEffect(.replace))
                        .sensoryFeedback(.selection, trigger: on)
                }
                channels
                ForEach(now.sides, id: \.team.id) { side in
                    let on = model.sports.choices.follows(side.team)
                    Button(on ? "Following \(side.team.headline)" : "Follow \(side.team.headline)", systemImage: on ? "heart.fill" : "heart") {
                        model.sports.edit { $0.toggle(side.team) }
                    }
                    .buttonStyle(.glass)
                    .contentTransition(.symbolEffect(.replace))
                    .sensoryFeedback(.selection, trigger: on)
                }
            }
            .padding()
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
        }
        .phoneWash()
        .navigationTitle(game.league.name)
        .navigationBarTitleDisplayMode(.inline)
        .task {
            // What the channel names say comes at once. The guide can take a while.
            let named = await model.channels(for: game, quick: true)
            if !named.isEmpty { matches = named }
            matches = await model.channels(for: game)
        }
        .task {
            while !Task.isCancelled {
                _ = await model.sports.fresh(game)
                try? await Task.sleep(for: .seconds(30))
            }
        }
    }

    @ViewBuilder private func periods(_ game: Game) -> some View {
        let count = game.sides.map(\.periods.count).max() ?? 0
        if count > 0, game.state != .upcoming {
            ScrollView(.horizontal) {
                Grid(horizontalSpacing: 16, verticalSpacing: 8) {
                    GridRow {
                        Text("")
                        ForEach(0..<count, id: \.self) { Text("\($0 + 1)").foregroundStyle(.secondary) }
                    }
                    ForEach(game.sides, id: \.team.id) { side in
                        GridRow {
                            Text(side.team.letters).bold()
                            ForEach(0..<count, id: \.self) { Text($0 < side.periods.count ? side.periods[$0] : "") }
                        }
                    }
                }
                .font(.subheadline.monospacedDigit())
                .padding(14)
            }
            .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
    }

    /// The best of the channels, right under the score.
    @ViewBuilder private var watch: some View {
        if let matches, let best = matches.first {
            Button { model.play(best.channel, in: matches.map(\.channel)) } label: {
                Label((best.certainty == .showing ? "Watch on " : "Try ") + best.channel.title, systemImage: "play.fill")
                    .font(.headline).lineLimit(1)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.glassProminent)
            .controlSize(.large)
            .foregroundStyle(model.onTint)
        }
    }

    @ViewBuilder private var channels: some View {
        if let matches {
            VStack(alignment: .leading, spacing: 8) {
                Text("Watch on your channels").font(.headline)
                if matches.isEmpty {
                    Text("None of your channels names this game yet.").font(.subheadline).foregroundStyle(.secondary)
                }
                ForEach(matches.prefix(12)) { match in
                    Button { model.play(match.channel, in: matches.map(\.channel)) } label: {
                        HStack(spacing: 12) {
                            PhoneArt(address: match.channel.art).padding(4).frame(width: 56, height: 40)
                                .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
                            VStack(alignment: .leading) {
                                Text(match.channel.title).lineLimit(1)
                                Text(match.certainty == .showing ? match.network ?? "Showing this game" : "Might show it")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: "play.fill")
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(PhonePress())
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            VStack(spacing: 6) {
                ShieldWait(height: 60)
                Text("Looking through your channels…").font(.footnote).foregroundStyle(.secondary)
            }
        }
    }
}

/// Which leagues are on the Sports page, and which the viewer follows.
struct PhoneLeagues: View {
    @Environment(PhoneModel.self) private var model

    var body: some View {
        let sports = model.sports
        ThorList {
            Section {
                Toggle("Hide all scores", isOn: Binding(get: { sports.hidesScores }, set: { on in sports.edit { $0.hideScores = on } }))
            }
            Section("Leagues") {
                ForEach(League.all) { league in
                    NavigationLink { PhoneLeague(league: league) } label: {
                        HStack {
                            Text(league.name).foregroundStyle(sports.choices.shows(league) ? .primary : .secondary)
                            Spacer()
                            if sports.choices.leagues.contains(league.path) { Image(systemName: "heart.fill") }
                        }
                    }
                }
            }
        }
        .navigationTitle("Leagues and teams")
        .navigationBarTitleDisplayMode(.inline)
        .task { await sports.findTables() }
    }
}

/// A league's table and its teams to follow.
struct PhoneLeague: View {
    let league: League
    @Environment(PhoneModel.self) private var model
    @State private var teams: [Team] = []
    @State private var table: Standings?
    @State private var words = ""
    @State private var loaded = false

    var body: some View {
        let sports = model.sports
        ThorList {
            Section {
                Toggle("On the Sports page", isOn: Binding(get: { sports.choices.shows(league) }, set: { on in sports.edit { $0.show(on, [league]) } }))
                Toggle("In My Sports", isOn: Binding(get: { sports.choices.leagues.contains(league.path) }, set: { _ in sports.edit { $0.toggle(league: league.path) } }))
            }
            if let table {
                ForEach(table.groups) { group in
                    Section(group.name) {
                        ForEach(group.rows) { row in
                            HStack {
                                PhoneBadge(team: row.team, size: 24)
                                Text(row.team.headline).lineLimit(1)
                                Spacer()
                                Text(zip(league.columns.prefix(3), row.values).map { "\($0.0.heading) \($0.1)" }.joined(separator: "  "))
                                    .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            if !teams.isEmpty {
                Section("Follow teams") {
                    ForEach(teams.filter { words.isEmpty || $0.name.localizedStandardContains(words) }) { team in
                        Button { model.sports.edit { $0.toggle(team) } } label: {
                            HStack {
                                PhoneBadge(team: team, size: 24)
                                Text(team.name)
                                Spacer()
                                Image(systemName: model.sports.choices.follows(team) ? "heart.fill" : "heart").contentTransition(.symbolEffect(.replace))
                            }
                        }
                        .foregroundStyle(.white)
                    }
                }
            }
        }
        .safeAreaInset(edge: .top) { ThorSearchField(prompt: "Find a team", text: $words) }
        .overlay {
            if !loaded { ShieldWait(height: 80) }
        }
        .navigationTitle(league.name)
        .navigationBarTitleDisplayMode(.inline)
        .task {
            await model.sports.findTables()
            if model.sports.withTable?.contains(league.path) == true { table = try? await model.sports.table(league) }
            teams = (try? await model.sports.teams(league)) ?? []
            loaded = true
        }
    }
}
