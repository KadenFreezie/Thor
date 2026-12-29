import SwiftUI

/// One of the kinds of motion in Settings > Appearance > Animations.
enum MotionChoice: Hashable {
    case page(PageMotion), highlight(HighlightMotion), icons(IconMotion)
}

/// The choices. The one with the highlight is played beside them.
struct MotionRows: View {
    @Binding var shown: MotionChoice?
    /// Reduce Motion is on in the Apple TV's own settings.
    let still: Bool
    @Environment(AppModel.self) private var model
    @FocusState private var focus: MotionChoice?

    var body: some View {
        let preferences = model.preferences
        PanelHeading(text: "Moving around in Thor")
        PanelRow(title: "Animations", note: still ? "Held back by Reduce Motion in the Apple TV's own settings" : "The launch animation has its own switch",
                 value: preferences.animations ? "On" : "Off") { model.setPreferences { $0.animations.toggle() } }
            .onChange(of: focus) { _, now in if let now { shown = now } }
        if preferences.animations {
            PanelHeading(text: "Changing pages")
            ForEach(PageMotion.allCases, id: \.self) { one in
                row(one.name, one.note, .page(one), preferences.pageMotion == one) { $0.pageMotion = one }
            }
            PanelHeading(text: "Moving the highlight, on cards")
            ForEach(HighlightMotion.allCases, id: \.self) { one in
                row(one.name, one.note, .highlight(one), preferences.highlightMotion == one) { $0.highlightMotion = one }
            }
            PanelHeading(text: "Icons")
            ForEach(IconMotion.allCases, id: \.self) { one in
                row(one.name, one.note, .icons(one), preferences.iconMotion == one) { $0.iconMotion = one }
            }
        }
    }

    private func row(_ title: String, _ note: String, _ choice: MotionChoice, _ on: Bool, _ change: @escaping (inout Preferences) -> Void) -> some View {
        PanelRow(title: title, note: note, icon: radio(on)) { model.setPreferences(change) }.focused($focus, equals: choice)
    }
}

/// A small Thor that keeps moving in the way of the highlighted choice, drawn by the same code as the app itself.
struct MotionStage: View {
    let shown: MotionChoice
    @Environment(\.moves) private var moves

    var body: some View {
        ZStack {
            Theme.canvas
            switch shown {
            case .page(let motion): Pages(motion: motion)
            case .highlight(let motion): Cards(motion: motion)
            case .icons(let motion): Icons(motion: motion)
            }
        }
        // Another choice starts from the beginning.
        .id(shown)
        .frame(width: 640, height: 400)
        .clipShape(RoundedRectangle(cornerRadius: 40, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 40, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 2))
        .opacity(moves ? 1 : 0.4)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// Goes up by one, again and again, while it is on screen.
    private struct Beat: ViewModifier {
        @Binding var step: Int
        let every: Double
        @Environment(\.moves) private var moves

        func body(content: Content) -> some View {
            content.task(id: moves) {
                while moves, !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(every))
                    if !Task.isCancelled { step += 1 }
                }
            }
        }
    }

    private struct Pages: View {
        let motion: PageMotion
        @State private var step = 0
        private static let walk = [0, 1, 2, 1]

        /// Whether the page that is coming lies further down in the menu.
        private var down: Bool { Self.walk[step % 4] > Self.walk[(step + 3) % 4] }

        var body: some View {
            let at = Self.walk[step % 4]
            HStack(spacing: 24) {
                VStack(spacing: 12) {
                    ForEach(0..<3, id: \.self) { i in RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.white.opacity(i == at ? 0.9 : 0.15)).frame(width: 96, height: 30) }
                    Spacer(minLength: 0)
                }
                .animation(Theme.spring, value: at)
                .zIndex(1)
                ZStack {
                    page(at).id(step).transition(PageMove(motion: motion, size: 0.5) { self.down })
                }
                .animation(.easeOut(duration: 0.2), value: step)
            }
            .padding(32)
            .environment(\.motion, Motion(page: motion))
            .modifier(Beat(step: $step, every: 1.3))
        }

        @ViewBuilder private func page(_ which: Int) -> some View {
            VStack(spacing: 16) {
                switch which {
                case 0:
                    block(0, Color(red: 0.11, green: 0.23, blue: 0.37)).frame(height: 150)
                    HStack(spacing: 16) { block(2); block(4); block(6) }
                case 1:
                    HStack(spacing: 16) { block(0, Color(white: 0.2)); block(1) }.frame(height: 110)
                    block(3)
                    block(5)
                    block(7)
                default:
                    HStack(spacing: 16) { block(0, Color(red: 0.35, green: 0.14, blue: 0.15)); block(2) }
                    HStack(spacing: 16) { block(4); block(6, Color(red: 0.11, green: 0.29, blue: 0.29)) }
                }
            }
        }

        private func block(_ turn: Int, _ color: Color = Color(white: 0.13)) -> some View {
            RoundedRectangle(cornerRadius: 16, style: .continuous).fill(color).entrance(turn, rise: 24, always: true)
        }
    }

    private struct Cards: View {
        let motion: HighlightMotion
        @State private var step = 0
        /// Its own, so that the cards of the app know nothing of it.
        @State private var trace = Trace()
        private static let walk = [0, 1, 2, 5, 4, 3]
        private static let colors = [Color(red: 0.11, green: 0.23, blue: 0.37), Color(red: 0.35, green: 0.14, blue: 0.15), Color(white: 0.2),
                                     Color(red: 0.11, green: 0.29, blue: 0.29), Color(red: 0.18, green: 0.29, blue: 0.14), Color(white: 0.16)]

        var body: some View {
            let at = Self.walk[step % 6]
            VStack(spacing: 44) {
                ForEach(0..<2, id: \.self) { line in
                    HStack(spacing: 34) { ForEach(0..<3, id: \.self) { card(line * 3 + $0, at) } }
                }
            }
            .environment(\.motion, Motion(highlight: motion))
            .environment(\.trace, trace)
            .modifier(Beat(step: $step, every: 0.8))
        }

        private func card(_ i: Int, _ at: Int) -> some View {
            Self.colors[i]
                .frame(width: 154, height: 112)
                .cardFrame()
                .environment(\.cardFocused, i == at)
                .modifier(CardMotion(focused: i == at, pressed: false))
                .zIndex(i == at ? 1 : 0)
        }
    }

    private struct Icons: View {
        let motion: IconMotion
        @State private var step = 0

        var body: some View {
            VStack(spacing: 44) {
                // One at a time, as in the app.
                HStack(spacing: 80) {
                    MovingSymbol(step % 6 == 1 ? "heart.fill" : "heart")
                    MovingSymbol(step % 6 == 3 ? "bell.fill" : "bell")
                    MovingSymbol(step % 6 == 5 ? "star.fill" : "star")
                }
                .font(.system(size: 70, weight: .semibold))
                ShieldWait(height: 120)
            }
            .environment(\.motion, Motion(icons: motion))
            .modifier(Beat(step: $step, every: motion.hasMove ? 1.3 : 0.9))
        }
    }
}
