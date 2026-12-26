import SwiftUI

/// Kaden's moving picture, round and small.
struct MakerFace: View {
    let size: CGFloat
    @State private var frames: [UIImage]?
    @MainActor private static var ready: [UIImage]?

    var body: some View {
        ZStack {
            Color(white: 0.12)
            if let frames { MovingImage(frames: frames, step: 7.63 / 92) }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .overlay(RoundedRectangle(cornerRadius: size / 2, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 2))
        .accessibilityHidden(true)
        .task {
            if Self.ready == nil, let file = Bundle.main.url(forResource: "about", withExtension: "jpg") {
                Self.ready = await Task.detached { (try? Data(contentsOf: file)).flatMap(ProfilePhoto.frames) }.value
            }
            frames = Self.ready
        }
    }
}
