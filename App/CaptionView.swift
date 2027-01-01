import ThorEngine
import UIKit

/// Draws the subtitles that AetherEngine reads, over its picture and under the controls. VLC draws its own.
final class CaptionView: UIView {
    private weak var player: EnginePlayer?
    private var settings = PlayerSettings()
    private var shown: [EnginePlayer.Caption] = []
    /// What the ones on screen were laid out for.
    private var laid: (size: CGSize, aspect: Double) = (.zero, 0)
    private var ticker: Task<Void, Never>?
    /// The picture is in HDR, where white letters are much brighter than in SDR.
    var hdr = false { didSet { soften() } }

    /// A movie or an episode, which can be read aloud. Live TV's words come too late for that.
    var readable = false
    /// The language of the subtitles on show, such as "fr".
    var tongue: String?
    private var narrator: Narrator?

    /// The controls are up, so what sits low goes above the title and the timeline.
    var lifted = false { didSet { if lifted != oldValue { lay() } } }

    private func soften() { alpha = hdr && settings.softText ? 0.62 : 1 }

    init(_ player: EnginePlayer) {
        self.player = player
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        backgroundColor = .clear
        clipsToBounds = true
        ticker = Task { [weak self] in
            while !Task.isCancelled {
                self?.tick()
                // As often as the engine moves its clock.
                try? await Task.sleep(for: .milliseconds(100))
            }
        }
    }

    required init?(coder: NSCoder) { nil }

    deinit { ticker?.cancel() }

    func clear() {
        narrator?.hush()
        shown = []
        for view in subviews { view.removeFromSuperview() }
    }

    func dress(_ next: PlayerSettings) {
        guard next != settings else { return }
        settings = next
        soften()
        lay()
    }

    private func tick() {
        guard let player, window != nil else { return }
        let now = player.captions, aspect = player.aspect
        if readable, settings.readAloud {
            if narrator == nil { narrator = Narrator(player) }
            narrator?.follow(now, tongue: tongue)
        } else if narrator != nil {
            narrator?.hush()
            narrator = nil
        }
        guard laid.size != bounds.size || laid.aspect != aspect || !Self.same(now, shown) else { return }
        shown = now
        laid = (bounds.size, aspect)
        lay()
    }

    private static func same(_ a: [EnginePlayer.Caption], _ b: [EnginePlayer.Caption]) -> Bool {
        a.count == b.count && zip(a, b).allSatisfy { $0.id == $1.id && $0.runs == $1.runs && $0.image === $1.image && $0.box == $1.box }
    }

    /// Where the film's picture is, which can be smaller than the screen.
    private var picture: CGRect {
        guard laid.aspect > 0, bounds.width > 0, bounds.height > 0, settings.shape != .stretch else { return bounds }
        let wide = CGSize(width: bounds.width, height: bounds.width / laid.aspect), high = CGSize(width: bounds.height * laid.aspect, height: bounds.height)
        let size = (wide.height <= bounds.height) == (settings.shape != .fill) ? wide : high
        return CGRect(x: (bounds.width - size.width) / 2, y: (bounds.height - size.height) / 2, width: size.width, height: size.height)
    }

    private func lay() {
        for view in subviews { view.removeFromSuperview() }
        guard bounds.height > 0 else { return }
        let picture = self.picture, edge = bounds.height * 0.05
        // How far the ones at the top, in the middle and at the bottom reach by now, so that two at once don't cover each other.
        let floor = lifted ? bounds.height * 0.68 : bounds.height - edge, rise = bounds.height - edge - floor
        var top = edge, middle: CGFloat = 0, bottom = floor
        // The later one goes nearest to the edge, as on a disc.
        for caption in shown.reversed() {
            if let image = caption.image {
                let view = UIImageView(image: UIImage(cgImage: image))
                view.frame = CGRect(x: picture.minX + caption.box.minX * picture.width, y: picture.minY + caption.box.minY * picture.height,
                                    width: caption.box.width * picture.width, height: caption.box.height * picture.height)
                if view.frame.midY > bounds.height / 2 { view.frame.origin.y -= rise }
                addSubview(view)
                continue
            }
            guard let words = Words(caption.runs, settings.textStyle, size: bounds.height / Double(settings.textSize.lines), width: bounds.width * 0.84) else { continue }
            let size = words.bounds.size, corner = caption.corner.flatMap { (1...9).contains($0) ? $0 : nil } ?? 2
            let column = (corner - 1) % 3, row = (corner - 1) / 3
            var at = CGPoint(x: [edge, (bounds.width - size.width) / 2, bounds.width - edge - size.width][column], y: 0)
            if let point = caption.point {
                let x = picture.minX + point.x * picture.width, y = picture.minY + point.y * picture.height
                at = CGPoint(x: x - size.width * [0, 0.5, 1][column], y: y - size.height * [1, 0.5, 0][row])
                at.x = max(0, min(bounds.width - size.width, at.x))
                at.y = max(0, min(bounds.height - size.height, at.y))
                if at.y > bounds.height / 2 { at.y -= rise }
            } else if row == 0 {
                bottom -= size.height
                at.y = bottom
            } else if row == 1 {
                at.y = (bounds.height - size.height) / 2 + middle
                middle += size.height
            } else {
                at.y = top
                top += size.height
            }
            words.frame.origin = at
            addSubview(words)
        }
    }
}

/// The words of one subtitle with a dark edge, so that they can be read on any picture.
private final class Words: UIView {
    private let fill: NSAttributedString
    private let outline: NSAttributedString
    private let margin: CGFloat

    init?(_ runs: [EnginePlayer.Caption.Run], _ style: PlayerSettings.TextStyle, size: Double, width: Double) {
        guard runs.contains(where: { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) else { return nil }
        let line = NSMutableParagraphStyle()
        line.alignment = .center
        line.lineBreakMode = .byWordWrapping
        let inside = NSMutableAttributedString(), around = NSMutableAttributedString()
        for run in runs {
            var font = UIFont.systemFont(ofSize: size, weight: style.isBold || run.isBold ? .bold : .medium)
            if run.isItalic, let slanted = font.fontDescriptor.withSymbolicTraits(font.fontDescriptor.symbolicTraits.union(.traitItalic)) { font = UIFont(descriptor: slanted, size: size) }
            let color = run.color ?? style.color
            var look: [NSAttributedString.Key: Any] = [.font: font, .paragraphStyle: line]
            if run.isUnderlined { look[.underlineStyle] = NSUnderlineStyle.single.rawValue }
            look[.foregroundColor] = UIColor(red: CGFloat(color >> 16 & 255) / 255, green: CGFloat(color >> 8 & 255) / 255, blue: CGFloat(color & 255) / 255, alpha: 1)
            inside.append(NSAttributedString(string: run.text, attributes: look))
            look[.foregroundColor] = UIColor.black
            look[.strokeColor] = UIColor.black
            // In percent of the letters' size. Above 0 draws the edge alone.
            look[.strokeWidth] = 12
            around.append(NSAttributedString(string: run.text, attributes: look))
        }
        fill = inside
        outline = around
        margin = ceil(size * 0.12)
        let room = inside.boundingRect(with: CGSize(width: width, height: .greatestFiniteMagnitude), options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil)
        super.init(frame: CGRect(x: 0, y: 0, width: ceil(room.width) + margin * 2, height: ceil(room.height) + margin * 2))
        isOpaque = false
        backgroundColor = .clear
    }

    required init?(coder: NSCoder) { nil }

    override func draw(_ rect: CGRect) {
        let inner = bounds.insetBy(dx: margin, dy: margin), options: NSStringDrawingOptions = [.usesLineFragmentOrigin, .usesFontLeading]
        outline.draw(with: inner, options: options, context: nil)
        fill.draw(with: inner, options: options, context: nil)
    }
}
