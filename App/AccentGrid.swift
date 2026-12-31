import SwiftUI

/// Settings > Appearance > Colors: where the colour goes, and which it is. The whole app follows with one click.
struct AccentGrid: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let preferences = model.preferences
        PanelHeading(text: "Whatever is selected")
        PanelRow(title: "Fill", note: "The accent color fills it", icon: radio(!preferences.accentOutline)) { model.setPreferences { $0.accentOutline = false } }
        // There is room for one line around it, so picking this one takes the rainbow's place.
        PanelRow(title: "Outline", note: preferences.rainbow ? "A thin line in the accent color, in place of the rainbow" : "A thin line in the accent color around it",
                 icon: radio(preferences.accentOutline)) { model.setPreferences { $0.accentOutline = true; $0.rainbow = false } }
        PanelRow(title: "Rainbow outline", note: "A thin line of color around it", value: preferences.rainbow ? "On" : "Off") { model.setPreferences { $0.rainbow.toggle() } }
        PanelHeading(text: "Accent color")
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 18), count: 5), spacing: 30) {
            ForEach(offered) { accent in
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

    private static let few = ["White", "Silver", "Sand", "Coral", "Red", "Gold", "Green", "Sky", "Blue", "Purple"]

    /// A few, and the one already in use where it isn't among them.
    private var offered: [Accent] {
        let now = Accent.named(model.preferences.accent).name
        return Accent.all.filter { Self.few.contains($0.name) || $0.name == now }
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
