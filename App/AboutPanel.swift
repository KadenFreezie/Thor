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

struct AboutPanel: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(spacing: 18) {
            Spacer()
            MakerFace(size: 190).padding(.bottom, 14)
            Text("Kaden Ward").font(.system(size: 48, weight: .bold))
            Text("Made Thor, for live TV and sports on Apple TV").font(.system(size: 26)).foregroundStyle(Theme.secondary)
            Button("Done") { model.drawer = .settings }.buttonStyle(PillStyle()).padding(.top, 36)
            Spacer()
            Text("Thor \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")\nPlayback by VLCKit, © VideoLAN, LGPL 2.1")
                .font(.system(size: 20)).foregroundStyle(Theme.faint).multilineTextAlignment(.center)
        }
        .padding(48)
        .frame(maxWidth: .infinity)
    }
}
