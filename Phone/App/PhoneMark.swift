import SwiftUI

/// The Apple TV's accent fill, outline and rainbow, on what is marked by touch: the chosen chip and the main button.
private struct PhoneRing: View {
    @Environment(PhoneModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var still
    private static let colours: [Color] =
        [(1, 0.40, 0.48), (1, 0.65, 0.36), (0.97, 0.87, 0.45), (0.45, 0.85, 0.55), (0.40, 0.82, 0.90), (0.46, 0.58, 1), (0.74, 0.50, 0.97), (1, 0.40, 0.48)]
            .map { Color(red: $0.0, green: $0.1, blue: $0.2) }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: PhoneShape.button, style: .continuous)
        Group {
            if model.preferences.rainbow {
                // Turns slowly, as on the Apple TV.
                TimelineView(.animation(minimumInterval: 1 / 30, paused: still || !model.preferences.animations)) { clock in
                    let turn = clock.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 10) * 36
                    shape.strokeBorder(AngularGradient(colors: Self.colours, center: .center, angle: .degrees(turn)), lineWidth: 2.5)
                }
            } else {
                shape.strokeBorder(model.tint, lineWidth: 2)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct PhoneAccented: ViewModifier {
    @Environment(PhoneModel.self) private var model

    func body(content: Content) -> some View {
        let outline = model.preferences.accentOutline
        Group {
            if outline {
                content.buttonStyle(.glass).foregroundStyle(.white)
            } else {
                content.buttonStyle(.glassProminent).tint(model.tint).foregroundStyle(model.onTint)
            }
        }
        .overlay { if outline || model.preferences.rainbow { PhoneRing() } }
    }
}

private struct PhoneMarked: ViewModifier {
    @Environment(PhoneModel.self) private var model

    func body(content: Content) -> some View {
        let outline = model.preferences.accentOutline
        content
            .foregroundStyle(outline ? Color.white : model.onTint)
            .background(outline ? Color.white.opacity(0.14) : model.tint, in: PhoneShape.card)
            .overlay { if outline || model.preferences.rainbow { PhoneRing() } }
    }
}

extension View {
    /// A button that the accent marks.
    func accented() -> some View { modifier(PhoneAccented()) }
    /// The same for words that only look like a button.
    func marked() -> some View { modifier(PhoneMarked()) }
}

/// A favorite's heart, which moves as picked under Moving icons when it is switched on.
struct PhoneHeart: View {
    let on: Bool
    @Environment(\.motion) private var motion

    var body: some View {
        let name = on ? "heart.fill" : "heart"
        if motion.icons.hasMove {
            MovingIcon(name, on: on)
        } else {
            Image(systemName: name).symbolEffect(.bounce, value: motion.icons == .still ? false : on)
        }
    }
}

/// How a page comes in from the menu at the bottom: the Apple TV's Changing pages.
struct PhonePageArrives: ViewModifier {
    /// Whether it was reached going down the menu, which on the phone is to the right.
    let down: Bool
    let moves: Bool
    @Environment(\.motion) private var motion
    @State private var shown = false

    func body(content: Content) -> some View {
        let left: CGFloat = shown || !moves ? 0 : 1
        let kind = motion.page
        content
            .opacity(1 - left)
            .offset(x: kind == .side ? 70 * left : 0, y: kind == .follow || kind == .parts ? (down ? 36 : -36) * left : 0)
            .scaleEffect(kind == .through ? 1 - 0.06 * left : 1)
            .onAppear { withAnimation(.smooth(duration: 0.32)) { shown = true } }
            .onDisappear { shown = false }
    }
}
