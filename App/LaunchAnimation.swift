import CoreText
import SwiftUI

/// Plays when Thor is opened, in one of two ways: the shield rises behind Thor's name and its rim grows into the screen, or it
/// rolls in as the O of the name and its middle opens. The app loads underneath in the meantime, so this costs no time.
/// The brief one, with everything already in place, is for coming in another way: a first sign-in, another profile.
struct LaunchAnimation: View {
    let look: LaunchLook
    var brief = false
    /// Only the shield, from the middle of the screen, where the first setup has left it.
    var bare = false
    var sound = false
    /// Thor is in front. Before that nobody would see or hear it.
    var run = true
    /// The screen, in the animation's own measures. The iPhone, which shares this, gives its own shape.
    var screen = CGSize(width: 1920, height: 1080)
    let done: () -> Void
    @State private var clock = FrameClock()

    /// The two moments in the sound: the thump, and the glass note.
    private static let hit = 0.75, opens = 1.1
    /// The brief one starts here, right after everything has landed.
    private static let landed = 0.8
    /// How large that shield is, next to its own size.
    static let bareScale = 0.6
    private var skipped: Double { bare ? Self.opens - 0.12 : Self.landed }
    private var length: Double { (look == .behind ? 2.0 : 2.1) - (brief ? skipped : 0) }

    // The screen and its middle.
    private var wide: Double { screen.width }
    private var high: Double { screen.height }
    private var midX: Double { wide / 2 }
    private var midY: Double { high / 2 }
    // The shield's own measures, from its center: all of it, inside the steel rim, and the round middle.
    private let whole = 287.0, inside = 228.0, eye = 94.0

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
        .frame(width: wide, height: high)
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .task(id: run) {
            testLog("Animation \(look.rawValue)\(brief ? " (short)" : ""): \(run ? "Thor is in front, starting" : "waiting for Thor to be in front"), sound \(sound ? "on" : "off")")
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

    // MARK: Moving

    /// How far along a part of the animation is, from 0 to 1.
    private func part(_ t: Double, from: Double, over: Double) -> Double { min(1, max(0, (t - from) / over)) }
    private func glide(_ x: Double) -> Double { x < 0.5 ? 4 * x * x * x : 1 - pow(-2 * x + 2, 3) / 2 }
    private func ease(_ x: Double, _ power: Double = 4) -> Double { 1 - pow(1 - x, power) }
    private func mix(_ a: Double, _ b: Double, _ x: Double) -> Double { a + (b - a) * x }

    /// A knock that dies away.
    private func knock(_ t: Double, fast: Double, die: Double) -> Double {
        let since = t - Self.hit
        return since < 0 ? 0 : exp(-since * die) * sin(since * fast)
    }

    /// How far below its place a letter still is. They come up one after the other.
    private func rise(_ t: Double, _ letter: Int, from: Double, step: Double, over: Double) -> Double {
        let up = ease(part(t, from: from + step * Double(letter), over: over))
        return (1 - up) * (LaunchName.shared.cap + 60)
    }

    // MARK: Drawing

    private func draw(_ canvas: inout GraphicsContext, _ time: Double) {
        // Over a page that is on show already, everything comes up quickly instead of at once.
        if brief, !bare { canvas.opacity = part(time, from: 0, over: 0.15) }
        let t = brief ? time + skipped : time
        switch look {
        case .behind: drawBehind(canvas, t)
        case .letter: drawLetter(canvas, t)
        }
    }

    private func disc(_ x: Double, _ y: Double, _ radius: Double) -> Path {
        Path(ellipseIn: CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2))
    }

    private func ring(_ outer: Double, _ inner: Double) -> Path {
        var path = disc(0, 0, outer)
        path.addPath(disc(0, 0, inner))
        return path
    }

    /// Black, with a window onto the app. How open it is goes from 0 to 1.
    private func cover(_ canvas: GraphicsContext, _ window: Path, open: Double) {
        let all = Path(CGRect(x: 0, y: 0, width: wide, height: high))
        guard open > 0 else { canvas.fill(all, with: .color(.black)); return }
        var around = all
        around.addPath(window)
        canvas.fill(around, with: .color(.black), style: FillStyle(eoFill: true))
        if open < 1 { canvas.fill(window, with: .color(.black.opacity(1 - open))) }
    }

    /// The shield around 0,0 at its own size.
    private func drawShield(_ canvas: GraphicsContext) {
        canvas.draw(Image("LaunchShield"), in: CGRect(x: -whole, y: -whole, width: whole * 2, height: whole * 2))
    }

    /// Thor's name comes up, the shield rises behind it, and its rim grows into the screen.
    private func drawBehind(_ canvas: GraphicsContext, _ t: Double) {
        let name = LaunchName.shared
        let small = 1.16, low = 150.0
        let grow = glide(part(t, from: Self.opens, over: 0.86))
        // Growing evenly to the eye means multiplying, not adding.
        let scale: Double = small * exp(log(max(5.3, hypot(wide, high) / 2 / inside) / small) * grow)
        let up = ease(part(t, from: 0.36, over: Self.hit - 0.36), 3)
        let open = part(t, from: Self.opens + 0.06, over: 0.16)
        let ground: Double = midY + low + name.cap / 2
        let landing: Double = max(0, knock(t, fast: 30, die: 10)) * 10
        let rest: Double = mix(ground + 300, midY + low - 40, up) + landing
        let y = mix(rest, midY, grow)
        cover(canvas, disc(midX, y, inside * scale), open: open)

        // Only what is above the ground shows, until the rim leaves for the edges.
        let floor = mix(ground - 30, high + 900, glide(part(t, from: Self.opens, over: 0.4)))
        var shield = canvas
        shield.clip(to: Path(CGRect(x: 0, y: 0, width: wide, height: floor)))
        shield.translateBy(x: midX, y: y)
        shield.scaleBy(x: scale, y: scale)
        if open < 1 {
            var solid = shield
            solid.opacity *= 1 - open
            drawShield(solid)
        }
        if open > 0 {
            shield.clip(to: ring(whole + 1, inside), style: FillStyle(eoFill: true))
            shield.opacity *= open
            drawShield(shield)
        }

        let left = 1 - part(t, from: Self.opens + 0.03, over: 0.17)
        guard left > 0 else { return }
        var word = canvas
        word.opacity *= left
        word.translateBy(x: midX, y: midY + low)
        word.scaleBy(x: 1 + grow * 1.4, y: 1 + grow * 1.4)
        let below = name.letters.indices.map { rise(t, $0, from: 0.06, step: 0.05, over: 0.4) }
        let letters = name.letters.indices.map { name.letters[$0].applying(CGAffineTransform(translationX: 0, y: below[$0])) }
        let closed = disc(name.o, below[2], name.ring)
        // As one picture, so that nothing shows through anything while it fades.
        word.drawLayer { layer in
            layer.clip(to: name.stage)
            // A black edge keeps the letters apart from the wood, and the O is closed.
            for letter in letters { layer.stroke(letter, with: .color(.black), style: StrokeStyle(lineWidth: 26, lineJoin: .round)) }
            layer.fill(closed, with: .color(.black))
            for letter in letters { layer.fill(letter, with: .color(.white), style: FillStyle(eoFill: true)) }
        }
    }

    /// The shield rolls in and stops as the O of the name. Its middle opens into the screen.
    private func drawLetter(_ canvas: GraphicsContext, _ t: Double) {
        let name = LaunchName.shared
        let radius: Double = name.ring * 1.12
        let small: Double = bare ? Self.bareScale : radius / whole
        let place: Double = bare ? midX : midX + name.o
        let x = mix(wide + 260, place, ease(part(t, from: 0.04, over: Self.hit - 0.04), 1.9))
        let y: Double = bare ? midY : midY + name.cap / 2 - radius + 4
        let turn: Double = bare ? 0 : (x - place) / radius + knock(t, fast: 20, die: 7) * 0.12

        let scale: Double = small * exp(log(max(13, hypot(wide, high) / 2 / eye) / small) * glide(part(t, from: Self.opens, over: 0.92)))
        let open = part(t, from: Self.opens + 0.06, over: 0.22)
        let go = glide(part(t, from: Self.opens - 0.12, over: 0.69))
        let atX = mix(x, midX, go), atY = mix(y, midY, go)
        cover(canvas, disc(atX, atY, eye * scale), open: open)

        var stage = canvas
        stage.translateBy(x: atX, y: atY)
        stage.scaleBy(x: scale, y: scale)
        if open > 0 {
            var around = Path(CGRect(x: -9000, y: -9000, width: 18000, height: 18000))
            around.addPath(disc(0, 0, eye))
            stage.clip(to: around, style: FillStyle(eoFill: true))
        }
        var shield = stage
        shield.rotate(by: .radians(turn))
        drawShield(shield)

        // The other letters keep their distance to the shield, however big it gets.
        var word = stage
        word.scaleBy(x: 1 / small, y: 1 / small)
        word.translateBy(x: midX - x, y: midY - y)
        word.clip(to: name.stage)
        for i in name.letters.indices where i != 2 && !bare {
            let below = rise(t, i, from: 0.3, step: 0.07, over: 0.42)
            let letter = name.letters[i].applying(CGAffineTransform(translationX: 0, y: below))
            word.fill(letter, with: .color(.white), style: FillStyle(eoFill: true))
        }

        // Close by, the picture would blur. These edges don't.
        if open > 0 {
            let ink = Color(red: 13 / 255, green: 16 / 255, blue: 20 / 255)
            let steel = Color(red: 154 / 255, green: 167 / 255, blue: 179 / 255)
            stage.opacity *= open
            stage.fill(ring(118.5, eye), with: .color(ink), style: FillStyle(eoFill: true))
            stage.fill(ring(111, 98), with: .color(steel), style: FillStyle(eoFill: true))
        }
    }
}

/// THOR as shapes, around the middle of the word. The O is a true ring, as round as the shield.
private struct LaunchName {
    static let shared = LaunchName()

    let letters: [Path]
    /// How tall the letters are.
    let cap: Double
    /// The middle of the O, and how far it reaches.
    let o: Double
    let ring: Double
    /// Where the letters may show: nothing of them below the line they stand on.
    let stage: Path

    private init() {
        let size = 300.0, gap = 24.0
        let font = UIFont.systemFont(ofSize: size, weight: .heavy)
        let tall = Double(font.capHeight)
        let reach = tall / 2 * 1.02, hole = reach - size * 0.165, base = tall / 2
        // Without the empty space on their sides.
        let shapes = ["T", "H", "R"].map { Self.shape($0, font) }
        let widths = shapes.map { Double($0.boundingRect.width) }
        let total: Double = widths.reduce(0, +) + reach * 2 + gap * 3

        func put(_ i: Int, at x: Double) -> Path {
            shapes[i].applying(CGAffineTransform(translationX: x - Double(shapes[i].boundingRect.minX), y: base))
        }
        let t = -total / 2
        let h = t + widths[0] + gap
        let middle = h + widths[1] + gap + reach
        let r = middle + reach + gap
        var round = Path(ellipseIn: CGRect(x: middle - reach, y: -reach, width: reach * 2, height: reach * 2))
        round.addPath(Path(ellipseIn: CGRect(x: middle - hole, y: -hole, width: hole * 2, height: hole * 2)))

        letters = [put(0, at: t), put(1, at: h), round, put(2, at: r)]
        cap = tall
        o = middle
        ring = reach
        stage = Path(CGRect(x: -2000, y: -base - 260, width: 4000, height: tall + 266))
    }

    /// Standing on 0. Type is drawn upwards from its line, and the screen counts down.
    private static func shape(_ letter: String, _ font: UIFont) -> Path {
        var characters = Array(letter.utf16), glyphs = [CGGlyph](repeating: 0, count: letter.utf16.count)
        guard CTFontGetGlyphsForCharacters(font as CTFont, &characters, &glyphs, characters.count),
              let path = CTFontCreatePathForGlyph(font as CTFont, glyphs[0], nil) else { return Path() }
        return Path(path.normalized(using: .winding)).applying(CGAffineTransform(scaleX: 1, y: -1))
    }
}
