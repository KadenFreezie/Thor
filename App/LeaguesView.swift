import SwiftUI

/// Sports > Leagues: which ones show. Two looks, picked in Settings > Look and Start.
/// What is off isn't asked for either, so fewer leagues also load faster.
struct LeaguesView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        switch model.preferences.leagueLook {
        case .columns: LeagueColumns()
        case .tiles: LeagueTiles()
        }
    }
}

private func symbol(_ sport: String) -> String {
    switch sport {
    case "Football": return "football.fill"
    case "Basketball": return "basketball.fill"
    case "Baseball": return "baseball.fill"
    case "Hockey": return "hockey.puck.fill"
    case "Soccer": return "soccerball"
    case "Fighting": return "figure.boxing"
    case "Racing": return "flag.checkered"
    case "Golf": return "figure.golf"
    case "Tennis": return "tennisball.fill"
    case "Lacrosse": return "figure.lacrosse"
    case "Rugby": return "figure.rugby"
    case "Cricket": return "cricket.ball.fill"
    case "Australian Football": return "figure.australian.football"
    default: return "sportscourt.fill"
    }
}

// MARK: Two columns

/// The sports on the left, and the leagues of the one under the highlight on the right.
private struct LeagueColumns: View {
    @Environment(SportsModel.self) private var sports
    @Environment(\.pageInset) private var inset
    @State private var sport = League.bySport.first?.sport ?? ""
    @FocusState private var at: String?

    var body: some View {
        let choices = sports.choices
        HStack(alignment: .top, spacing: 40) {
            ScrollView(showsIndicators: false) {
                VStack(spacing: 2) {
                    ForEach(League.bySport, id: \.sport) { group in
                        let on = group.leagues.filter(choices.shows).count
                        Button { sport = group.sport } label: {
                            HStack(spacing: 20) {
                                Image(systemName: symbol(group.sport)).font(.system(size: 26)).frame(width: 40)
                                Text(group.sport).lineLimit(1)
                                Spacer(minLength: 0)
                                if on > 0 { Text("\(on) on").font(.system(size: 24, weight: .semibold)).opacity(0.65) }
                            }
                            .font(.system(size: 28, weight: .semibold))
                            .opacity(on > 0 || group.sport == sport ? 1 : 0.6)
                        }
                        .buttonStyle(SlimStyle(selected: group.sport == sport, height: 56))
                        .focused($at, equals: group.sport)
                        // Coming back from the right lands on the sport that is open, and not on whichever is level with it.
                        .disabled(at == nil && group.sport != sport)
                        .accessibilityLabel("\(group.sport), \(on) of \(group.leagues.count) on")
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 14)
            }
            .frame(width: 540)
            .focusSection()
            LeagueList(sport: sport)
                .id(sport)
                .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 40, style: .continuous))
                .focusSection()
        }
        .frame(height: 850)
        .padding(.leading, inset - 20)
        .padding(.trailing, Theme.edge)
        .onChange(of: at) { _, now in if let now { sport = now } }
    }
}

// MARK: Sport tiles

private struct LeagueTiles: View {
    @Environment(AppModel.self) private var model
    @Environment(SportsModel.self) private var sports
    @Environment(\.pageInset) private var inset
    @State private var opened: String?
    @FocusState private var at: String?

    var body: some View {
        let choices = sports.choices
        VStack(alignment: .leading, spacing: 30) {
            HStack {
                Text("\(choices.shown.count) leagues on. ").foregroundStyle(.white) + Text("Pick a sport to choose its leagues.").foregroundStyle(Theme.secondary)
                Spacer()
                Button("Back to the usual ones") { sports.edit { $0.showUsual() } }.buttonStyle(PillStyle())
            }
            .font(.system(size: 30, weight: .semibold))
            .focusSection()
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 22), count: 5), spacing: 22) {
                ForEach(League.bySport, id: \.sport) { group in
                    let on = group.leagues.filter(choices.shows).count
                    Button { opened = group.sport; model.drawer = .leagues(group.sport) } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            Image(systemName: symbol(group.sport)).font(.system(size: 62))
                            Spacer(minLength: 0)
                            Text(group.sport).font(.system(size: 29, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.8)
                            Text(on > 0 ? "\(on) of \(group.leagues.count) on" : "Off").font(.system(size: 24, weight: .semibold)).opacity(0.7)
                        }
                    }
                    .buttonStyle(TileStyle(lit: on > 0))
                    .focused($at, equals: group.sport)
                    .accessibilityLabel("\(group.sport), \(on) of \(group.leagues.count) on")
                }
            }
            .focusSection()
        }
        .padding(.leading, inset)
        .padding(.trailing, Theme.edge)
        .onChange(of: model.drawer) { _, now in
            guard now == nil, let back = opened else { return }
            opened = nil
            Task {
                // The page has to be switched on again before a tile can be highlighted.
                for wait in [40, 200] {
                    try? await Task.sleep(for: .milliseconds(wait))
                    at = back
                }
            }
        }
    }
}

private struct TileStyle: ButtonStyle {
    let lit: Bool

    func makeBody(configuration: Configuration) -> some View { Tile(configuration: configuration, lit: lit) }

    private struct Tile: View {
        let configuration: Configuration
        let lit: Bool
        @Environment(\.isFocused) private var focused

        var body: some View {
            let shape = RoundedRectangle(cornerRadius: 30, style: .continuous)
            configuration.label
                .foregroundStyle(Theme.filled(focused) ? Theme.onAccent : lit || focused ? Color.white : Theme.secondary)
                .padding(.horizontal, 30)
                .padding(.vertical, 28)
                .frame(maxWidth: .infinity, alignment: .leading)
                .frame(height: 236)
                .background(Theme.filled(focused) ? Theme.accent : Color.white.opacity(lit ? 0.13 : 0.05), in: shape)
                .rainbow(focused, shape)
                .scaleEffect(configuration.isPressed ? 0.98 : focused ? 1.05 : 1)
                .shadow(color: .black.opacity(focused ? 0.45 : 0), radius: 24, y: 14)
                .animation(Theme.lift, value: focused)
        }
    }
}

// MARK: One sport

/// A sport's leagues, each with a switch. In the second column, or in the panel on the right.
struct LeagueList: View {
    let sport: String
    /// In the panel the highlight has to come along from the page behind it.
    var grabs = false
    @Environment(SportsModel.self) private var sports
    @FocusState private var at: String?

    var body: some View {
        let choices = sports.choices
        let leagues = League.bySport.first { $0.sport == sport }?.leagues ?? []
        let on = leagues.filter(choices.shows).count
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 14) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(sport).font(.system(size: 44, weight: .bold)).lineLimit(1).minimumScaleFactor(0.7)
                        Text("\(on) of \(leagues.count) on").font(.system(size: 26, weight: .semibold)).foregroundStyle(Theme.secondary)
                    }
                    Spacer(minLength: 10)
                    Button(on == leagues.count ? "Turn all off" : "Turn all on") { sports.edit { $0.show(on < leagues.count, leagues) } }.buttonStyle(PillStyle())
                }
                .padding(.leading, 28)
                .padding(.bottom, 20)
                .focusSection()
                ForEach(leagues) { league in
                    let shows = choices.shows(league)
                    Button { sports.edit { $0.show(!shows, [league]) } } label: {
                        HStack(spacing: 20) {
                            Text(league.name).font(.system(size: 31, weight: .semibold)).lineLimit(1).opacity(shows ? 1 : 0.65)
                            Spacer(minLength: 0)
                            Switch(on: shows)
                        }
                    }
                    .buttonStyle(SlimStyle(selected: false, height: 80))
                    .focused($at, equals: league.path)
                    .accessibilityLabel("\(league.name), \(shows ? "on" : "off")")
                }
            }
            .padding(.horizontal, 36)
            .padding(.vertical, 38)
        }
        .clipShape(RoundedRectangle(cornerRadius: 40, style: .continuous))
        .task {
            guard grabs else { return }
            for wait in [60, 250] {
                try? await Task.sleep(for: .milliseconds(wait))
                if at == nil { at = leagues.first?.path }
            }
        }
    }
}

/// Drawn in the colours of the row it is in, which turn around under the highlight.
private struct Switch: View {
    let on: Bool
    @Environment(\.cardFocused) private var focused

    var body: some View {
        let ink = Theme.filled(focused) ? Theme.onAccent : Color.white
        let paper = Theme.filled(focused) ? Theme.accent : Color(white: 0.1)
        Capsule().fill(ink.opacity(on ? 1 : 0.22)).frame(width: 78, height: 46)
            .overlay(alignment: on ? .trailing : .leading) {
                Circle().fill(on ? paper : ink.opacity(0.7)).frame(width: 36, height: 36).padding(5)
            }
            .animation(Theme.spring, value: on)
    }
}

private struct SlimStyle: ButtonStyle {
    let selected: Bool
    let height: CGFloat

    func makeBody(configuration: Configuration) -> some View { Row(configuration: configuration, selected: selected, height: height) }

    private struct Row: View {
        let configuration: Configuration
        let selected: Bool
        let height: CGFloat
        @Environment(\.isFocused) private var focused

        var body: some View {
            configuration.label
                .environment(\.cardFocused, focused)
                .foregroundStyle(Theme.filled(focused) ? Theme.onAccent : Color.white)
                .padding(.horizontal, 28)
                .frame(maxWidth: .infinity, alignment: .leading)
                .frame(height: height)
                .background(Theme.filled(focused) ? Theme.accent : Color.white.opacity(selected ? 0.17 : 0), in: Capsule())
                .rainbow(focused, Capsule())
                .scaleEffect(configuration.isPressed ? 0.985 : focused ? 1.02 : 1)
                .animation(Theme.menu, value: focused)
        }
    }
}
