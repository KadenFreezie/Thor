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

/// Plays when Thor is opened: the hammer straightens up, and its head opens into a screen with the app on it.
/// The app loads underneath in the meantime, so this costs no time.
/// The brief one, with the hammer already upright, is for coming in another way: a first sign-in, another profile.
struct LaunchAnimation: View {
    var brief = false
    var sound = false
    /// Thor is in front. Before that nobody would see or hear it.
    var run = true
    let done: () -> Void
    @State private var clock = FrameClock()

    private var length: Double { brief ? 1.35 : 2.0 }
    private let screen = CGSize(width: 1920, height: 1080)
    /// Both pictures are this big, with the hammer upright: the same hammer solid, and as light alone.
    private let picture = CGRect(x: 0, y: 0, width: 640, height: 1000)
    /// The head's opening in them.
    private let head = CGRect(x: 129, y: 110, width: 383, height: 239)

    var body: some View {
        ZStack {
            if run {
                // Made anew once Thor is in front. One that was made while the app was asleep may never start to move.
                TimelineView(.animation) { context in
                    let t = clock.tick(context.date)
                    Canvas { canvas, _ in draw(&canvas, t) }
                        .onChange(of: t >= length) { _, over in if over { finish("complete") } }
                }
            } else if !brief { Color.black }
        }
        .frame(width: screen.width, height: screen.height)
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .task(id: run) {
            testLog("Animation\(brief ? " (short)" : ""): \(run ? "Thor is in front, starting" : "waiting for Thor to be in front"), sound \(sound ? "on" : "off")")
            guard run else { clock.going = false; return }
            // The picture waits a moment for the sound. The screen is black until then, as it is while Thor loads.
            if sound, clock.time == 0 { await LaunchSound.prepare(within: 1.5) }
            guard !Task.isCancelled else { return }
            clock.going = true
            // On its own, because it goes on after the picture is done.
            if sound { Task { [clock] in await LaunchSound.play(along: clock) } }
            // Should no pictures come at all, this still ends.
            try? await Task.sleep(for: .seconds(length + 4))
            if !Task.isCancelled { finish("given up, too few pictures came") }
        }
    }

    private func finish(_ how: String) {
        testLog("Animation: \(how), \(clock.frames) pictures, \(String(format: "%.2f", clock.time)) of \(length) s")
        done()
    }

    /// How far along a part of the animation is, from 0 to 1.
    private func part(_ t: Double, from: Double, over: Double) -> Double { min(1, max(0, (t - from) / over)) }
    private func glide(_ x: Double) -> Double { x < 0.5 ? 4 * x * x * x : 1 - pow(-2 * x + 2, 3) / 2 }

    private func draw(_ canvas: inout GraphicsContext, _ t: Double) {
        // When the viewer starts to move towards the head.
        let go = brief ? 0.38 : 1.05
        let come = part(t, from: 0.08, over: brief ? 0.3 : 0.55)
        let turn = brief ? 1 : glide(part(t, from: 0.75, over: 0.6))
        let open = part(t, from: go + 0.07, over: 0.3)

        // Growing evenly to the eye means multiplying, not adding.
        let small = 0.86 * (0.86 + 0.14 * (1 - pow(1 - come, 4)))
        let scale = small * exp(log(11 / small) * glide(part(t, from: go, over: 0.95)))
        // From the middle of the whole hammer to the middle of its head.
        let aim = picture.midY + (head.midY - picture.midY) * glide(part(t, from: go - 0.25, over: 0.75))
        let place = CGAffineTransform(translationX: screen.width / 2, y: screen.height / 2)
            .rotated(by: -0.752 * (1 - turn))
            .scaledBy(x: scale, y: scale)
            .translatedBy(x: -picture.midX, y: -aim)

        // Black, with a window onto the app where the head is.
        let window = Path(roundedRect: head, cornerRadius: 54).applying(place)
        var cover = Path(CGRect(origin: .zero, size: screen))
        cover.addPath(window)
        // Over a page that is on show already, the black comes up quickly instead of at once.
        let black = Color.black.opacity(brief ? part(t, from: 0, over: 0.12) : 1)
        if open > 0 {
            canvas.fill(cover, with: .color(black), style: FillStyle(eoFill: true))
            if open < 1 { canvas.fill(window, with: .color(.black.opacity(1 - open))) }
        } else {
            canvas.fill(Path(CGRect(origin: .zero, size: screen)), with: .color(black))
        }

        // The solid hammer gives way to its light, which the app shows through.
        canvas.concatenate(place)
        let solid = (1 - pow(1 - come, 2)) * (1 - open)
        if solid > 0 {
            canvas.opacity = solid
            canvas.draw(Image("Hammer"), in: picture)
        }
        let light = min(1, open * 4) * (1 - part(t, from: go + 0.5, over: 0.25))
        if light > 0 {
            canvas.opacity = light
            canvas.draw(Image("HammerGlow"), in: picture)
        }
    }
}

/// A page or a channel is loading: the hammer swings gently. The system's own wheel where things don't move.
struct HammerWait: View {
    var height: CGFloat = 150
    @Environment(\.moves) private var moves
    @State private var swung = false

    var body: some View {
        if moves {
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
