import SwiftUI

struct SportsView: View {
    enum Tab: String, CaseIterable {
        case mine = "My Sports", all = "All games", tables = "Tables", leagues = "Leagues"
    }

    @Environment(AppModel.self) private var model
    @Environment(SportsModel.self) private var sports
    @Environment(\.pageInset) private var inset
    @State private var tab: Tab?
    @State private var dayOffset = 0
    @State private var tableLeague: League?

    /// Without anything followed yet, the day's games are the better place to start.
    private var shown: Tab { tab ?? (sports.choices.isEmpty ? .all : .mine) }
    private var day: Date { Calendar.current.date(byAdding: .day, value: dayOffset, to: Date()) ?? Date() }

    var body: some View {
        ZStack {
            Theme.canvas.ignoresSafeArea()
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 46) {
                    header.padding(.leading, inset).padding(.trailing, Theme.edge)
                    switch shown {
                    case .mine: mine
                    case .all: all
                    case .tables: tables
                    case .leagues: leagues
                    }
                }
                .padding(.vertical, 54)
            }
            .ignoresSafeArea()
            .besideMenu()
        }
        .task(id: "\(shown.rawValue)|\(dayOffset)|\(sports.choices.needed.map(\.path).joined())|\(shown == .all ? sports.choices.shown.map(\.path).joined() : "")") {
            while !Task.isCancelled {
                switch shown {
                case .mine: await sports.loadMine()
                case .all: await sports.load(day: day)
                case .tables, .leagues: return
                }
                try? await Task.sleep(for: .seconds(30))
            }
        }
    }

    private var header: some View {
        PageHeader(title: "Sports") {
            HStack(spacing: 16) {
                ForEach(Tab.allCases, id: \.self) { item in
                    Button(item.rawValue) { tab = item }.buttonStyle(PillStyle(primary: item == shown))
                }
                Button { sports.edit { $0.hideScores.toggle() } } label: {
                    Image(systemName: sports.choices.hideScores ? "eye.slash" : "eye")
                }
                .buttonStyle(PillStyle())
                .accessibilityLabel(sports.choices.hideScores ? "Show scores" : "Hide scores")
                Button { model.drawer = .follow(nil) } label: { Image(systemName: "plus") }
                    .buttonStyle(PillStyle())
                    .accessibilityLabel("Pick teams and leagues")
            }
        }
    }

    // MARK: My Sports

    @ViewBuilder private var mine: some View {
        let games = sports.mine
        if sports.choices.isEmpty {
            VStack(alignment: .leading, spacing: 22) {
                Text("Pick your teams").font(.system(size: 44, weight: .bold))
                Text("Their games, scores and channels show up here.").font(.system(size: 28)).foregroundStyle(Theme.secondary)
                Button("Choose teams and leagues") { model.drawer = .follow(nil) }.buttonStyle(PillStyle(primary: true)).padding(.top, 8)
            }
            .padding(48)
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassPanel()
            .padding(.leading, inset)
            .padding(.trailing, Theme.edge)
            .focusSection()
        } else if let lead = games.first(where: { $0.state != .final }) {
            FeaturedGame(game: lead)
                .padding(.leading, inset)
                .padding(.trailing, Theme.edge)
            sections(games.filter { $0.id != lead.id })
        } else if games.isEmpty {
            placeholder("No games in the next week")
        } else {
            sections(games)
        }
    }

    /// Every game once: on air, then your teams, then the rest of the leagues you follow, then results.
    @ViewBuilder private func sections(_ games: [Game]) -> some View {
        let teams = sports.choices.teamIDs
        let live = games.filter { $0.state == .live }
        let next = games.filter { $0.state == .upcoming }
        let results = games.filter { $0.state == .final }
        if !live.isEmpty { rail("Live now", live) }
        let own = next.filter { $0.involves(teams) }
        if !own.isEmpty { rail("Your teams", own) }
        ForEach(sports.choices.needed) { league in
            let rest = next.filter { $0.league == league && !$0.involves(teams) }
            if !rest.isEmpty { rail(league.name, rest) }
        }
        if !results.isEmpty { rail("Results", results) }
    }

    private func rail(_ name: String, _ games: [Game]) -> some View {
        Rail(title: name) { ForEach(games.prefix(60)) { GameLink(game: $0) } }
    }

    // MARK: All games

    @ViewBuilder private var all: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 14) {
                ForEach(-1..<7, id: \.self) { offset in
                    Button(name(ofDay: offset)) { dayOffset = offset }.buttonStyle(PillStyle(primary: offset == dayOffset))
                }
            }
            .padding(.vertical, 8)
        }
        .contentMargins(.leading, inset, for: .scrollContent)
        .contentMargins(.trailing, Theme.edge, for: .scrollContent)
        .scrollClipDisabled()
        .focusSection()
        let leagues = sports.day(day)
        if leagues.isEmpty {
            placeholder(sports.choices.shown.isEmpty ? "Every league is switched off. Pick some under Leagues." : "No games on this day")
        } else {
            ForEach(leagues, id: \.league) { rail($0.league.name, $0.games) }
        }
    }

    @ViewBuilder private func placeholder(_ text: String) -> some View {
        Group {
            if sports.loading {
                HammerWait()
            } else {
                Text(sports.unreachable ? "Scores can't be reached right now. Trying again shortly." : text)
                    .font(.system(size: 30))
                    .foregroundStyle(Theme.secondary)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 400)
        .padding(.leading, inset)
        .padding(.trailing, Theme.edge)
    }

    private func name(ofDay offset: Int) -> String {
        switch offset {
        case -1: return "Yesterday"
        case 0: return "Today"
        case 1: return "Tomorrow"
        default:
            let date = Calendar.current.date(byAdding: .day, value: offset, to: Date()) ?? Date()
            return date.formatted(.dateTime.weekday(.abbreviated).day())
        }
    }

    // MARK: Tables

    @ViewBuilder private var tables: some View {
        let followed = Set(sports.choices.needed.map(\.path))
        let leagues = League.all.filter { !$0.columns.isEmpty && (sports.choices.shows($0) || followed.contains($0.path)) }
            .enumerated().sorted { (followed.contains($0.element.path) ? 0 : 1, $0.offset) < (followed.contains($1.element.path) ? 0 : 1, $1.offset) }
            .map(\.element)
        let current = leagues.first { $0 == tableLeague } ?? leagues.first
        if current == nil { placeholder("None of the leagues that are on has a table.") }
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 14) {
                ForEach(leagues) { league in
                    Button(league.name) { tableLeague = league }.buttonStyle(PillStyle(primary: league == current))
                }
            }
            .padding(.vertical, 8)
        }
        .contentMargins(.leading, inset, for: .scrollContent)
        .contentMargins(.trailing, Theme.edge, for: .scrollContent)
        .scrollClipDisabled()
        .focusSection()
        if let current {
            LeagueTable(league: current)
                .id(current)
                .padding(.leading, inset)
                .padding(.trailing, Theme.edge)
        }
    }

    // MARK: Leagues

    /// One switch per league. What is off isn't asked for either, so fewer leagues also load faster.
    @ViewBuilder private var leagues: some View {
        let choices = sports.choices
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 8) {
                Text("\(choices.shown.count) of \(League.all.count) leagues are on").font(.system(size: 32, weight: .bold))
                Text("The others stay out of All games, Tables and Home. Teams you follow always show in My Sports.")
                    .font(.system(size: 24)).foregroundStyle(Theme.secondary).lineLimit(2)
            }
            Spacer(minLength: 30)
            Button("Usual ones") { sports.edit { $0.showUsual() } }.buttonStyle(PillStyle())
            Button("All on") { sports.edit { $0.show(true, League.all) } }.buttonStyle(PillStyle())
            Button("All off") { sports.edit { $0.show(false, League.all) } }.buttonStyle(PillStyle())
        }
        .padding(.leading, inset)
        .padding(.trailing, Theme.edge)
        .focusSection()
        ForEach(League.bySport, id: \.sport) { group in
            VStack(alignment: .leading, spacing: 18) {
                Text(group.sport).font(.system(size: 32, weight: .bold)).foregroundStyle(.white.opacity(0.85))
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 14), count: 4), spacing: 14) {
                    ForEach(group.leagues) { league in
                        let on = choices.shows(league)
                        Button { sports.edit { $0.show(!on, [league]) } } label: {
                            HStack(spacing: 14) {
                                Text(league.name).lineLimit(1).minimumScaleFactor(0.7)
                                Spacer(minLength: 0)
                                Image(systemName: on ? "checkmark.circle.fill" : "circle")
                            }
                            .font(.system(size: 26, weight: .semibold))
                            .opacity(on ? 1 : 0.6)
                        }
                        .buttonStyle(RowStyle(selected: on))
                        .accessibilityLabel("\(league.name), \(on ? "on" : "off")")
                    }
                }
            }
            .padding(.leading, inset)
            .padding(.trailing, Theme.edge)
            .focusSection()
        }
    }
}

extension Optional where Wrapped == Team {
    /// The team's own colour, dark enough for white text.
    var tone: Color {
        guard let hex = self?.color, let n = UInt32(hex, radix: 16) else { return Theme.glowCool }
        let r = Double(n >> 16 & 255) / 255, g = Double(n >> 8 & 255) / 255, b = Double(n & 255) / 255
        let light = 0.3 * r + 0.59 * g + 0.11 * b
        // Black kits would vanish into the page, white ones would swallow the text.
        if light < 0.06 { return Color(white: 0.24) }
        let k = min(1, 0.36 / light)
        return Color(red: r * k, green: g * k, blue: b * k)
    }
}

struct TeamLogo: View {
    let team: Team?
    let size: CGFloat

    var body: some View {
        Art(url: team?.logo, maxPixel: Int(size * 2), fit: true) {
            Text(String((team?.short ?? "?").prefix(1))).font(.system(size: size * 0.5, weight: .heavy)).foregroundStyle(Theme.faint)
        }
        .frame(width: size, height: size)
    }
}

/// "LIVE · 4:12 - 3rd", "Tomorrow 7:00 PM" or "Final"
struct GameStatus: View {
    let game: Game
    let hideScores: Bool

    var body: some View {
        HStack(spacing: 9) {
            if game.state == .live { Circle().fill(Theme.accent).frame(width: 10, height: 10) }
            Text(text).font(.system(size: 21, weight: .bold)).lineLimit(1)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
        .background(Color.black.opacity(0.42), in: Capsule())
    }

    private var text: String {
        switch game.state {
        case .live: return hideScores || game.status.isEmpty ? "Live" : game.status
        case .final: return game.status.isEmpty ? "Final" : game.status
        case .upcoming:
            let time = game.start.formatted(date: .omitted, time: .shortened)
            let calendar = Calendar.current
            // A tournament has a first day, but no time.
            if game.league.style == .event, game.start == calendar.startOfDay(for: game.start) {
                if calendar.isDateInToday(game.start) { return "Today" }
                return calendar.isDateInTomorrow(game.start) ? "Tomorrow" : game.start.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
            }
            if calendar.isDateInToday(game.start) { return time }
            if calendar.isDateInTomorrow(game.start) { return "Tomorrow \(time)" }
            return "\(game.start.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())), \(time)"
        }
    }
}

struct GameLink: View {
    let game: Game

    var body: some View {
        NavigationLink(value: game) { GameCard(game: game) }.buttonStyle(CardStyle()).passing()
    }
}

struct GameCard: View {
    let game: Game
    @Environment(SportsModel.self) private var sports
    @Environment(AppModel.self) private var model
    @Environment(\.cardFocused) private var focused
    @State private var channel: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                GameStatus(game: game, hideScores: sports.choices.hideScores)
                Spacer()
                Text(game.league.name).font(.system(size: 19, weight: .semibold)).foregroundStyle(.white.opacity(0.7)).lineLimit(1)
            }
            Spacer(minLength: 10)
            if game.sides.isEmpty {
                Text(game.title).font(.system(size: 30, weight: .bold)).lineLimit(2)
                if let note = game.note { Text(note).font(.system(size: 24, weight: .medium)).foregroundStyle(.white.opacity(0.75)).lineLimit(1) }
            } else {
                line(game.away)
                line(game.home).padding(.top, 8)
            }
            Spacer(minLength: 10)
            HStack(spacing: 9) {
                if channel != nil { Image(systemName: "tv.fill").font(.system(size: 17)) }
                Text(channel ?? game.networks.first ?? " ").font(.system(size: 20, weight: .semibold)).lineLimit(1)
            }
            .foregroundStyle(.white.opacity(channel == nil ? 0.55 : 0.9))
        }
        .padding(22)
        .frame(width: 420, height: 262)
        .background(LinearGradient(colors: [(game.away?.team).tone, (game.home?.team).tone], startPoint: .topLeading, endPoint: .bottomTrailing))
        .overlay(LinearGradient(colors: [.white.opacity(focused ? 0.20 : 0.10), .clear], startPoint: .top, endPoint: .center).allowsHitTesting(false))
        .cardFrame()
        .task(id: "\(game.id)|\(model.guideVersion)") {
            guard game.state != .final else { return }
            // Only look for channels once the card has stayed on screen for a moment.
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled else { return }
            channel = await model.channels(for: game).first { $0.certainty == .showing }?.channel.title
        }
    }

    private func line(_ side: Side?) -> some View {
        HStack(spacing: 14) {
            TeamLogo(team: side?.team, size: 46).depth(1.12)
            if let rank = side?.rank { Text("\(rank)").font(.system(size: 20, weight: .bold)).foregroundStyle(.white.opacity(0.6)) }
            Text(side?.team.short ?? "TBD").font(.system(size: 28, weight: .semibold)).lineLimit(1)
            Spacer(minLength: 6)
            if game.state != .upcoming {
                Text(sports.choices.hideScores ? "–" : side?.score ?? "–")
                    .pop(side?.score)
                    .font(.system(size: 34, weight: .heavy))
                    .monospacedDigit()
                    .opacity(game.state == .final && side?.winner == false && !sports.choices.hideScores ? 0.55 : 1)
            } else if let record = side?.record {
                Text(record).font(.system(size: 21, weight: .medium)).foregroundStyle(.white.opacity(0.6))
            }
        }
    }
}

/// Both teams facing each other, with the score or start time between them.
struct Matchup: View {
    let game: Game
    var logo: CGFloat = 150
    @Environment(SportsModel.self) private var sports

    var body: some View {
        if game.sides.isEmpty {
            VStack(spacing: 14) {
                GameStatus(game: game, hideScores: sports.choices.hideScores)
                Text(game.title).font(.system(size: 60, weight: .heavy)).multilineTextAlignment(.center).lineLimit(2)
                if let note = game.note { Text(note).font(.system(size: 32, weight: .semibold)).foregroundStyle(Theme.secondary) }
            }
            .frame(maxWidth: .infinity)
        } else {
            HStack(alignment: .center, spacing: 20) {
                club(game.away)
                VStack(spacing: 16) {
                    GameStatus(game: game, hideScores: sports.choices.hideScores)
                    if game.state == .upcoming {
                        Text("at").font(.system(size: 40, weight: .bold)).foregroundStyle(Theme.faint)
                    } else {
                        HStack(spacing: 26) {
                            score(game.away)
                            Text("–").font(.system(size: 50, weight: .bold)).foregroundStyle(Theme.faint)
                            score(game.home)
                        }
                    }
                    Text(game.league.name).font(.system(size: 23, weight: .semibold)).foregroundStyle(Theme.secondary)
                }
                .frame(width: 400)
                club(game.home)
            }
        }
    }

    private func club(_ side: Side?) -> some View {
        VStack(spacing: 12) {
            TeamLogo(team: side?.team, size: logo)
            Text(side?.team.name ?? "TBD").font(.system(size: 32, weight: .bold)).multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.7)
            if let record = side?.record { Text(record).font(.system(size: 24, weight: .medium)).foregroundStyle(Theme.secondary) }
        }
        .frame(maxWidth: .infinity)
    }

    private func score(_ side: Side?) -> some View {
        Text(sports.choices.hideScores ? "?" : side?.score ?? "–")
            .font(.system(size: 92, weight: .heavy))
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            .pop(side?.score)
    }
}

/// The game that matters most right now, on a wide sheet of glass.
struct FeaturedGame: View {
    let game: Game
    @Environment(AppModel.self) private var model
    @State private var matches: [ChannelMatch] = []

    var body: some View {
        VStack(spacing: 30) {
            Matchup(game: game)
            HStack(spacing: 20) {
                if let best = matches.first {
                    WatchButton(game: game, matches: matches, best: best)
                }
                NavigationLink(value: game) { Label("Game page", systemImage: "info.circle") }.buttonStyle(PillStyle(primary: matches.isEmpty))
            }
        }
        .padding(40)
        .frame(maxWidth: .infinity)
        .glassPanel(radius: 46)
        .focusSection()
        .task(id: "\(game.id)|\(model.guideVersion)") { matches = await model.channels(for: game) }
    }
}

struct WatchButton: View {
    let game: Game
    let matches: [ChannelMatch]
    let best: ChannelMatch
    @Environment(AppModel.self) private var model

    var body: some View {
        Button { model.watch(matches, from: best) } label: {
            Label(best.certainty == .showing ? "Watch on \(best.channel.title)" : "Try \(best.channel.title)", systemImage: "play.fill")
        }
        .buttonStyle(PillStyle(primary: true))
    }
}

struct LeagueTable: View {
    let league: League
    @Environment(SportsModel.self) private var sports
    @State private var table: Standings?
    @State private var failed = false

    var body: some View {
        VStack(alignment: .leading, spacing: 40) {
            if let table {
                if table.groups.isEmpty {
                    Text("No table yet this season").font(.system(size: 30)).foregroundStyle(Theme.secondary).padding(.vertical, 80)
                }
                ForEach(table.groups) { group in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(group.name).font(.system(size: 30, weight: .bold)).lineLimit(1)
                            Spacer()
                            values(league.columns.map(\.heading)).foregroundStyle(Theme.faint)
                        }
                        .padding(.horizontal, 22)
                        .padding(.bottom, 8)
                        ForEach(Array(group.rows.enumerated()), id: \.element.id) { i, row in
                            Button { sports.edit { $0.toggle(row.team) } } label: {
                                HStack(spacing: 18) {
                                    Text("\(i + 1)").font(.system(size: 24, weight: .bold)).opacity(0.55).frame(width: 44)
                                    TeamLogo(team: row.team, size: 44)
                                    Text(row.team.name).font(.system(size: 27, weight: .semibold)).lineLimit(1)
                                    if sports.choices.follows(row.team) { Image(systemName: "star.fill").font(.system(size: 20)) }
                                    Spacer(minLength: 0)
                                    values(row.values)
                                }
                            }
                            .buttonStyle(RowStyle())
                            .accessibilityLabel("\(row.team.name). Press to follow.")
                        }
                    }
                    .padding(22)
                    .glassPanel(radius: 34)
                    .focusSection()
                }
                Text("Click a team to follow it.").font(.system(size: 23)).foregroundStyle(Theme.faint)
            } else if failed {
                Text("The table can't be reached right now.").font(.system(size: 30)).foregroundStyle(Theme.secondary).padding(.vertical, 80)
            } else {
                HammerWait().frame(maxWidth: .infinity, minHeight: 400)
            }
        }
        .task {
            do { table = try await sports.table(league) } catch { failed = !Task.isCancelled }
        }
    }

    private func values(_ list: [String]) -> some View {
        HStack(spacing: 0) {
            ForEach(Array(list.enumerated()), id: \.offset) { _, value in
                Text(value).font(.system(size: 24, weight: .semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7).frame(width: 88)
            }
        }
    }
}
