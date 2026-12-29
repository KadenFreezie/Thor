import SwiftUI

/// Live scores along the top of the picture. Clicking a game changes to a channel that has it.
struct ScoreStrip: View {
    let games: [Game]
    var focus: FocusState<PlayerTarget?>.Binding
    let watch: ([ChannelMatch]) -> Void
    @Environment(AppModel.self) private var app
    @State private var missing: String?

    var body: some View {
        HStack(spacing: 14) {
            ForEach(games) { game in
                Button { find(game) } label: { chip(game) }
                    .buttonStyle(ChipStyle())
                    .focused(focus, equals: .game(game.id))
                    .accessibilityLabel(game.title)
            }
        }
        // As wide as the screen, so that going up finds it from every button.
        .frame(maxWidth: .infinity)
        .focusSection()
    }

    private func chip(_ game: Game) -> some View {
        HStack(spacing: 14) {
            if missing == game.id {
                Text("Not on your channels").font(.system(size: 22, weight: .semibold))
            } else {
                side(game.away)
                side(game.home)
                if !game.status.isEmpty {
                    Text(game.status).font(.system(size: 19, weight: .semibold)).opacity(0.65)
                }
            }
        }
        .lineLimit(1)
        .monospacedDigit()
    }

    private func side(_ side: Side?) -> some View {
        HStack(spacing: 9) {
            ScoreCheer(team: side?.team, score: side?.score)
            // Whole names for two games. Four have to fit next to each other.
            Text((games.count > 2 ? side?.team.letters : side?.team.short) ?? "–").font(.system(size: 24, weight: .bold))
            Text(side?.score ?? "–").font(.system(size: 27, weight: .heavy)).pop(side?.score)
        }
    }

    private func find(_ game: Game) {
        Task {
            let matches = await app.channels(for: game)
            if !matches.isEmpty { watch(matches); return }
            missing = game.id
            try? await Task.sleep(for: .seconds(3))
            missing = nil
        }
    }
}

private struct ChipStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { Chip(configuration: configuration) }

    private struct Chip: View {
        let configuration: Configuration
        @Environment(\.isFocused) private var focused

        var body: some View {
            configuration.label
                .foregroundStyle(Theme.filled(focused) ? Theme.onAccent : Color.white)
                .padding(.horizontal, 22)
                .frame(height: 62)
                .background(Theme.filled(focused) ? Theme.accent : Color.black.opacity(0.25), in: Theme.badge)
                .glassEffect(Theme.filled(focused) ? .identity : .regular, in: Theme.badge)
                .rainbow(focused, Theme.badge)
                .scaleEffect(focused ? 1.06 : 1)
                .animation(Theme.spring, value: focused)
        }
    }
}

/// The line in the team's color. When a team you follow scores, a trophy takes its place for a moment, with icons set to Lively.
private struct ScoreCheer: View {
    let team: Team?
    let score: String?
    @Environment(SportsModel.self) private var sports
    @Environment(\.motion) private var motion
    @State private var cheers = 0
    @State private var jumped = false

    var body: some View {
        ZStack {
            if cheers > 0 {
                Image(systemName: "trophy.fill").font(.system(size: 24, weight: .bold))
                    .flourish(.jump, on: jumped)
                    .transition(.scale.combined(with: .opacity))
            } else {
                TeamLine(team: team, height: 32)
            }
        }
        .animation(Theme.spring, value: cheers > 0)
        .onChange(of: score) { old, now in
            guard motion.icons == .lively, let team, sports.choices.follows(team),
                  let before = old.flatMap({ Int($0) }), let after = now.flatMap({ Int($0) }), after > before else { return }
            cheers += 1
        }
        .task(id: cheers) {
            guard cheers > 0 else { return }
            jumped = false
            try? await Task.sleep(for: .milliseconds(120))
            jumped = true
            try? await Task.sleep(for: .seconds(3))
            if !Task.isCancelled { cheers = 0; jumped = false }
        }
    }
}
