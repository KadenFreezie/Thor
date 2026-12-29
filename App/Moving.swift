import SwiftUI

private struct MotionKey: EnvironmentKey { static let defaultValue = Motion() }
private struct TraceKey: EnvironmentKey { static let defaultValue = Trace() }
private struct SpotKey: EnvironmentKey { static let defaultValue: Spot? = nil }

extension EnvironmentValues {
    /// The kinds of motion picked in Settings.
    var motion: Motion {
        get { self[MotionKey.self] }
        set { self[MotionKey.self] = newValue }
    }
    /// Which card the highlight is on, and where it came from.
    var trace: Trace {
        get { self[TraceKey.self] }
        set { self[TraceKey.self] = newValue }
    }
    /// The card this is inside of.
    fileprivate(set) var spot: Spot? {
        get { self[SpotKey.self] }
        set { self[SpotKey.self] = newValue }
    }
}

// MARK: Cards

/// Where a card is on the screen. Not observed: scrolling would draw every card anew.
final class Spot {
    var card = CGRect.zero
    /// The part with the frame around it, for a card with its title below.
    var framed = CGRect.zero
    var frame: CGRect { framed.width > 0 ? framed : card }
}

/// The highlight's way from card to card.
@Observable
final class Trace {
    @ObservationIgnored private(set) var spot: Spot?
    @ObservationIgnored private var left: Date?
    /// Counts the moves, for the cards that step aside.
    private(set) var moves = 0
    /// Whether the highlight is on a card at all.
    private(set) var busy = false

    /// Where the highlight comes from, if it was on another card just now.
    func origin(for one: Spot) -> CGRect? {
        guard let spot, spot !== one, spot.frame.width > 0, one.frame.width > 0 else { return nil }
        if let left, Date().timeIntervalSince(left) > 0.2 { return nil }
        return spot.frame
    }

    func take(_ one: Spot) {
        spot = one
        left = nil
        if !busy { busy = true }
        moves += 1
    }

    /// The next card takes over in the same moment. Only if none does is the highlight somewhere else.
    func leave(_ one: Spot) {
        guard spot === one, left == nil else { return }
        left = Date()
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(80))
            if self.spot === one, self.left != nil { self.busy = false }
        }
    }
}

/// What a card does as the highlight comes and goes.
struct CardMotion: ViewModifier {
    let focused: Bool
    let pressed: Bool
    /// How much it grows at most.
    var most: CGFloat = 1.09
    @Environment(\.motion) private var motion
    @Environment(\.trace) private var trace
    @State private var spot = Spot()
    @State private var tip = Tip()
    @State private var hits = 0

    struct Tip: Equatable {
        var x = 0.0
        var y = 0.0
    }

    private var grown: CGFloat {
        switch motion.highlight {
        case .lift, .room: return most
        case .glide: return min(most, 1.05)
        case .lean: return min(most, 1.08)
        case .light: return min(most, 1.06)
        }
    }

    /// How far to step aside for the card that has the highlight. Nil for cards in other rows.
    private var step: CGFloat? {
        guard motion.highlight == .room, !focused, trace.moves > 0, trace.busy, let on = trace.spot, on !== spot, spot.card.width > 0,
              abs(on.card.midY - spot.card.midY) < 40 else { return nil }
        let far = spot.card.midX - on.card.midX
        return (far > 0 ? 1 : -1) * (abs(far) < (on.card.width + spot.card.width) * 0.7 ? 26 : 16)
    }

    func body(content: Content) -> some View {
        let step = step
        let dark = motion.highlight == .light && !focused && trace.busy
        tipped(content)
            .scaleEffect(focused ? (pressed ? 1.02 : grown) : step == nil ? 1 : 0.96)
            .opacity(dark ? 0.5 : step == nil ? 1 : 0.8)
            .offset(x: step ?? 0)
            .animation(Theme.lift, value: focused)
            .animation(Theme.spring, value: pressed)
            .animation(Theme.lift, value: step)
            .animation(.easeOut(duration: 0.2), value: dark)
            .environment(\.spot, spot)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { spot.card = $0 }
            .onChange(of: focused, initial: true) { was, now in
                if now { arrive() } else if was { trace.leave(spot) }
            }
            .onDisappear { trace.leave(spot) }
    }

    private func arrive() {
        if motion.highlight == .lean, let from = trace.origin(for: spot) {
            let across = spot.frame.midX - from.midX, down = spot.frame.midY - from.midY
            tip = abs(down) > 60 ? Tip(x: down > 0 ? 14 : -14) : Tip(y: across > 0 ? -16 : 16)
            hits += 1
        }
        trace.take(spot)
    }

    @ViewBuilder private func tipped(_ content: Content) -> some View {
        if motion.highlight == .lean {
            let start = tip
            content.keyframeAnimator(initialValue: Tip(), trigger: hits) { view, tip in
                view.rotation3DEffect(.degrees(tip.x), axis: (x: 1, y: 0, z: 0), perspective: 0.4)
                    .rotation3DEffect(.degrees(tip.y), axis: (x: 0, y: 1, z: 0), perspective: 0.4)
            } keyframes: { _ in
                KeyframeTrack(\.x) {
                    MoveKeyframe(start.x)
                    CubicKeyframe(start.x / -4, duration: 0.19)
                    CubicKeyframe(0, duration: 0.13)
                }
                KeyframeTrack(\.y) {
                    MoveKeyframe(start.y)
                    CubicKeyframe(start.y / -4, duration: 0.19)
                    CubicKeyframe(0, duration: 0.13)
                }
            }
        } else {
            content
        }
    }
}

/// The line that travels, or the light that runs over the card.
private struct CardDress: ViewModifier {
    let focused: Bool
    let radius: CGFloat
    @Environment(\.motion) private var motion
    @Environment(\.trace) private var trace
    @Environment(\.spot) private var spot

    func body(content: Content) -> some View {
        content
            .overlay { if focused, let spot, motion.highlight == .light { Shine(radius: radius).id(ObjectIdentifier(spot)) } }
            .overlay { if focused, let spot, motion.highlight == .glide { GlideRing(spot: spot, trace: trace, radius: radius + 10).briefly() } }
            .background {
                if spot != nil, motion.highlight == .glide || motion.highlight == .lean {
                    Color.clear.onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { spot?.framed = $0 }
                }
            }
    }
}

extension View {
    /// For the part of a card that has the frame.
    func cardDress(_ focused: Bool, radius: CGFloat) -> some View { modifier(CardDress(focused: focused, radius: radius)) }
}

/// Starts around the card the highlight comes from and travels to this one. It belongs to this card, so it scrolls along with it.
private struct GlideRing: View {
    let radius: CGFloat
    @State private var from: CGRect?
    @State private var there = false
    @Environment(\.rainbow) private var rainbow

    init(spot: Spot, trace: Trace, radius: CGFloat) {
        self.radius = radius
        _from = State(initialValue: trace.origin(for: spot).map { $0.offsetBy(dx: -spot.frame.minX, dy: -spot.frame.minY) })
    }

    var body: some View {
        let ring = Travel(from: from, radius: radius, way: there ? 1 : 0)
        ZStack {
            if rainbow {
                ring.stroke(AngularGradient(colors: RainbowWheel.colours, center: .center), lineWidth: 5)
            } else {
                ring.stroke(Theme.accent, lineWidth: 5).shadow(color: Theme.accent.opacity(0.3), radius: 16)
            }
        }
        .opacity(there || from != nil ? 1 : 0)
        .animation(Theme.glide, value: there)
        .onAppear { there = true }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private struct Travel: Shape {
        let from: CGRect?
        let radius: CGFloat
        var way: CGFloat
        var animatableData: CGFloat {
            get { way }
            set { way = newValue }
        }

        func path(in rect: CGRect) -> Path {
            let end = rect.insetBy(dx: -10, dy: -10)
            let start = from?.insetBy(dx: -10, dy: -10) ?? end
            func mix(_ a: CGFloat, _ b: CGFloat) -> CGFloat { a + (b - a) * way }
            let box = CGRect(x: mix(start.minX, end.minX), y: mix(start.minY, end.minY),
                             width: max(1, mix(start.width, end.width)), height: max(1, mix(start.height, end.height)))
            return Path(roundedRect: box, cornerRadius: radius, style: .continuous)
        }
    }
}

/// Light that runs over a card once.
private struct Shine: View {
    let radius: CGFloat
    @State private var over = false

    var body: some View {
        GeometryReader { box in
            let wide = box.size.width
            LinearGradient(colors: [.clear, .white.opacity(0.4), .clear], startPoint: .leading, endPoint: .trailing)
                .frame(width: wide * 0.34, height: box.size.height * 1.6)
                .rotationEffect(.degrees(14))
                .position(x: wide / 2, y: box.size.height / 2)
                .animation(.easeOut(duration: 0.55)) { $0.offset(x: wide * (over ? 0.9 : -0.9)) }
        }
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        .onAppear { over = true }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

// MARK: Pages

/// How a page comes, and how the last one goes.
struct PageMove: Transition {
    let motion: PageMotion
    /// Smaller for the preview in Settings.
    var size: CGFloat = 1
    /// Asked at the moment of moving: the page that leaves was drawn before anyone knew where to.
    let down: () -> Bool

    func body(content: Content, phase: TransitionPhase) -> some View {
        let at = place(phase)
        content
            // Piece by piece, what is on the page does the fading in.
            .opacity(phase.isIdentity || (motion == .parts && phase == .willAppear) ? 1 : 0)
            .scaleEffect(at.scale)
            .offset(x: at.x, y: at.y)
    }

    private func place(_ phase: TransitionPhase) -> (x: CGFloat, y: CGFloat, scale: CGFloat) {
        guard !phase.isIdentity else { return (0, 0, 1) }
        let coming = phase == .willAppear
        switch motion {
        case .follow: return (0, (coming ? 90 : -45) * size * (down() ? 1 : -1), 1)
        case .parts: return (0, 0, 1)
        case .through: return (0, 0, coming ? 1.09 : 0.93)
        case .side: return ((coming ? 150 : -70) * size, 0, 1)
        }
    }
}

/// When the page last changed. What is on a page builds itself up only then, not when it scrolls into view.
enum PageClock {
    static var changed = Date.distantPast
    static var isFresh: Bool { Date().timeIntervalSince(changed) < 0.6 }
}

/// A piece of a page that comes in turn, with "One after another". Otherwise it is simply there.
private struct Entrance: ViewModifier {
    let turn: Int
    let rise: CGFloat
    @Environment(\.motion) private var motion
    @State private var here: Bool

    init(turn: Int, rise: CGFloat, always: Bool) {
        self.turn = turn
        self.rise = rise
        _here = State(initialValue: !always && !PageClock.isFresh)
    }

    func body(content: Content) -> some View {
        let there = here || motion.page != .parts
        content
            .animation(.easeOut(duration: 0.2).delay(Double(min(turn, 9)) * 0.022)) {
                $0.opacity(there ? 1 : 0).offset(y: there ? 0 : rise).scaleEffect(there ? 1 : 0.96)
            }
            .onAppear { here = true }
    }
}

extension View {
    /// This piece's turn when a page builds itself up.
    func entrance(_ turn: Int, rise: CGFloat = 46, always: Bool = false) -> some View { modifier(Entrance(turn: turn, rise: rise, always: always)) }
}

// MARK: Icons

/// What a lively icon does when it is switched on.
enum Flourish {
    case beat, ring, jump

    /// Filled hearts, bells and stars are the ones that say something is on.
    static func of(_ symbol: String) -> Flourish? {
        if symbol.hasPrefix("heart") { return .beat }
        if symbol.hasPrefix("bell") { return .ring }
        if symbol.hasPrefix("star") { return .jump }
        return nil
    }

    fileprivate var scales: [CGFloat] {
        switch self {
        case .beat: return [0.7, 1.25, 0.94, 1]
        case .ring: return [1.08, 1.08, 1.04, 1]
        case .jump: return [1.18, 0.95, 1.03, 1]
        }
    }
    fileprivate var angles: [Double] { self == .ring ? [17, -14, 8, 0] : [0, 0, 0, 0] }
    fileprivate var rises: [CGFloat] { self == .jump ? [-9, 2, 0, 0] : [0, 0, 0, 0] }
}

private struct Pose {
    var scale: CGFloat = 1
    var angle = 0.0
    var rise: CGFloat = 0
}

/// Off unless icons are set to Lively.
private struct Flourishing: ViewModifier {
    let kind: Flourish
    let on: Bool
    @Environment(\.motion) private var motion
    @State private var hits = 0

    func body(content: Content) -> some View {
        if motion.icons == .lively {
            let scales = kind.scales, angles = kind.angles, rises = kind.rises
            content
                .keyframeAnimator(initialValue: Pose(), trigger: hits) { view, pose in
                    view.rotationEffect(.degrees(pose.angle), anchor: .top).scaleEffect(pose.scale).offset(y: pose.rise)
                } keyframes: { _ in
                    KeyframeTrack(\.scale) {
                        CubicKeyframe(scales[0], duration: 0.14)
                        CubicKeyframe(scales[1], duration: 0.18)
                        CubicKeyframe(scales[2], duration: 0.14)
                        CubicKeyframe(scales[3], duration: 0.14)
                    }
                    KeyframeTrack(\.angle) {
                        CubicKeyframe(angles[0], duration: 0.14)
                        CubicKeyframe(angles[1], duration: 0.18)
                        CubicKeyframe(angles[2], duration: 0.14)
                        CubicKeyframe(angles[3], duration: 0.14)
                    }
                    KeyframeTrack(\.rise) {
                        CubicKeyframe(rises[0], duration: 0.14)
                        CubicKeyframe(rises[1], duration: 0.18)
                        CubicKeyframe(rises[2], duration: 0.14)
                        CubicKeyframe(rises[3], duration: 0.14)
                    }
                }
                .overlay { Rays(hits: hits) }
                .onChange(of: on) { _, now in if now { hits += 1 } }
        } else {
            content
        }
    }
}

/// Short lines that fly off an icon.
private struct Rays: View {
    let hits: Int

    var body: some View {
        GeometryReader { box in
            let size = min(box.size.width, box.size.height)
            Color.clear.keyframeAnimator(initialValue: CGFloat(1), trigger: hits) { _, way in
                ZStack {
                    ForEach(0..<8, id: \.self) { i in
                        Capsule().frame(width: size * 0.07, height: size * 0.2)
                            .offset(y: size * (-0.55 - 0.4 * way))
                            .rotationEffect(.degrees(Double(i) * 45))
                    }
                }
                .opacity(Double(1 - way))
                .position(x: box.size.width / 2, y: box.size.height / 2)
            } keyframes: { _ in
                MoveKeyframe(0)
                CubicKeyframe(1, duration: 0.6)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

extension View {
    func flourish(_ kind: Flourish, on: Bool) -> some View { modifier(Flourishing(kind: kind, on: on)) }
}

/// A small bounce for the icon that is switched on, and only for that one: the effect by itself also runs on the one that is switched off.
private struct Bounce: ViewModifier {
    let on: Bool
    let speed: Double
    @State private var hits = 0

    func body(content: Content) -> some View {
        content
            .symbolEffect(.bounce, options: .speed(speed), value: hits)
            .onChange(of: on) { _, now in if now { hits += 1 } }
    }
}

extension View {
    func bounce(on: Bool, speed: Double = 1) -> some View { modifier(Bounce(on: on, speed: speed)) }
}

/// An SF Symbol that shows when it is switched on, in the way picked in Settings.
struct MovingSymbol: View {
    let name: String
    @Environment(\.motion) private var motion

    init(_ name: String) { self.name = name }

    var body: some View {
        if let kind = Flourish.of(name) {
            let on = name.hasSuffix(".fill")
            if motion.icons == .still {
                Image(systemName: name)
            } else if motion.icons.hasMove {
                MovingIcon(name, on: on)
            } else {
                Image(systemName: name)
                    .contentTransition(.symbolEffect(.replace))
                    .bounce(on: motion.icons == .quiet && on)
                    .flourish(kind, on: on)
            }
        } else {
            Image(systemName: name)
        }
    }
}
