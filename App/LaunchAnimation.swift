import SwiftUI

/// Plays once when Thor starts: the name comes up, and the viewer goes through its O into the app.
/// The app loads underneath in the meantime, so this costs no time.
struct LaunchAnimation: View {
    let done: () -> Void
    @State private var start: Date?

    private static let length = 2.05
    private let screen = CGSize(width: 1920, height: 1080)

    var body: some View {
        TimelineView(.animation) { context in
            let t = start.map { context.date.timeIntervalSince($0) } ?? 0
            Canvas { canvas, _ in draw(&canvas, t) }
        }
        .frame(width: screen.width, height: screen.height)
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .task {
            // The first frames after a start are often late.
            try? await Task.sleep(for: .milliseconds(120))
            start = Date()
            try? await Task.sleep(for: .seconds(Self.length))
            done()
        }
    }

    /// How far along a part of the animation is, from 0 to 1.
    private func part(_ t: Double, from: Double, over: Double) -> Double { min(1, max(0, (t - from) / over)) }
    private func glide(_ x: Double) -> Double { x < 0.5 ? 4 * x * x * x : 1 - pow(-2 * x + 2, 3) / 2 }

    private func draw(_ canvas: inout GraphicsContext, _ t: Double) {
        let size = 300.0, cap = size * 0.705, gap = size * 0.1
        // The O is a drawn ring, so that where its opening is, is known exactly.
        let ring = cap / 2 * 1.02, hole = ring - size * 0.165
        func letter(_ name: String) -> GraphicsContext.ResolvedText {
            canvas.resolve(Text(name).font(.system(size: size, weight: .heavy)).foregroundStyle(.white))
        }
        let letters = ["T", "H", "R"].map(letter), widths = letters.map { $0.measure(in: screen).width }
        let left = (screen.width - widths.reduce(0, +) - 2 * ring - 3 * gap) / 2
        let base = (screen.height + cap) / 2, middle = CGPoint(x: left + widths[0] + widths[1] + 2 * gap + ring, y: screen.height / 2)

        // Growing evenly to the eye means multiplying, not adding.
        let scale = exp(log(26) * glide(part(t, from: 1.2, over: 0.8)))
        let center = CGPoint(x: middle.x + (screen.width / 2 - middle.x) * glide(part(t, from: 1.05, over: 0.6)), y: middle.y)
        func circle(_ at: CGPoint, _ radius: Double) -> Path { Path(ellipseIn: CGRect(x: at.x - radius, y: at.y - radius, width: radius * 2, height: radius * 2)) }

        // Black, with a round window onto the app where the O is open.
        var cover = Path(CGRect(origin: .zero, size: screen))
        cover.addPath(circle(center, hole * scale))
        canvas.fill(cover, with: .color(.black), style: FillStyle(eoFill: true))
        let closed = 1 - part(t, from: 1.22, over: 0.16)
        if closed > 0 { canvas.fill(circle(center, hole * scale + 1), with: .color(.black.opacity(closed))) }

        // The letters come up one after the other from behind a line.
        func below(_ place: Double) -> Double { pow(1 - part(t, from: 0.12 + 0.075 * place, over: 0.6), 4) * (cap + 40) }
        canvas.translateBy(x: center.x, y: center.y)
        canvas.scaleBy(x: scale, y: scale)
        canvas.translateBy(x: -middle.x, y: -middle.y)
        canvas.clip(to: Path(CGRect(x: -screen.width, y: base - cap - 20, width: screen.width * 3, height: cap + 26)))
        let places = [(left, 0.0), (left + widths[0] + gap, 1), (middle.x + ring + gap, 3)]
        for (text, place) in zip(letters, places) {
            canvas.draw(text, at: CGPoint(x: place.0, y: base - text.firstBaseline(in: screen) + below(place.1)), anchor: .topLeading)
        }
        let o = CGPoint(x: middle.x, y: middle.y + below(2))
        var shape = circle(o, ring)
        shape.addPath(circle(o, hole))
        canvas.fill(shape, with: .color(.white), style: FillStyle(eoFill: true))
    }
}
