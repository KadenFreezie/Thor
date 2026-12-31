import SwiftUI

/// The top of the left menu: Thor's name with half of the icon's shield, and the time.
struct MenuHeader: View {
    let shield: ShieldLook
    let name: NameLook
    /// Nothing turns while the menu is out of sight.
    var turns = true
    /// Whether there is a panel around the menu. Without one, a shield from the edge comes from the edge of the TV.
    var panel = true

    /// Where this starts inside the panel.
    static let place = CGPoint(x: 14, y: 38)
    static let width: CGFloat = 382
    /// The same with every shield, so that the rows below never move. A bigger shield uses the empty space around it.
    static let height: CGFloat = 56
    private static let big: CGFloat = 134

    var body: some View {
        let behind = shield == .behind
        HStack(alignment: behind ? .lastTextBaseline : .center, spacing: 0) {
            title
            Spacer(minLength: 12)
            TimelineView(.periodic(from: .now, by: 5)) { context in
                Text(context.date.timeOfDay)
                    .font(.system(size: 25, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(Theme.secondary)
            }
        }
        .lineLimit(1)
        .padding(.trailing, 18)
        .frame(width: Self.width, height: Self.height, alignment: behind ? .bottom : .center)
        // Lower than the others by as much as the shield needs above it.
        .offset(y: behind ? 19 : 0)
        .background(alignment: .topLeading) { if shield == .edge { fromEdge } }
    }

    @ViewBuilder private var title: some View {
        switch shield {
        case .none: ThorName(look: name, turns: turns).padding(.leading, 18)
        case .edge: ThorName(look: name, size: 42, turns: turns).padding(.leading, 50)
        case .front:
            HStack(spacing: 14) {
                half("ShieldSmall", 68, .leading)
                ThorName(look: name, size: 40, turns: turns)
            }
            .padding(.leading, 17)
        case .behind:
            ThorName(look: name, size: 48, turns: turns)
                .background { crest }
                .frame(width: Self.big)
                .padding(.leading, 17)
        }
    }

    /// The top half, rising behind the word. Around the letters it is cut away, or they would be lost on its pale middle.
    private var crest: some View {
        ZStack {
            Color.clear.overlay(alignment: .top) {
                Image("Shield").resizable()
                    .frame(width: Self.big, height: Self.big)
                    .frame(height: Self.big / 2, alignment: .top)
                    .clipped()
                    .mask(LinearGradient(stops: [.init(color: .black, location: 0.72), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom))
                    .offset(y: -44)
            }
            Letters(size: 48).stroke(style: StrokeStyle(lineWidth: 12.5, lineJoin: .round)).blendMode(.destinationOut)
        }
        .compositingGroup()
        .accessibilityHidden(true)
    }

    /// The right half, cut by the side of the panel and by its round corner.
    private var fromEdge: some View {
        half("ShieldSmall", 100, .trailing)
            .mask(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: panel ? 44 : 0, style: .continuous).frame(width: 410, height: 900).offset(y: panel ? -12 : 0)
            }
            .offset(x: -Self.place.x - (panel ? 0 : 24), y: 12 - Self.place.y)
    }

    private func half(_ image: String, _ size: CGFloat, _ side: Alignment) -> some View {
        Image(image).resizable()
            .frame(width: size, height: size)
            .frame(width: size / 2, alignment: side)
            .clipped()
            .accessibilityHidden(true)
    }
}
