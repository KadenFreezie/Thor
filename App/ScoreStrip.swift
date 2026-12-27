import SwiftUI

/// Live scores along the top of the picture. Clicking a game changes to a channel that has it.
struct ScoreStrip: View {
    let games: [Game]
    var focus: FocusState<PlayerTarget?>.Binding
    let watch: ([ChannelMatch]) -> Void
    @Environment(AppModel.self) private var app
    @Environment(SportsModel.self) private var sports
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
                if !sports.choices.hideScores, !game.status.isEmpty {
                    Text(game.status).font(.system(size: 19, weight: .semibold)).opacity(0.65)
                }
            }
        }
        .lineLimit(1)
        .monospacedDigit()
    }

    private func side(_ side: Side?) -> some View {
        HStack(spacing: 9) {
            TeamLine(team: side?.team, height: 32)
            // Whole names for two games. Four have to fit next to each other.
            Text((games.count > 2 ? side?.team.letters : side?.team.short) ?? "–").font(.system(size: 24, weight: .bold))
            if !sports.choices.hideScores { Text(side?.score ?? "–").font(.system(size: 27, weight: .heavy)).pop(side?.score) }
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
                .background(Theme.filled(focused) ? Theme.accent : Color.black.opacity(0.25), in: Capsule())
                .glassEffect(Theme.filled(focused) ? .identity : .regular, in: Capsule())
                .rainbow(focused, Capsule())
                .scaleEffect(focused ? 1.06 : 1)
                .animation(Theme.spring, value: focused)
        }
    }
}
