import SwiftUI

/// The accent in use.
@Observable
final class Tint {
    static let shared = Tint()
    private(set) var color = Color.white
    private(set) var words = Color.black
    /// A line around the highlight instead of a fill.
    private(set) var outline = false

    func use(_ name: String, outline: Bool) {
        self.outline = outline
        let accent = Accent.named(name)
        color = accent.color
        words = accent.darkWords ? .black : .white
    }
}

extension Accent {
    var color: Color { Color(red: red, green: green, blue: blue) }
}

enum Theme {
    // Black, graphite and white. Colour comes from artwork, and from the accent if another one is picked in Settings.
    static let canvas = Color(white: 6 / 255)
    /// Read while drawing, so everything on screen follows when it changes.
    static var accent: Color { Tint.shared.color }
    static var onAccent: Color { Tint.shared.words }
    static var outline: Bool { Tint.shared.outline }
    /// Whether the highlight fills what it is on. With the accent as an outline, things keep their resting look.
    static func filled(_ focused: Bool) -> Bool { focused && !outline }
    static let glowWarm = Color(red: 85 / 255, green: 74 / 255, blue: 61 / 255)
    static let glowCool = Color(red: 46 / 255, green: 52 / 255, blue: 48 / 255)
    static let secondary = Color.white.opacity(0.65)
    static let faint = Color.white.opacity(0.5)
    static let subtle = Color.white.opacity(0.07)
    static let hairline = Color.white.opacity(0.12)

    static let edge: CGFloat = 80
    /// Where page content starts beside the strip of icons.
    static let railInset: CGFloat = 160
    static let cardRadius: CGFloat = 22
    static let panelRadius: CGFloat = 40
    /// Buttons and rows have the corners of the cards, never the round ends of a pill. Lower ones need smaller corners to look the same.
    static let button = RoundedRectangle(cornerRadius: cardRadius, style: .continuous)
    static let chip = RoundedRectangle(cornerRadius: 18, style: .continuous)
    static let link = RoundedRectangle(cornerRadius: 15, style: .continuous)
    static let badge = RoundedRectangle(cornerRadius: 10, style: .continuous)
    static let spring = Animation.spring(response: 0.32, dampingFraction: 0.78)
    /// For the left menu and the page that makes room for it: over before the next press, and no overshoot.
    static let menu = Animation.smooth(duration: 0.18)
    /// For cards under the highlight: quick, with a hint of overshoot.
    static let lift = Animation.spring(response: 0.34, dampingFraction: 0.66)
    /// For the line that travels from card to card.
    static let glide = Animation.spring(response: 0.3, dampingFraction: 0.78)
    /// For what is inside a card, which follows a moment later and gives it depth.
    static let follow = Animation.spring(response: 0.6, dampingFraction: 0.75)
}

/// Near-black page lit from the top by two soft glows.
struct Glow: View {
    let left: Color
    let right: Color

    var body: some View {
        ZStack {
            Theme.canvas
            RadialGradient(colors: [left.opacity(0.75), .clear], center: .init(x: 0.25, y: 0.1), startRadius: 0, endRadius: 1000)
            RadialGradient(colors: [right.opacity(0.75), .clear], center: .init(x: 0.95, y: 0.15), startRadius: 0, endRadius: 1000)
            LinearGradient(colors: [.clear, Theme.canvas.opacity(0.9)], startPoint: .center, endPoint: .bottom)
        }
        .ignoresSafeArea()
    }
}

/// The page behind whatever artwork is on show, lit in its colours.
struct AmbientBackground: View {
    var art: String?
    @State private var colours = [Theme.glowCool, Theme.glowWarm]

    var body: some View {
        Glow(left: colours[0], right: colours[1])
            .task(id: art) {
                var next = [Theme.glowCool, Theme.glowWarm]
                if let art { next = await ArtLoader.shared.glow(art) }
                if !Task.isCancelled { withAnimation(.easeInOut(duration: 0.8)) { colours = next } }
            }
    }
}

/// The usual button. Glass at rest, solid white with dark text under focus.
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
                .foregroundStyle(Theme.filled(focused) ? Theme.onAccent : Color.white)
                .padding(.horizontal, 38)
                .frame(height: 74)
                .background(Theme.filled(focused) ? Theme.accent : Color.clear, in: Theme.button)
                .glassEffect(glass, in: Theme.button)
                .rainbow(focused, Theme.button)
                .scaleEffect(configuration.isPressed ? 0.97 : focused ? 1.06 : 1)
                .shadow(color: .black.opacity(focused ? 0.45 : 0), radius: 24, y: 14)
                .animation(Theme.spring, value: focused)
                .animation(Theme.spring, value: configuration.isPressed)
                .tellsRow(focused)
        }

        private var glass: Glass {
            if Theme.filled(focused) { return .identity }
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
                .foregroundStyle(Theme.filled(focused) ? Theme.onAccent : Color.white)
                .padding(.horizontal, 24)
                .frame(height: 50)
                .background(Theme.filled(focused) ? Theme.accent : Color.clear, in: Theme.link)
                .rainbow(focused, Theme.link)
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
                .modifier(CardMotion(focused: focused, pressed: configuration.isPressed))
                .tellsRow(focused)
                .zIndex(focused ? 1 : 0)
        }
    }
}

private struct CardFocusedKey: EnvironmentKey { static let defaultValue = false }
private struct MovesKey: EnvironmentKey { static let defaultValue = true }

private struct PageInsetKey: EnvironmentKey { static let defaultValue: CGFloat = Theme.edge }
private struct RowRadiusKey: EnvironmentKey { static let defaultValue: CGFloat = 20 }
private struct TileRowsKey: EnvironmentKey { static let defaultValue = false }
private struct MenuOpenKey: EnvironmentKey { static let defaultValue = false }
private struct SoughtKey: EnvironmentKey { static let defaultValue: String? = nil }
private struct MenuShiftKey: EnvironmentKey { static let defaultValue: CGFloat = 0 }
private struct MenuPaceKey: EnvironmentKey { static let defaultValue = Theme.menu }

extension EnvironmentValues {
    /// Off in Settings, or with Reduce Motion on the Apple TV: things appear without moving.
    var moves: Bool {
        get { self[MovesKey.self] }
        set { self[MovesKey.self] = newValue }
    }
    /// How round the rows of a list are.
    var rowRadius: CGFloat {
        get { self[RowRadiusKey.self] }
        set { self[RowRadiusKey.self] = newValue }
    }
    /// Rows as wide tiles, like the ones on the first page of Settings: higher, and with square corners.
    var tileRows: Bool {
        get { self[TileRowsKey.self] }
        set { self[TileRowsKey.self] = newValue }
    }
    var menuOpen: Bool {
        get { self[MenuOpenKey.self] }
        set { self[MenuOpenKey.self] = newValue }
    }
    /// The name of the row that was searched for, which takes the highlight when it appears.
    var sought: String? {
        get { self[SoughtKey.self] }
        set { self[SoughtKey.self] = newValue }
    }
    /// How far the page has to move over for the menu right now.
    var menuShift: CGFloat {
        get { self[MenuShiftKey.self] }
        set { self[MenuShiftKey.self] = newValue }
    }
    /// The menu's own speed, for whatever moves along with it.
    var menuPace: Animation {
        get { self[MenuPaceKey.self] }
        set { self[MenuPaceKey.self] = newValue }
    }
    /// Distance from the screen's left edge to the page content: wider on pages beside the strip of icons.
    var pageInset: CGFloat {
        get { self[PageInsetKey.self] }
        set { self[PageInsetKey.self] = newValue }
    }
    var cardFocused: Bool {
        get { self[CardFocusedKey.self] }
        set { self[CardFocusedKey.self] = newValue }
    }
}

/// Slides a page's content clear of the open sidebar, and leaves its background in place.
private struct BesideMenu: ViewModifier {
    @Environment(\.menuShift) private var shift
    @Environment(\.menuPace) private var pace
    /// Always at the menu's own pace, so the two move as one.
    func body(content: Content) -> some View { content.animation(pace) { $0.offset(x: shift) } }
}

/// Fades in and rises into place, once, on arrival.
private struct Arrive: ViewModifier {
    let delay: Double
    let rise: CGFloat
    @Environment(\.moves) private var moves
    @State private var here = false

    func body(content: Content) -> some View {
        let there = here || !moves
        return content
            .animation(Animation.spring(response: 0.28, dampingFraction: 0.9).delay(delay)) {
                $0.opacity(there ? 1 : 0).offset(y: there ? 0 : rise).scaleEffect(there ? 1 : 0.985)
            }
            .onAppear { here = true }
    }
}

/// What is inside a card grows a little too while the card is highlighted.
private struct Depth: ViewModifier {
    let by: CGFloat
    @Environment(\.cardFocused) private var focused
    @Environment(\.moves) private var moves

    func body(content: Content) -> some View {
        content.scaleEffect(focused && moves ? by : 1).animation(Theme.follow, value: focused)
    }
}

/// Cards step back a little as they leave the screen.
private struct Passing: ViewModifier {
    @Environment(\.moves) private var moves

    func body(content: Content) -> some View {
        let moves = moves
        return content.scrollTransition(.interactive) { card, phase in
            card.opacity(phase.isIdentity || !moves ? 1 : 0.45).scaleEffect(phase.isIdentity || !moves ? 1 : 0.92)
        }
    }
}

/// A number that jumps when it changes, as a score does.
private struct Pop: ViewModifier {
    let value: String?
    @Environment(\.moves) private var moves

    func body(content: Content) -> some View {
        let most = moves ? 1.3 : 1
        return content
            .contentTransition(.numericText())
            .animation(Theme.spring, value: value)
            .keyframeAnimator(initialValue: 1.0, trigger: value) { view, scale in view.scaleEffect(scale) } keyframes: { _ in
                SpringKeyframe(most, duration: 0.22, spring: .snappy)
                SpringKeyframe(1, duration: 0.5, spring: .bouncy)
            }
    }
}

struct CardFrame: ViewModifier {
    @Environment(\.cardFocused) private var focused
    @Environment(\.rainbow) private var rainbow
    @Environment(\.motion) private var motion

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous)
        // The line that travels takes the place of any other.
        let glides = motion.highlight == .glide
        let thick = Theme.filled(focused) && !rainbow && !glides
        content
            .clipShape(shape)
            .overlay(shape.strokeBorder(Theme.hairline, lineWidth: 1))
            .overlay { if thick { shape.strokeBorder(Theme.accent, lineWidth: 4).briefly() } }
            .rainbow(focused && !glides, shape)
            .cardDress(focused, radius: Theme.cardRadius)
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
        @Environment(\.rowRadius) private var radius
        @Environment(\.tileRows) private var tiles
        @Environment(\.isFocused) private var focused

        var body: some View {
            let tile = tiles && selected
            let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
            configuration.label
                .environment(\.cardFocused, focused)
                .foregroundStyle(Theme.filled(focused) ? Theme.onAccent : Color.white)
                .padding(.horizontal, tiles ? 30 : 22)
                .padding(.vertical, tile ? 16 : 13)
                .frame(maxWidth: .infinity, minHeight: tile ? 90 : 72, alignment: .leading)
                .background(Theme.filled(focused) ? Theme.accent : selected ? Color.white.opacity(0.13) : Color.clear, in: shape)
                .rainbow(focused, shape)
                .scaleEffect(configuration.isPressed ? 0.985 : focused ? 1.025 : 1)
                .shadow(color: .black.opacity(focused ? 0.4 : 0), radius: 18, y: 10)
                .animation(Theme.spring, value: focused)
        }
    }
}

/// The system's own text field is a pill, whatever is put around it. So it lies all but unseen under one that Thor draws:
/// only the system's can bring up the keyboard. It stays the same view while someone types.
private struct FieldBase: ViewModifier {
    let prompt: String
    let text: String
    let icon: String?
    @FocusState private var focused: Bool

    func body(content: Content) -> some View {
        let filled = Theme.filled(focused)
        content
            .focused($focused)
            // Not quite 0: what can't be seen at all can't be highlighted either.
            .opacity(0.02)
            .frame(maxWidth: .infinity, minHeight: 74)
            .overlay {
                HStack(spacing: 18) {
                    if let icon { Image(systemName: icon) }
                    Text(text.isEmpty ? prompt : text).lineLimit(1).truncationMode(.head)
                }
                .font(.system(size: 29, weight: .semibold))
                .foregroundStyle(filled ? Theme.onAccent : text.isEmpty ? Theme.secondary : Color.white)
                .padding(.horizontal, 30)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(filled ? Theme.accent : Color.white.opacity(0.1), in: Theme.button)
                .rainbow(focused, Theme.button)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
            .scaleEffect(focused ? 1.03 : 1)
            .animation(Theme.spring, value: focused)
    }
}

extension View {
    /// A text field with the corners of Thor's buttons. `prompt` shows while it is empty.
    func fieldBase(_ prompt: String, _ text: String, icon: String? = nil) -> some View {
        modifier(FieldBase(prompt: prompt, text: text, icon: icon))
    }

    func arrive(after delay: Double = 0, rise: CGFloat = 18) -> some View { modifier(Arrive(delay: delay, rise: rise)) }

    /// For everything in Settings that has rows.
    func tiledRows() -> some View { environment(\.tileRows, true).environment(\.rowRadius, 24) }

    func depth(_ by: CGFloat = 1.07) -> some View { modifier(Depth(by: by)) }
    func passing() -> some View { modifier(Passing()) }
    func pop(_ value: String?) -> some View { modifier(Pop(value: value)) }

    func besideMenu() -> some View { modifier(BesideMenu()) }

    func cardFrame() -> some View { modifier(CardFrame()) }

    /// Glass mirrors what is right above it in its edge: a page's title looks like half a line of text there. This doesn't.
    func solidPanel(radius: CGFloat = Theme.panelRadius) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        return background(Color(white: 0.086), in: shape).overlay(shape.strokeBorder(Theme.hairline, lineWidth: 1).allowsHitTesting(false))
    }

    func glassPanel(radius: CGFloat = Theme.panelRadius) -> some View {
        glassEffect(.regular, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
    }
}
