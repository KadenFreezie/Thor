import SwiftUI

/// Time that passes only while pictures are being drawn. A start is the busiest moment there is, and an animation that goes by
/// the clock on the wall can be over before the first of them is on screen.
final class FrameClock {
    private(set) var time = 0.0
    /// How many pictures were drawn.
    private(set) var frames = 0
    var going = false { didSet { last = nil } }
    private var last: Date?

    func tick(_ now: Date) -> Double {
        guard going else { return time }
        if let last { time += min(1.0 / 24, max(0, now.timeIntervalSince(last))) }
        last = now
        frames += 1
        if frames == 1 { testLog("Animation: first picture") }
        return time
    }
}

/// A page or a channel is loading: the shield from the icon, moving the way icons do in Settings. Without any motion it only fades.
struct ShieldWait: View {
    var height: CGFloat = 150
    @Environment(\.motion) private var motion

    var body: some View {
        // Another way of moving starts from the beginning.
        Waiting(size: height * 0.9, way: motion.icons).id(motion.icons).accessibilityLabel("Loading")
    }

    private struct Waiting: View {
        let size: CGFloat
        let way: IconMotion
        @State private var on = false

        var body: some View {
            Group {
                switch way {
                case .still:
                    shield.animation(Animation.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) { $0.opacity(on ? 0.35 : 1) }
                case .quiet:
                    shield.animation(Animation.easeInOut(duration: 0.7).repeatForever(autoreverses: true)) { $0.rotationEffect(.degrees(on ? 14 : -14)) }
                case .lively:
                    // It rests for a moment after each turn.
                    shield.animation(Animation.timingCurve(0.6, 0.1, 0.3, 1, duration: 1.5).repeatForever(autoreverses: false)) { $0.rotationEffect(.degrees(on ? 360 : 0)) }
                }
            }
            .onAppear { on = true }
        }

        private var shield: some View { Image("Shield").resizable().aspectRatio(contentMode: .fit).frame(width: size, height: size) }
    }
}
