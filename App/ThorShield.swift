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
    private static let big: CGFloat = 152

    static func height(_ shield: ShieldLook) -> CGFloat {
        switch shield {
        case .behind: return 98
        case .edge: return 74
        case .front, .none: return 56
        }
    }

    var body: some View {
        let behind = shield == .behind
        HStack(alignment: behind ? .lastTextBaseline : .center, spacing: 0) {
            title
            Spacer(minLength: 12)
            TimelineView(.periodic(from: .now, by: 5)) { context in
                Text(context.date.formatted(date: .omitted, time: .shortened))
                    .font(.system(size: 25, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(Theme.secondary)
            }
        }
        .lineLimit(1)
        .padding(.trailing, 18)
        .frame(width: Self.width, height: behind ? Self.height(shield) : 56, alignment: behind ? .bottom : .center)
        .frame(height: Self.height(shield), alignment: .top)
        .background(alignment: .topLeading) { if shield == .edge { fromEdge } }
    }

    @ViewBuilder private var title: some View {
        switch shield {
        case .none: ThorName(look: name, turns: turns).padding(.leading, 18)
        case .edge: ThorName(look: name, size: 42, turns: turns).padding(.leading, 62)
        case .front:
            HStack(spacing: 14) {
                half("ShieldSmall", 68, .leading)
                ThorName(look: name, size: 40, turns: turns)
            }
            .padding(.leading, 17)
        case .behind:
            ThorName(look: name, size: 54, turns: turns)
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
                    .offset(y: -50)
            }
            Letters(size: 54).stroke(style: StrokeStyle(lineWidth: 14, lineJoin: .round)).blendMode(.destinationOut)
        }
        .compositingGroup()
        .accessibilityHidden(true)
    }

    /// The right half, cut by the side of the panel and by its round corner.
    private var fromEdge: some View {
        half("ShieldSmall", 124, .trailing)
            .mask(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: panel ? 44 : 0, style: .continuous).frame(width: 410, height: 900).offset(y: panel ? -4 : 0)
            }
            .offset(x: -Self.place.x - (panel ? 0 : 24), y: 4 - Self.place.y)
    }

    private func half(_ image: String, _ size: CGFloat, _ side: Alignment) -> some View {
        Image(image).resizable()
            .frame(width: size, height: size)
            .frame(width: size / 2, alignment: side)
            .clipped()
            .accessibilityHidden(true)
    }
}

/// Settings > Look and Feel > Left Menu: the top of the menu with each choice, drawn by the same code as the menu itself.
struct ShieldPicker: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 18), count: 2), spacing: 22) {
            ForEach(ShieldLook.allCases, id: \.self) { look in
                let chosen = model.preferences.shieldLook == look
                Button { model.setPreferences { $0.shieldLook = look } } label: { Tile(look: look, name: model.preferences.nameLook, chosen: chosen) }
                    .buttonStyle(UnseenStyle())
                    .modifier(Sought(title: look.name))
                    .accessibilityLabel("\(look.name)\(chosen ? ", chosen" : "")")
            }
        }
        .padding(.top, 14)
        .padding(.horizontal, 10)
        .focusSection()
    }

    private struct Tile: View {
        let look: ShieldLook
        let name: NameLook
        let chosen: Bool
        @Environment(\.isFocused) private var focused

        var body: some View {
            let shape = RoundedRectangle(cornerRadius: 44, style: .continuous)
            VStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 30) {
                    MenuHeader(shield: look, name: name, turns: false)
                    home
                }
                .padding(.leading, MenuHeader.place.x)
                .padding(.top, MenuHeader.place.y)
                .frame(maxWidth: .infinity, alignment: .leading)
                .frame(height: 240, alignment: .top)
                .background(Color.white.opacity(0.07))
                .clipShape(shape)
                .overlay(shape.strokeBorder(Color.white, lineWidth: 4).padding(-8).opacity(focused ? 1 : 0))
                .scaleEffect(focused ? 1.03 : 1)
                HStack(spacing: 8) {
                    if chosen { Image(systemName: "checkmark").font(.system(size: 19, weight: .heavy)) }
                    Text(look.name).font(.system(size: 23, weight: .semibold)).lineLimit(1)
                }
                .foregroundStyle(focused || chosen ? Color.white : Theme.secondary)
            }
            .padding(.vertical, 12)
            .animation(Theme.lift, value: focused)
        }

        /// The menu's first row, for scale.
        private var home: some View {
            HStack(spacing: 20) {
                Image(systemName: "house.fill").font(.system(size: 27, weight: .semibold)).frame(width: 40)
                Text("Home").font(.system(size: 28, weight: .semibold))
            }
            .foregroundStyle(Color.white)
            .padding(.horizontal, 18)
            .frame(width: MenuHeader.width, height: 68, alignment: .leading)
            .background(Color.white.opacity(0.15), in: Capsule())
        }
    }
}
