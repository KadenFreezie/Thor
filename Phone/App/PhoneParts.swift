import SwiftUI

/// A picture from the provider or the Jellyfin server, kept on disk as on the Apple TV, with a stand-in until it is there.
struct PhoneArt: View {
    let address: String?
    var symbol = "tv"
    var fill = false
    var pixels = 500

    var body: some View {
        Art(url: address, maxPixel: pixels, fit: !fill) {
            Image(systemName: symbol).font(.title2).foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

/// How far a programme or a film has got.
struct PhoneBar: View {
    let part: Double
    @Environment(PhoneModel.self) private var model

    var body: some View {
        GeometryReader { space in
            Capsule().fill(.white.opacity(0.2))
                .overlay(alignment: .leading) { Capsule().fill(model.tint).frame(width: space.size.width * min(1, max(0, part))) }
        }
        .frame(height: 3)
    }
}

extension Programme {
    var part: Double { Date().timeIntervalSince(start) / max(1, end.timeIntervalSince(start)) }
}

/// A card gives way under the finger and springs back, the touch version of the Apple TV's lift.
struct PhonePress: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.95 : 1)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(.spring(response: 0.34, dampingFraction: 0.66), value: configuration.isPressed)
    }
}

extension View {
    /// Rows settle into place as they come onto the screen.
    func arrives() -> some View {
        scrollTransition(.interactive) { content, phase in
            content.opacity(phase.isIdentity ? 1 : 0.4).scaleEffect(phase.isIdentity ? 1 : 0.94)
        }
    }
}

/// A named row that scrolls sideways.
struct PhoneRow<Content: View>: View {
    let name: String
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            PhoneHeading(name: name).padding(.horizontal)
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: 12) {
                    content().arrives()
                }
                .padding(.horizontal)
            }
            .scrollIndicators(.hidden)
        }
    }
}

/// A channel, film or episode as a wide card, drawn as the Apple TV's.
struct PhoneCard: View {
    let item: Playable
    var part: Double?

    var body: some View {
        if item.isLive { PhoneChannelCard(item: item) } else { wide }
    }

    private var wide: some View {
        VStack(alignment: .leading, spacing: 8) {
            PhoneArt(address: item.art, symbol: "film", fill: true)
                .frame(width: 180, height: 101)
                // How far it got lies over the picture.
                .overlay(alignment: .bottom) {
                    if let part {
                        LinearGradient(colors: [.clear, .black.opacity(0.85)], startPoint: .center, endPoint: .bottom)
                            .overlay(alignment: .bottom) { PhoneBar(part: part).padding(10) }
                    }
                }
                .background(.white.opacity(0.08))
                .phoneCard()
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title).font(.caption.weight(.semibold))
                if item.kind == .episode, let line = item.subtitle { Text(line).font(.caption2).foregroundStyle(.secondary) }
            }
            .lineLimit(1)
        }
        .frame(width: 180)
    }
}

/// A channel: its logo on a matching color, with what is on now underneath.
private struct PhoneChannelCard: View {
    let item: Playable
    @Environment(PhoneModel.self) private var model
    @State private var tone = Color(white: 0.16)

    var body: some View {
        let now = model.guide(item).first
        VStack(spacing: 0) {
            ZStack(alignment: .bottom) {
                tone
                PhoneArt(address: item.art)
                    .padding(.horizontal, 30)
                    .padding(.vertical, 18)
                if let now { PhoneBar(part: now.part).padding(.horizontal, 8).padding(.bottom, 6) }
            }
            .frame(height: 96)
            VStack(alignment: .leading, spacing: 2) {
                Text(now?.title ?? item.title).font(.caption.weight(.semibold))
                Text(now == nil ? "No guide" : item.title).font(.caption2).foregroundStyle(.secondary)
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(Color(white: 0.12))
        }
        .frame(width: 170)
        .phoneCard()
        .task(id: item.art) { if let art = item.art { tone = await ArtLoader.shared.tone(art) } }
        .task(id: item.id) { await model.askGuide(item) }
    }
}

/// 2:3 poster with its title below.
struct PhonePoster: View {
    let title: Title
    var width: CGFloat? = 112

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Color.white.opacity(0.08)
                .aspectRatio(2 / 3, contentMode: .fit)
                .overlay { PhoneArt(address: title.art, symbol: "film", fill: true) }
                .overlay(alignment: .topTrailing) {
                    if let score = title.rating.flatMap({ Double($0) }), score > 0 {
                        HStack(spacing: 3) {
                            Image(systemName: "star.fill")
                            Text(score.formatted(.number.precision(.fractionLength(1))))
                        }
                            .font(.caption2.bold())
                            .padding(.horizontal, 6)
                            .padding(.vertical, 3)
                            .background(.black.opacity(0.62), in: PhoneShape.badge)
                            .padding(6)
                    }
                }
                .phoneCard()
            Text(title.name).font(.caption.weight(.medium)).foregroundStyle(.white.opacity(0.75)).lineLimit(1)
        }
        .frame(width: width)
    }
}

/// Every page is black. The accent is only for marks, never behind the page.
private struct PhoneWash: ViewModifier {
    func body(content: Content) -> some View {
        content
            .scrollContentBackground(.hidden)
            .background { Color.black.ignoresSafeArea() }
    }
}

extension View {
    func phoneWash() -> some View { modifier(PhoneWash()) }
}

/// A row's name, with a mark in the accent.
struct PhoneHeading: View {
    let name: String
    @Environment(PhoneModel.self) private var model

    var body: some View {
        HStack(spacing: 8) {
            if model.preferences.accent != "White" { Capsule().fill(model.tint).frame(width: 4, height: 18) }
            Text(name).font(.title3.bold()).lineLimit(1)
        }
    }
}

/// The Apple TV's shapes at a phone's size (App/Theme.swift): soft corners of one kind, never the round ends of a pill.
enum PhoneShape {
    static let card = RoundedRectangle(cornerRadius: 14, style: .continuous)
    static let tile = RoundedRectangle(cornerRadius: 22, style: .continuous)
    static let badge = RoundedRectangle(cornerRadius: 7, style: .continuous)
    static let button: CGFloat = 12
}

/// A switch as the Apple TV draws it. The system's knob is white, and so vanishes on the white accent.
struct PhoneSwitch: ToggleStyle {
    /// The knob's colour on the accent.
    let knob: Color

    func makeBody(configuration: Configuration) -> some View {
        HStack {
            configuration.label
            Spacer(minLength: 12)
            Capsule()
                .fill(configuration.isOn ? AnyShapeStyle(.tint) : AnyShapeStyle(Color.white.opacity(0.22)))
                .frame(width: 51, height: 31)
                .overlay(alignment: configuration.isOn ? .trailing : .leading) {
                    Circle().fill(configuration.isOn ? knob : .white).padding(2)
                }
                .animation(.snappy(duration: 0.2), value: configuration.isOn)
                .onTapGesture { configuration.isOn.toggle() }
        }
        .accessibilityRepresentation { Toggle(isOn: configuration.$isOn) { configuration.label }.toggleStyle(.switch) }
    }
}

extension View {
    /// A card as on the Apple TV: its corners, a hairline around it, and a shadow under it.
    func phoneCard(_ shape: RoundedRectangle = PhoneShape.card) -> some View {
        clipShape(shape)
            .overlay(shape.strokeBorder(.white.opacity(0.12), lineWidth: 1).allowsHitTesting(false))
            .shadow(color: .black.opacity(0.3), radius: 8, y: 5)
    }

    /// Rows as the Apple TV's settings have them: each a tile of its own.
    func thorRows() -> some View {
        listRowBackground(PhoneShape.card.fill(Color.white.opacity(0.1)).padding(.horizontal, 14).padding(.vertical, 3))
            .listRowSeparator(.hidden)
            .listRowInsets(EdgeInsets(top: 15, leading: 30, bottom: 15, trailing: 30))
    }
}

/// A page of those rows.
struct ThorList<Content: View>: View {
    @ViewBuilder var content: () -> Content

    var body: some View {
        List { content().thorRows() }.listStyle(.plain)
    }
}

/// A search field with Thor's corners: the system's own is a pill.
struct ThorSearchField: View {
    let prompt: String
    @Binding var text: String
    var submit: () -> Void = {}

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField(prompt, text: $text)
                .submitLabel(.search)
                .autocorrectionDisabled()
                .onSubmit(submit)
            if !text.isEmpty {
                Button("Clear", systemImage: "xmark.circle.fill") { text = "" }
                    .labelStyle(.iconOnly).buttonStyle(.plain).foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 14)
        .frame(height: 46)
        .background(Color.white.opacity(0.1), in: PhoneShape.card)
        .padding(.horizontal)
        .padding(.vertical, 6)
    }
}
