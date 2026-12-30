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

/// A channel, film or episode as a wide card.
struct PhoneCard: View {
    let item: Playable
    var part: Double?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            PhoneArt(address: item.art, symbol: item.isLive ? "tv" : "film", fill: !item.isLive)
                .padding(item.isLive ? 10 : 0)
                .frame(width: 150, height: 86)
                .background(.white.opacity(0.08))
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            if let part { PhoneBar(part: part) }
            Text(item.title).font(.caption).lineLimit(1)
            if item.kind == .episode, let line = item.subtitle { Text(line).font(.caption2).foregroundStyle(.secondary).lineLimit(1) }
        }
        .frame(width: 150)
    }
}

/// 2:3 poster with its title below.
struct PhonePoster: View {
    let title: Title
    var width: CGFloat? = 112

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Color.white.opacity(0.08)
                .aspectRatio(2 / 3, contentMode: .fit)
                .overlay { PhoneArt(address: title.art, symbol: "film", fill: true) }
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            Text(title.name).font(.caption).lineLimit(1)
        }
        .frame(width: width)
    }
}

/// The accent as light from the top of a page. White, the usual one, leaves it black.
private struct PhoneWash: ViewModifier {
    @Environment(PhoneModel.self) private var model

    func body(content: Content) -> some View {
        let white = model.preferences.accent == "White"
        content
            .scrollContentBackground(white ? .automatic : .hidden)
            .background {
                ZStack(alignment: .top) {
                    Color.black
                    if !white {
                        LinearGradient(colors: [model.tint.opacity(0.32), .clear], startPoint: .top, endPoint: .bottom).frame(height: 420)
                    }
                }
                .ignoresSafeArea()
            }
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
