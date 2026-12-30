import SwiftUI

/// A thin line around whatever is highlighted: slowly turning colours, or one plain colour. Off unless switched on in Settings.
private struct RainbowRing<S: InsettableShape>: View {
    let shape: S
    /// Without one it is a rainbow.
    let plain: Color?

    var body: some View {
        ZStack {
            if let plain {
                shape.inset(by: -5).stroke(plain, lineWidth: 5).blur(radius: 9).opacity(0.3)
                shape.inset(by: -5).stroke(plain, lineWidth: 2.5)
            } else {
                RainbowWheel().mask(shape.inset(by: -5).stroke(lineWidth: 5)).blur(radius: 9).opacity(0.3)
                RainbowWheel().mask(shape.inset(by: -5).stroke(lineWidth: 2.5))
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// One wheel of colours that covers a shape from every angle, so only its turn has to be drawn anew.
struct RainbowWheel: View {
    var turns = true
    @Environment(\.moves) private var moves
    @State private var turned = false

    /// Softer than a pure rainbow, so it sits well on black and graphite.
    static let colours: [Color] =
        [(1, 0.40, 0.48), (1, 0.65, 0.36), (0.97, 0.87, 0.45), (0.45, 0.85, 0.55), (0.40, 0.82, 0.90), (0.46, 0.58, 1), (0.74, 0.50, 0.97), (1, 0.40, 0.48)]
            .map { Color(red: $0.0, green: $0.1, blue: $0.2) }

    var body: some View {
        GeometryReader { box in
            let across = hypot(box.size.width, box.size.height) + 60
            AngularGradient(colors: Self.colours, center: .center)
                .frame(width: across, height: across)
                // For the turn alone. As withAnimation it took along whatever else moved in that moment: the menu and the page
                // then opened at the wheel's pace, over ten seconds.
                .animation(moves && turns ? Animation.linear(duration: 10).repeatForever(autoreverses: false) : nil) { $0.rotationEffect(.degrees(turned ? 360 : 0)) }
                .position(x: box.size.width / 2, y: box.size.height / 2)
        }
        // Room for the line and its glow, which lie outside the shape.
        .padding(-30)
        .onAppear { turned = moves && turns }
        .onChange(of: turns) { _, on in turned = moves && on }
    }
}

private struct Rainbow<S: InsettableShape>: ViewModifier {
    let on: Bool
    let shape: S
    @Environment(\.rainbow) private var wanted

    func body(content: Content) -> some View {
        content.overlay { if on, wanted || Theme.outline { RainbowRing(shape: shape, plain: wanted ? nil : Theme.accent).briefly().transition(.opacity) } }
    }
}

/// An outline shows while the highlight is on the move, and goes once it has rested for a few seconds.
private struct Briefly<ID: Equatable>: ViewModifier {
    let id: ID
    @State private var rested = false
    @Environment(\.fadesOutline) private var fades

    func body(content: Content) -> some View {
        content
            .opacity(rested && fades ? 0 : 1)
            .animation(.easeOut(duration: rested ? 0.6 : 0.15), value: rested)
            .task(id: id) {
                rested = false
                try? await Task.sleep(for: .seconds(3))
                if !Task.isCancelled { rested = true }
            }
    }
}

private struct RainbowKey: EnvironmentKey { static let defaultValue = false }

extension EnvironmentValues {
    /// A rainbow outline around the highlight.
    var rainbow: Bool {
        get { self[RainbowKey.self] }
        set { self[RainbowKey.self] = newValue }
    }
}

private struct FadesOutlineKey: EnvironmentKey { static let defaultValue = false }

extension EnvironmentValues {
    /// Set over the pictures of multiview, where a resting outline would stay in the way. Everywhere else it stays.
    var fadesOutline: Bool {
        get { self[FadesOutlineKey.self] }
        set { self[FadesOutlineKey.self] = newValue }
    }
}

extension View {
    /// Where outlines fade: gone after three seconds, and back whenever `id` changes.
    func briefly<ID: Equatable>(_ id: ID = 0) -> some View { modifier(Briefly(id: id)) }

    /// The line around the highlight, if one is switched on: the rainbow, or else the accent.
    func rainbow(_ on: Bool, _ shape: some InsettableShape) -> some View { modifier(Rainbow(on: on, shape: shape)) }
}
