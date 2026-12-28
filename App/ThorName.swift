import CoreText
import SwiftUI

/// "Thor" at the top of the left menu, the way it was picked in Settings > Look and Start > Accent Color.
struct ThorName: View {
    let look: NameLook
    var size: CGFloat = 38
    /// Nothing turns while the menu is out of sight.
    var turns = true

    var body: some View {
        // The same letters every time, as heavy as ever. A line only goes around them.
        let word = Text("Thor").font(.system(size: size, weight: .heavy))
        Group {
            switch look {
            case .white: word.foregroundStyle(.white)
            case .fill: word.foregroundStyle(Theme.accent)
            // The paint has to reach past the word, as the line does.
            case .outline: word.foregroundStyle(.white).background { Theme.accent.padding(-20).mask(line) }
            case .rainbow: word.foregroundStyle(.white).background { RainbowWheel(turns: turns).mask(line) }
            }
        }
        .lineLimit(1)
        .fixedSize()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Thor")
    }

    /// A thin line around the letters, a hairline away from them: a white accent would vanish right against white letters.
    private var line: some View {
        let letters = Letters(size: size), gap = size * 0.034, width = size * 0.034
        return ZStack {
            letters.stroke(style: StrokeStyle(lineWidth: (gap + width) * 2, lineJoin: .round))
            Group {
                letters.stroke(style: StrokeStyle(lineWidth: gap * 2, lineJoin: .round))
                letters.fill()
            }
            .blendMode(.destinationOut)
        }
        .compositingGroup()
    }
}

/// The edges of the letters, in the place where Text draws them.
private struct Letters: Shape {
    let size: CGFloat

    func path(in rect: CGRect) -> Path {
        let font = UIFont.systemFont(ofSize: size, weight: .heavy)
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: "Thor", attributes: [.font: font]))
        let all = CGMutablePath()
        for run in CTLineGetGlyphRuns(line) as! [CTRun] {
            let count = CTRunGetGlyphCount(run)
            var glyphs = [CGGlyph](repeating: 0, count: count), places = [CGPoint](repeating: .zero, count: count)
            CTRunGetGlyphs(run, CFRange(location: 0, length: 0), &glyphs)
            CTRunGetPositions(run, CFRange(location: 0, length: 0), &places)
            for i in 0..<count {
                guard let glyph = CTFontCreatePathForGlyph(font as CTFont, glyphs[i], nil) else { continue }
                all.addPath(glyph, transform: CGAffineTransform(translationX: places[i].x, y: places[i].y))
            }
        }
        // The parts of a letter overlap in this font. Joined first, no line runs through the inside of one.
        // Type is drawn upwards from its baseline, and the screen counts down.
        return Path(all.normalized(using: .winding))
            .applying(CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: rect.minX, ty: rect.minY + font.ascender))
    }
}

/// The four looks side by side, each as it will be.
struct ThorNamePicker: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        HStack(spacing: 18) {
            ForEach(NameLook.allCases, id: \.self) { look in
                Button { model.setPreferences { $0.nameLook = look } } label: { Tile(look: look, chosen: model.preferences.nameLook == look) }
                    .buttonStyle(UnseenStyle())
                    .modifier(Sought(title: look.row))
                    .accessibilityLabel("\(look.name)\(model.preferences.nameLook == look ? ", chosen" : "")")
            }
        }
        .padding(.top, 14)
        .padding(.horizontal, 10)
        .focusSection()
    }

    private struct Tile: View {
        let look: NameLook
        let chosen: Bool
        @Environment(\.isFocused) private var focused

        var body: some View {
            let shape = RoundedRectangle(cornerRadius: 28, style: .continuous)
            VStack(spacing: 14) {
                ThorName(look: look, size: 46)
                    .frame(maxWidth: .infinity)
                    .frame(height: 104)
                    .background(Color.white.opacity(0.07), in: shape)
                    .overlay(shape.strokeBorder(Color.white, lineWidth: 4).padding(-8).opacity(focused ? 1 : 0))
                    .scaleEffect(focused ? 1.04 : 1)
                HStack(spacing: 8) {
                    if chosen { Image(systemName: "checkmark").font(.system(size: 19, weight: .heavy)) }
                    Text(look.name).font(.system(size: 23, weight: .semibold)).lineLimit(1)
                }
                .foregroundStyle(focused || chosen ? Color.white : Theme.secondary)
            }
            .padding(.vertical, 12)
            .animation(Theme.lift, value: focused)
        }
    }

    /// Takes the highlight when the search in Settings leads here, as a row does.
    private struct Sought: ViewModifier {
        let title: String
        @Environment(\.sought) private var sought
        @FocusState private var here: Bool

        func body(content: Content) -> some View {
            content.focused($here).task(id: sought) {
                guard sought == title else { return }
                try? await Task.sleep(for: .milliseconds(150))
                if !Task.isCancelled { here = true }
            }
        }
    }
}
