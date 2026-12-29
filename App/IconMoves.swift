import SwiftUI

/// An SF Symbol that moves each time it is landed on or switched on, for the kinds of motion that have a move of their own.
/// As soon as it is off again it rests, so there is never more than one that moves.
struct MovingIcon: View {
    let name: String
    let on: Bool
    @Environment(\.motion) private var motion
    @State private var hits = 0

    init(_ name: String, on: Bool) {
        self.name = name
        self.on = on
    }

    var body: some View {
        let kind = motion.icons
        Group {
            if kind == .own {
                Image(systemName: name).modifier(OwnMove(steps: Steps.of(name), on: on, hits: hits))
            } else {
                // Rests at 1.
                Image(systemName: name).keyframeAnimator(initialValue: 1.0, trigger: hits) { _, way in
                    picture(kind, on ? min(1, max(0, way)) : 1)
                } keyframes: { _ in
                    MoveKeyframe(0.0)
                    CubicKeyframe(1.0, duration: max(0.1, kind.seconds))
                }
            }
        }
        .onChange(of: on) { _, now in if now { hits += 1 } }
    }

    @ViewBuilder private func picture(_ kind: IconMotion, _ way: Double) -> some View {
        if kind == .draw {
            // First its outline, as if somebody drew around it, then what is inside.
            ZStack {
                Image(systemName: name).opacity(max(0, way - 0.75) * 4)
                Image(systemName: name.replacingOccurrences(of: ".fill", with: "")).modifier(Partly(kind: .draw, way: min(1, way / 0.75))).opacity(way < 1 ? 1 : 0)
            }
        } else {
            Image(systemName: name).modifier(Partly(kind: kind, way: way))
        }
    }
}

/// Something on its way from nothing, at 0, to how it always looks, at 1.
struct Partly: ViewModifier {
    let kind: IconMotion
    let way: Double

    func body(content: Content) -> some View {
        switch kind {
        case .draw:
            content.mask { Slice(way: way).padding(-8) }
        case .fill:
            // Only one of the two shows at rest: drawn twice, a gray icon would be brighter.
            content.opacity(way < 1 ? 0.28 : 0).overlay {
                content.mask { Rectangle().padding(-8).scaleEffect(x: 1, y: way, anchor: .bottom) }
            }
        case .turn:
            content.rotation3DEffect(.degrees(way * 360), axis: (x: 0, y: 1, z: 0), perspective: 0.5)
        case .light:
            let edge = way * 1.4 - 0.2
            content.mask {
                LinearGradient(stops: [.init(color: .black, location: min(1, max(0, edge - 0.2))), .init(color: .black.opacity(way < 1 ? 0.25 : 1), location: min(1, max(0, edge + 0.2)))],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                    .padding(-8)
            }
        default:
            content
        }
    }
}

/// A slice of a circle, from the top and clockwise.
private struct Slice: Shape {
    let way: Double

    func path(in rect: CGRect) -> Path {
        // All of it as a rectangle, because a full circle would cut off corners.
        guard way < 1 else { return Path(rect) }
        let middle = CGPoint(x: rect.midX, y: rect.midY)
        var path = Path()
        path.move(to: middle)
        path.addArc(center: middle, radius: hypot(rect.width, rect.height) / 2, startAngle: .degrees(-90), endAngle: .degrees(-90 + 360 * way), clockwise: false)
        path.closeSubpath()
        return path
    }
}

/// What an icon does by itself: four steps, the last of which is how it rests. Ways are in parts of its own size.
private struct Steps {
    var times = [0.12, 0.16, 0.14, 0.14]
    var x: [CGFloat] = [0, 0, 0, 0]
    var y: [CGFloat] = [0, 0, 0, 0]
    var wide: [CGFloat] = [1, 1, 1, 1]
    var tall: [CGFloat] = [1, 1, 1, 1]
    var angle: [Double] = [0, 0, 0, 0]
    var anchor = UnitPoint.center

    static func of(_ symbol: String) -> Steps {
        // Looks around.
        if symbol.hasPrefix("magnifyingglass") { return Steps(times: [0.2, 0.26, 0.16, 0.1], x: [-0.1, 0.1, 0.03, 0], y: [-0.07, -0.02, 0, 0], angle: [-10, 8, 2, 0]) }
        // Hops.
        if symbol.hasPrefix("house") { return Steps(times: [0.11, 0.17, 0.17, 0.12], y: [0, -0.18, 0, 0], wide: [1.08, 0.96, 1.06, 1], tall: [0.86, 1.06, 0.93, 1], anchor: .bottom) }
        // Comes on like an old television: a line first, then the picture.
        if symbol.hasPrefix("tv") { return Steps(times: [0.06, 0.16, 0.2, 0.1], tall: [0.06, 0.06, 1.05, 1]) }
        // Is held up.
        if symbol.hasPrefix("trophy") { return Steps(times: [0.17, 0.21, 0.16, 0.13], y: [-0.13, -0.13, 0, 0], angle: [-13, 11, -3, 0], anchor: .bottom) }
        // Beats twice.
        if symbol.hasPrefix("heart") { return Steps(times: [0.12, 0.13, 0.13, 0.26], wide: [1.22, 0.95, 1.17, 1], tall: [1.22, 0.95, 1.17, 1]) }
        if symbol.hasPrefix("record") { return Steps(times: [0.18, 0.2, 0.15, 0.12], wide: [0.68, 1.18, 0.96, 1], tall: [0.68, 1.18, 0.96, 1]) }
        if symbol.hasPrefix("bell") { return Steps(times: [0.14, 0.18, 0.16, 0.16], angle: [17, -14, 8, 0], anchor: .top) }
        if symbol.hasPrefix("star") { return Steps(times: [0.16, 0.18, 0.14, 0.12], wide: [1.15, 1.2, 1.06, 1], tall: [1.15, 1.2, 1.06, 1], angle: [34, 66, 76, 72]) }
        // These two look the same after the turn as before.
        if symbol.hasPrefix("gear") { return Steps(times: [0.18, 0.2, 0.16, 0.14], angle: [34, 80, 97, 90]) }
        if symbol.hasPrefix("arrow.clockwise") { return Steps(times: [0.18, 0.2, 0.18, 0.16], angle: [70, 210, 335, 360]) }
        if symbol.hasPrefix("film") { return Steps(times: [0.15, 0.18, 0.14, 0.12], angle: [-12, 10, -4, 0]) }
        if symbol.hasPrefix("rectangle.stack") { return Steps(times: [0.12, 0.16, 0.16, 0.12], y: [0.06, -0.14, 0.03, 0]) }
        return Steps(wide: [1.18, 0.94, 1.04, 1], tall: [1.18, 0.94, 1.04, 1])
    }
}

private struct OwnMove: ViewModifier {
    let steps: Steps
    let on: Bool
    let hits: Int

    private struct Pose {
        var x: CGFloat = 0
        var y: CGFloat = 0
        var wide: CGFloat = 1
        var tall: CGFloat = 1
        var angle = 0.0
    }

    func body(content: Content) -> some View {
        let s = steps
        content.keyframeAnimator(initialValue: Pose(), trigger: hits) { view, moving in
            let pose = on ? moving : Pose()
            let x = pose.x, y = pose.y
            view
                .scaleEffect(x: pose.wide, y: max(0.05, pose.tall), anchor: s.anchor)
                .rotationEffect(.degrees(pose.angle), anchor: s.anchor)
                .visualEffect { icon, box in icon.offset(x: box.size.width * x, y: box.size.height * y) }
        } keyframes: { _ in
            KeyframeTrack(\.x) {
                CubicKeyframe(s.x[0], duration: s.times[0])
                CubicKeyframe(s.x[1], duration: s.times[1])
                CubicKeyframe(s.x[2], duration: s.times[2])
                CubicKeyframe(s.x[3], duration: s.times[3])
            }
            KeyframeTrack(\.y) {
                CubicKeyframe(s.y[0], duration: s.times[0])
                CubicKeyframe(s.y[1], duration: s.times[1])
                CubicKeyframe(s.y[2], duration: s.times[2])
                CubicKeyframe(s.y[3], duration: s.times[3])
            }
            KeyframeTrack(\.wide) {
                CubicKeyframe(s.wide[0], duration: s.times[0])
                CubicKeyframe(s.wide[1], duration: s.times[1])
                CubicKeyframe(s.wide[2], duration: s.times[2])
                CubicKeyframe(s.wide[3], duration: s.times[3])
            }
            KeyframeTrack(\.tall) {
                CubicKeyframe(s.tall[0], duration: s.times[0])
                CubicKeyframe(s.tall[1], duration: s.times[1])
                CubicKeyframe(s.tall[2], duration: s.times[2])
                CubicKeyframe(s.tall[3], duration: s.times[3])
            }
            KeyframeTrack(\.angle) {
                // A turn ends further round than it began.
                MoveKeyframe(0)
                CubicKeyframe(s.angle[0], duration: s.times[0])
                CubicKeyframe(s.angle[1], duration: s.times[1])
                CubicKeyframe(s.angle[2], duration: s.times[2])
                CubicKeyframe(s.angle[3], duration: s.times[3])
            }
        }
    }
}
