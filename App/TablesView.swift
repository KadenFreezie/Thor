import SwiftUI

/// The league whose table is on show, in large letters. Clicking it lists all of them.
struct LeagueMenu: View {
    /// Those the user follows come first.
    let followed: [League]
    let leagues: [League]
    let current: League
    let pick: (League) -> Void

    var body: some View {
        Menu {
            if !followed.isEmpty { Section("Yours") { ForEach(followed) { choice($0) } } }
            ForEach(League.bySport, id: \.sport) { group in
                let rest = group.leagues.filter { leagues.contains($0) && !followed.contains($0) }
                if !rest.isEmpty { Section(group.sport) { ForEach(rest) { choice($0) } } }
            }
        } label: {
            HStack(spacing: 20) {
                Text(current.name).lineLimit(1).minimumScaleFactor(0.6)
                Image(systemName: "chevron.down").font(.system(size: 30, weight: .bold)).opacity(0.7)
            }
        }
        .menuStyle(.button)
        .buttonStyle(HeadlineStyle())
        .accessibilityLabel("League: \(current.name)")
    }

    private func choice(_ league: League) -> some View {
        Button { pick(league) } label: {
            if league == current { Label(league.name, systemImage: "checkmark") } else { Text(league.name) }
        }
    }
}

/// A page's title that can be clicked.
private struct HeadlineStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { Headline(configuration: configuration) }

    private struct Headline: View {
        let configuration: Configuration
        @Environment(\.isFocused) private var focused

        var body: some View {
            configuration.label
                .font(.system(size: 52, weight: .bold))
                .foregroundStyle(Theme.filled(focused) ? Theme.onAccent : Color.white)
                .padding(.horizontal, 34)
                .frame(height: 88)
                .background(Theme.filled(focused) ? Theme.accent : Color(white: 0.11), in: Theme.button)
                .rainbow(focused, Theme.button)
                .scaleEffect(configuration.isPressed ? 0.98 : focused ? 1.03 : 1)
                .animation(Theme.spring, value: focused)
        }
    }
}

/// A league's table, with as much of it on the screen as fits: small groups next to each other, a long list in two halves.
struct LeagueTable: View {
    let league: League
    @Environment(SportsModel.self) private var sports
    @State private var table: Standings?
    @State private var failed = false

    private struct Panel: Identifiable {
        let id: String
        let name: String
        /// The place of its first row.
        let first: Int
        let rows: [Standings.Row]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            if let table {
                let panels = Self.panels(table), across = Self.across(panels.count)
                if panels.isEmpty {
                    Text("No table yet this season").font(.system(size: 30)).foregroundStyle(Theme.secondary).padding(.vertical, 80)
                }
                ForEach(Array(stride(from: 0, to: panels.count, by: across)), id: \.self) { start in
                    HStack(alignment: .top, spacing: 20) {
                        ForEach(0..<across, id: \.self) { i in
                            if start + i < panels.count { panel(panels[start + i], wide: across < 3) } else { Color.clear.frame(maxWidth: .infinity, maxHeight: 1) }
                        }
                    }
                }
                if !panels.isEmpty { Text("Click a team to follow it.").font(.system(size: 23)).foregroundStyle(Theme.faint) }
            } else if failed {
                Text("The table can't be reached right now.").font(.system(size: 30)).foregroundStyle(Theme.secondary).padding(.vertical, 80)
            } else {
                ShieldWait().frame(maxWidth: .infinity, minHeight: 400)
            }
        }
        .task {
            do { table = try await sports.table(league) } catch { failed = !Task.isCancelled }
        }
    }

    private static func panels(_ table: Standings) -> [Panel] {
        guard table.groups.count == 1, let all = table.groups.first, all.rows.count > 8 else {
            return table.groups.map { Panel(id: $0.id, name: $0.name, first: 1, rows: $0.rows) }
        }
        let half = (all.rows.count + 1) / 2
        return [Panel(id: "1", name: all.name, first: 1, rows: Array(all.rows.prefix(half))),
                Panel(id: "2", name: "", first: half + 1, rows: Array(all.rows.dropFirst(half)))]
    }

    /// Eight divisions make two rows of four, six make two rows of three.
    private static func across(_ count: Int) -> Int { count <= 2 ? 2 : count % 4 == 0 ? 4 : 3 }

    private func panel(_ panel: Panel, wide: Bool) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 0) {
                Text(panel.name.isEmpty ? " " : panel.name).font(.system(size: 25, weight: .bold)).lineLimit(1).minimumScaleFactor(0.6)
                Spacer(minLength: 12)
                if wide { values(league.columns.map(\.heading)) } else { Text(league.briefHeading).font(.system(size: 22, weight: .semibold)) }
            }
            .foregroundStyle(Theme.secondary)
            .padding(.horizontal, 22)
            .padding(.bottom, 6)
            ForEach(Array(panel.rows.enumerated()), id: \.element.id) { i, row in
                Button { sports.edit { $0.toggle(row.team) } } label: {
                    HStack(spacing: 14) {
                        if wide { Text("\(panel.first + i)").font(.system(size: 22, weight: .bold)).monospacedDigit().opacity(0.55).frame(width: 34) }
                        TeamLine(team: row.team, height: 34)
                        Text(row.team.short).font(.system(size: 27, weight: .bold)).lineLimit(1).minimumScaleFactor(0.65)
                        if sports.choices.follows(row.team) { Image(systemName: "star.fill").font(.system(size: 18)) }
                        Spacer(minLength: 6)
                        if wide { values(row.values) } else { Text(league.brief(row.values)).font(.system(size: 27, weight: .bold)).monospacedDigit().lineLimit(1) }
                    }
                }
                .buttonStyle(RowStyle())
                .accessibilityLabel("\(row.team.name), \(league.brief(row.values)). Press to follow.")
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 18)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .solidPanel(radius: 34)
        .focusSection()
    }

    private func values(_ list: [String]) -> some View {
        HStack(spacing: 0) {
            ForEach(Array(list.enumerated()), id: \.offset) { _, value in
                Text(value).font(.system(size: 23, weight: .semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6).frame(width: 62)
            }
        }
    }
}
