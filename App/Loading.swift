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

/// A page or a channel is loading: the hammer swings gently. The system's own wheel where things don't move.
struct HammerWait: View {
    var height: CGFloat = 150
    @Environment(\.moves) private var moves
    @Environment(\.motion) private var motion
    @State private var swung = false

    var body: some View {
        if motion.icons == .lively {
            TurningShield(size: height)
        } else if moves {
            Image("Hammer")
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(height: height)
                // It swings around the end of its handle.
                .rotationEffect(.degrees(swung ? 15 : -15), anchor: UnitPoint(x: 0.5, y: 0.76))
                .animation(.easeInOut(duration: 0.6).repeatForever(autoreverses: true), value: swung)
                .onAppear { swung = true }
                .accessibilityLabel("Loading")
        } else {
            ProgressView()
        }
    }
}

/// The shield from the icon turns instead, once icons are set to Lively. It rests for a moment after each turn.
private struct TurningShield: View {
    let size: CGFloat
    @State private var turned = false

    var body: some View {
        Image("ShieldSmall")
            .resizable()
            .aspectRatio(contentMode: .fit)
            .frame(height: size)
            .animation(Animation.timingCurve(0.6, 0.1, 0.3, 1, duration: 1.5).repeatForever(autoreverses: false)) { $0.rotationEffect(.degrees(turned ? 360 : 0)) }
            .onAppear { turned = true }
            .accessibilityLabel("Loading")
    }
}
