import CoreText
import SwiftUI

/// "Thor" at the top of the left menu, the way it was picked in Settings > Appearance > Left Menu.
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
struct Letters: Shape {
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

/// Takes the highlight when the search in Settings leads here, as a row does.
struct Sought: ViewModifier {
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
