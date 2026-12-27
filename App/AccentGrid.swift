import SwiftUI

/// Settings > Look and Start > Accent Color. The whole app follows with one click.
struct AccentGrid: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        PanelHeading(text: "Accent color")
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 18), count: 5), spacing: 30) {
            ForEach(Accent.all) { accent in
                Button { model.setPreferences { $0.accent = accent.name } } label: {
                    Swatch(accent: accent, chosen: accent.name == Accent.named(model.preferences.accent).name)
                }
                .buttonStyle(UnseenStyle())
                .accessibilityLabel(accent.name)
            }
        }
        .padding(.top, 14)
        .padding(.horizontal, 10)
    }

    private struct Swatch: View {
        let accent: Accent
        let chosen: Bool
        @Environment(\.isFocused) private var focused

        var body: some View {
            VStack(spacing: 14) {
                Circle().fill(accent.color)
                    .frame(width: 104, height: 104)
                    .overlay {
                        if chosen { Image(systemName: "checkmark").font(.system(size: 38, weight: .heavy)).foregroundStyle(accent.darkWords ? Color.black : Color.white) }
                    }
                    .overlay(Circle().strokeBorder(Color.white, lineWidth: 4).padding(-10).opacity(focused ? 1 : 0))
                    .scaleEffect(focused ? 1.1 : 1)
                Text(accent.name)
                    .font(.system(size: 23, weight: .semibold))
                    .foregroundStyle(focused || chosen ? Color.white : Theme.secondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .animation(Theme.lift, value: focused)
        }
    }
}
