import SwiftUI

/// A picture from the provider, with a stand-in until it is there.
struct PhoneArt: View {
    let address: String?
    var symbol = "tv"
    var fill = false

    var body: some View {
        AsyncImage(url: address.flatMap(URL.init)) { image in
            image.resizable().aspectRatio(contentMode: fill ? .fill : .fit)
        } placeholder: {
            Image(systemName: symbol).font(.title2).foregroundStyle(.secondary)
        }
    }
}

/// How far a programme or a film has got.
struct PhoneBar: View {
    let part: Double

    var body: some View {
        GeometryReader { space in
            Capsule().fill(.white.opacity(0.2))
                .overlay(alignment: .leading) { Capsule().fill(.white).frame(width: space.size.width * min(1, max(0, part))) }
        }
        .frame(height: 3)
    }
}

extension Programme {
    var part: Double { Date().timeIntervalSince(start) / max(1, end.timeIntervalSince(start)) }
}
