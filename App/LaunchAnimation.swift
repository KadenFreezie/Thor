import SwiftUI

/// Plays once when Thor starts: light runs up the spear, its tip flares, and it flies past the viewer into the app.
/// The app loads underneath in the meantime, so this costs no time.
struct LaunchAnimation: View {
    let done: () -> Void
    @State private var start: Date?

    static let length = 2.7
    private let spear = CGSize(width: 760, height: 760 * 260 / 420)

    var body: some View {
        TimelineView(.animation) { context in
            let t = start.map { context.date.timeIntervalSince($0) } ?? 0
            scene(t).opacity(1 - part(t, from: 2.25, over: 0.45))
        }
        .frame(width: 1920, height: 1080)
        .background { if start == nil { Color.black } }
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

    // MARK: Time

    /// How far along a part of the animation is, from 0 to 1.
    private func part(_ t: Double, from: Double, over: Double) -> Double { min(1, max(0, (t - from) / over)) }

    private func settle(_ x: Double) -> Double { 1 - pow(1 - x, 3) }
    private func glide(_ x: Double) -> Double { x < 0.5 ? 4 * x * x * x : 1 - pow(-2 * x + 2, 3) / 2 }

    // MARK: Picture

    private func scene(_ t: Double) -> some View {
        let grow = settle(part(t, from: 0.15, over: 0.6))
        let wide = part(t, from: 1.35, over: 0.4)
        let run = glide(part(t, from: 0.45, over: 0.9))
        let burst = pow(part(t, from: 1.8, over: 0.55), 3)
        return ZStack {
            Color.black
            glow(wide)
            halo(t, radius: (330 + 90 * wide) * grow * (1 + 3 * burst)).opacity(0.75 * grow)
            ZStack {
                shaft(run).opacity(grow)
                glint(at: run, strength: sin(.pi * part(t, from: 0.4, over: 1.05)))
                flare(exp(-pow((t - 1.42) / 0.17, 2)))
            }
            .frame(width: spear.width, height: spear.height)
            .scaleEffect(1 + 6 * burst)
            .offset(x: 520 * burst, y: -330 * burst)
            .blur(radius: 18 * burst)
            wash(burst)
        }
    }

    private func glow(_ strength: Double) -> some View {
        RadialGradient(colors: [Self.steel.opacity(0.45 * strength), Self.steel.opacity(0)], center: .center, startRadius: 0, endRadius: 1000)
    }

    /// A ring of light that turns slowly.
    private func halo(_ t: Double, radius: Double) -> some View {
        let r = max(1, radius)
        return AngularGradient(stops: Self.ring, center: .center, angle: .degrees(t * 80 - 120))
            .frame(width: r * 2, height: r * 2)
            .mask(RadialGradient(stops: [.init(color: .black.opacity(0.25), location: 0), .init(color: .black.opacity(0.5), location: 0.35),
                                         .init(color: .black.opacity(0.85), location: 0.62), .init(color: .black.opacity(0.4), location: 0.8),
                                         .init(color: .clear, location: 1)], center: .center, startRadius: 0, endRadius: r))
    }

    /// Dark at first. The light follows the shaft up to the tip.
    private func shaft(_ run: Double) -> some View {
        let mark = Image("Mark").resizable()
        let lit = LinearGradient(colors: [.black, .clear], startPoint: Self.axis(run * 1.25 - 0.25), endPoint: Self.axis(run * 1.25))
        return ZStack {
            Color(white: 0.035).mask(mark)
            mark.mask(lit)
            mark.mask(lit).blendMode(.plusLighter)
        }
    }

    private func glint(at run: Double, strength: Double) -> some View {
        spot(130, strength, middle: 0.45).position(place(run))
    }

    private func flare(_ strength: Double) -> some View {
        ZStack {
            spot(190, 0.9 * strength, middle: 0.3)
            streak(420 * strength, 9)
            streak(150 * strength, 7).rotationEffect(.degrees(90))
            streak(260 * strength, 6).rotationEffect(.degrees(-31))
        }
        .opacity(strength > 0.01 ? 1 : 0)
        .position(place(1))
    }

    private func spot(_ radius: Double, _ strength: Double, middle: Double) -> some View {
        RadialGradient(stops: [.init(color: .white.opacity(strength), location: 0), .init(color: Self.pale.opacity(middle * strength), location: 0.3),
                               .init(color: Self.pale.opacity(0), location: 1)], center: .center, startRadius: 0, endRadius: radius)
            .frame(width: radius * 2, height: radius * 2)
    }

    private func streak(_ length: Double, _ thickness: Double) -> some View {
        EllipticalGradient(colors: [.white, .white.opacity(0)], center: .center)
            .frame(width: max(1, length * 2), height: thickness * 2)
    }

    /// Everything turns to light, out of which the app appears.
    private func wash(_ burst: Double) -> some View {
        RadialGradient(stops: [.init(color: .white.opacity(burst), location: 0), .init(color: Self.pale.opacity(0.9 * burst), location: 0.5),
                               .init(color: Self.pale.opacity(0), location: 1)], center: .center, startRadius: 0, endRadius: 300 + 1500 * burst)
    }

    // MARK: Measures

    /// Along the spear in the picture, from the end of the shaft at 0 to the tip at 1.
    private static func axis(_ p: Double) -> UnitPoint { UnitPoint(x: 0.04 + 0.86 * p, y: 1 - 0.827 * p) }

    private func place(_ p: Double) -> CGPoint {
        let point = Self.axis(p)
        return CGPoint(x: point.x * spear.width, y: point.y * spear.height)
    }

    // White and steel, like the rest of the app.
    private static let steel = Color(red: 150 / 255, green: 165 / 255, blue: 190 / 255)
    private static let pale = Color(red: 215 / 255, green: 226 / 255, blue: 246 / 255)
    private static let ring: [Gradient.Stop] = [
        .init(color: .white, location: 0),
        .init(color: Color(red: 159 / 255, green: 176 / 255, blue: 198 / 255), location: 0.2),
        .init(color: Color(red: 63 / 255, green: 72 / 255, blue: 84 / 255), location: 0.42),
        .init(color: Color(red: 143 / 255, green: 138 / 255, blue: 128 / 255), location: 0.6),
        .init(color: Color(red: 111 / 255, green: 127 / 255, blue: 148 / 255), location: 0.8),
        .init(color: .white, location: 1),
    ]
}
