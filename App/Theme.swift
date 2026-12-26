import SwiftUI

enum Theme {
    // Black, graphite and white. Colour comes only from artwork.
    static let canvas = Color(white: 6 / 255)
    static let accent = Color.white
    static let glowWarm = Color(red: 85 / 255, green: 74 / 255, blue: 61 / 255)
    static let glowCool = Color(red: 46 / 255, green: 52 / 255, blue: 48 / 255)
    static let secondary = Color.white.opacity(0.65)
    static let faint = Color.white.opacity(0.5)
    static let subtle = Color.white.opacity(0.07)
    static let hairline = Color.white.opacity(0.12)

    static let edge: CGFloat = 80
    /// Where page content starts beside the sidebar.
    static let inset: CGFloat = 500
    /// The same, beside the folded sidebar.
    static let railInset: CGFloat = 160
    static let cardRadius: CGFloat = 22
    static let panelRadius: CGFloat = 40
    static let spring = Animation.spring(response: 0.32, dampingFraction: 0.78)
}

/// Near-black page, washed with the colours of whatever artwork is on show.
struct AmbientBackground: View {
    var art: String?

    var body: some View {
        ZStack {
            Theme.canvas
            if let art {
                // A tiny decode stretched over the screen: a soft wash at almost no cost.
                Art(url: art, maxPixel: 48) { Color.clear }
                    .blur(radius: 70)
                    .opacity(0.42)
                    .id(art)
                    .transition(.opacity)
                LinearGradient(colors: [.clear, Theme.canvas.opacity(0.55), Theme.canvas.opacity(0.9)],
                               startPoint: .top, endPoint: .bottom)
            }
        }
        .animation(.easeInOut(duration: 0.8), value: art)
        .ignoresSafeArea()
    }
}

/// Capsule button. Glass at rest, solid white with dark text under focus.
struct PillStyle: ButtonStyle {
    var primary = false

    func makeBody(configuration: Configuration) -> some View { Pill(configuration: configuration, primary: primary) }

    private struct Pill: View {
        let configuration: Configuration
        let primary: Bool
        @Environment(\.isFocused) private var focused

        var body: some View {
            configuration.label
                .font(.system(size: 29, weight: .semibold))
                .lineLimit(1)
                .foregroundStyle(focused ? Color.black : Color.white)
                .padding(.horizontal, 38)
                .frame(height: 74)
                .background(focused ? Color.white : Color.clear, in: Capsule())
                .glassEffect(glass, in: Capsule())
                .scaleEffect(configuration.isPressed ? 0.97 : focused ? 1.06 : 1)
                .shadow(color: .black.opacity(focused ? 0.45 : 0), radius: 24, y: 14)
                .animation(Theme.spring, value: focused)
                .animation(Theme.spring, value: configuration.isPressed)
        }

        private var glass: Glass {
            if focused { return .identity }
            return primary ? .regular.tint(Color.white.opacity(0.24)) : .regular
        }
    }
}

/// Small text button, as in "View all".
struct LinkStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { Link(configuration: configuration) }

    private struct Link: View {
        let configuration: Configuration
        @Environment(\.isFocused) private var focused

        var body: some View {
            configuration.label
                .font(.system(size: 25, weight: .semibold))
                .foregroundStyle(focused ? Color.black : Color.white)
                .padding(.horizontal, 24)
                .frame(height: 50)
                .background(focused ? Color.white : Color.clear, in: Capsule())
                .animation(Theme.spring, value: focused)
        }
    }
}

/// Artwork card. Lifts and gains a white ring under focus.
struct CardStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { Lift(configuration: configuration) }

    private struct Lift: View {
        let configuration: Configuration
        @Environment(\.isFocused) private var focused

        var body: some View {
            configuration.label
                .environment(\.cardFocused, focused)
                .scaleEffect(configuration.isPressed ? 1.02 : focused ? 1.08 : 1)
                .animation(Theme.spring, value: focused)
                .animation(Theme.spring, value: configuration.isPressed)
                .zIndex(focused ? 1 : 0)
        }
    }
}

private struct CardFocusedKey: EnvironmentKey { static let defaultValue = false }

private struct PageInsetKey: EnvironmentKey { static let defaultValue: CGFloat = Theme.edge }

extension EnvironmentValues {
    /// Distance from the screen's left edge to the page content: wider while the sidebar is showing.
    var pageInset: CGFloat {
        get { self[PageInsetKey.self] }
        set { self[PageInsetKey.self] = newValue }
    }
    var cardFocused: Bool {
        get { self[CardFocusedKey.self] }
        set { self[CardFocusedKey.self] = newValue }
    }
}

struct CardFrame: ViewModifier {
    @Environment(\.cardFocused) private var focused

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous)
        content
            .clipShape(shape)
            .overlay(shape.strokeBorder(focused ? Theme.accent : Theme.hairline, lineWidth: focused ? 4 : 1))
            .shadow(color: .black.opacity(focused ? 0.6 : 0.25), radius: focused ? 34 : 10, y: focused ? 22 : 6)
    }
}

/// List row: quiet at rest, white under focus, tinted when it is the current one.
struct RowStyle: ButtonStyle {
    var selected = false

    func makeBody(configuration: Configuration) -> some View { Row(configuration: configuration, selected: selected) }

    private struct Row: View {
        let configuration: Configuration
        let selected: Bool
        @Environment(\.isFocused) private var focused

        var body: some View {
            let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
            configuration.label
                .environment(\.cardFocused, focused)
                .foregroundStyle(focused ? Color.black : Color.white)
                .padding(.horizontal, 22)
                .padding(.vertical, 13)
                .frame(maxWidth: .infinity, minHeight: 72, alignment: .leading)
                .background(focused ? Color.white : selected ? Color.white.opacity(0.13) : Color.clear, in: shape)
                .scaleEffect(configuration.isPressed ? 0.985 : focused ? 1.025 : 1)
                .shadow(color: .black.opacity(focused ? 0.4 : 0), radius: 18, y: 10)
                .animation(Theme.spring, value: focused)
        }
    }
}

extension View {
    func cardFrame() -> some View { modifier(CardFrame()) }

    func glassPanel(radius: CGFloat = Theme.panelRadius) -> some View {
        glassEffect(.regular, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
    }
}
