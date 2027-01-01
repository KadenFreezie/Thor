import SwiftUI

/// One game: score, your channels that carry it, and the scoring by period.
struct GameView: View {
    let opened: Game
    @Environment(AppModel.self) private var model
    @Environment(SportsModel.self) private var sports
    @State private var matches: [ChannelMatch] = []
    @State private var searched = false
    @State private var feed: String?

    private var game: Game { sports.latest(opened) }

    var body: some View {
        let game = self.game
        ZStack {
            Theme.canvas.ignoresSafeArea()
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 36) {
                    VStack(spacing: 34) {
                        Matchup(game: game, size: 80)
                        actions(game)
                    }
                    .padding(46)
                    .frame(maxWidth: .infinity)
                    .glassPanel(radius: 50)
                    HStack(alignment: .top, spacing: 36) {
                        channels.frame(maxWidth: .infinity)
                        facts(game).frame(width: 620)
                    }
                }
                .padding(.horizontal, 110)
                .padding(.vertical, 64)
            }
            .ignoresSafeArea()
        }
        .task(id: "\(model.guideVersion)|\(model.pickRound)") {
            matches = await model.channels(for: opened)
            feed = model.feed(for: opened)
            searched = true
        }
        .task {
            while !Task.isCancelled {
                await sports.load(day: opened.start, also: opened.league)
                try? await Task.sleep(for: .seconds(30))
            }
        }
    }

    private func actions(_ game: Game) -> some View {
        HStack(spacing: 20) {
            if let best = matches.first, game.state != .final { WatchButton(game: game, matches: matches, best: best) }
            if game.state == .upcoming, game.start > Date() {
                let on = model.library.reminds(game.id)
                Button { model.toggle(Reminder(game)) } label: { Label { Text(on ? "Reminder set" : "Remind me") } icon: { MovingSymbol(on ? "bell.fill" : "bell") } }
                    .buttonStyle(PillStyle())
            }
            if game.sides.isEmpty {
                // Races, fights and tournaments have no teams to follow.
                let on = sports.choices.leagues.contains(game.league.path)
                Button { sports.edit { $0.toggle(league: game.league.path) } } label: {
                    Label { Text(on ? "Following \(game.league.name)" : "Follow \(game.league.name)") } icon: { MovingSymbol(on ? "star.fill" : "star") }
                }
                .buttonStyle(PillStyle())
            }
            ForEach(game.sides, id: \.team.id) { side in
                let on = sports.choices.follows(side.team)
                Button { sports.edit { $0.toggle(side.team) } } label: {
                    Label { Text(on ? "Following \(side.team.short)" : "Follow \(side.team.short)") } icon: { MovingSymbol(on ? "star.fill" : "star") }
                }
                .buttonStyle(PillStyle())
            }
        }
        .focusSection()
    }

    /// In place of the channels, when there are none.
    private var nothing: String {
        if !searched { return "Looking through your channels…" }
        if let feed { return "It's on \(feed), which you have. The channel shows up here once your provider puts the teams in its name, mostly on the day itself." }
        if opened.networks.isEmpty { return "No channel announced yet, and none of yours lists this game." }
        let names = opened.networks.prefix(3).map(GameFinder.fullName).formatted(.list(type: .or))
        return "It's on \(names), which isn't in your playlist."
    }

    private var channels: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("On your channels").font(.system(size: 32, weight: .bold)).padding(.leading, 20)
                Spacer()
                if matches.count > 1, game.state != .final, !Demo.isOn {
                    Button {
                        // The maybes would take most of the time, and are the least likely to be watched.
                        let likely = matches.filter { $0.certainty == .showing || $0.network != nil }
                        model.checkingThese = (likely.count > 1 ? likely : matches).map(\.channel)
                        model.checking4K = true
                    } label: { Label("Find the best picture", systemImage: "4k.tv") }
                    .buttonStyle(LinkStyle())
                }
            }
            .padding(.bottom, 10)
            if matches.isEmpty {
                Text(nothing)
                    .font(.system(size: 26))
                    .foregroundStyle(Theme.secondary)
                    .padding(20)
            }
            ForEach(matches) { match in
                Button { model.watch(matches, from: match) } label: {
                    HStack(spacing: 20) {
                        ChannelLogo(item: match.channel)
                        Text(Sharpness.title(match.channel)).font(.system(size: 28, weight: .semibold)).lineLimit(1)
                        Spacer(minLength: 0)
                        if let flow = Sharpness.flow(match.channel) {
                            if match.id == matches.first?.id { Text("Best").font(.system(size: 20, weight: .heavy)) }
                            Text(flow.words).font(.system(size: 20, weight: .medium)).opacity(0.65)
                        }
                        if let quality = Sharpness.measured.upscaled(match.channel.id) ? "Upscaled" : Sharpness.label(match.channel) { Text(quality).font(.system(size: 20, weight: .heavy)).opacity(0.8) }
                        Text(match.certainty == .showing ? "Showing it" : match.network != nil ? "Its network" : "Maybe").font(.system(size: 22, weight: .semibold)).opacity(0.65)
                    }
                }
                .buttonStyle(RowStyle())
            }
        }
        .padding(26)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassPanel()
        .focusSection()
    }

    private func facts(_ game: Game) -> some View {
        VStack(alignment: .leading, spacing: 22) {
            let columns = game.sides.map(\.periods.count).max() ?? 0
            if columns > 0, columns <= 12, !sports.choices.hideScores {
                Text("Scoring").font(.system(size: 32, weight: .bold))
                ForEach(game.sides, id: \.team.id) { side in
                    HStack(spacing: 0) {
                        TeamLine(team: side.team, height: 34)
                        // Nine innings leave no room for a name.
                        Text(columns > 5 ? side.team.letters : side.team.short).fontWeight(.semibold).minimumScaleFactor(0.5).padding(.leading, columns > 5 ? 8 : 14)
                        Spacer(minLength: 8)
                        ForEach(0..<columns, id: \.self) { i in
                            Text(i < side.periods.count ? side.periods[i] : "-").frame(width: min(64, 420 / CGFloat(columns)))
                        }
                        Text(side.score ?? "-").fontWeight(.heavy).frame(width: 80)
                    }
                    .font(.system(size: 26, weight: .medium))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                }
                Divider().overlay(Theme.hairline)
            }
            line("Starts", game.start.dayAndTime)
            if !game.networks.isEmpty { line("Networks", game.networks.map(GameFinder.fullName).joined(separator: ", ")) }
            if let venue = game.venue { line("Where", venue) }
            if let note = game.note, !game.sides.isEmpty { line("About", note) }
        }
        .padding(34)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassPanel()
    }

    private func line(_ name: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(name).font(.system(size: 21, weight: .semibold)).foregroundStyle(Theme.faint)
            Text(value).font(.system(size: 26, weight: .medium)).fixedSize(horizontal: false, vertical: true)
        }
    }
}
