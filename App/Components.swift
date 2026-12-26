import SwiftUI
import ImageIO

/// Downloads, shrinks and caches artwork. Providers often serve 4K posters; decoding them full size would exhaust memory.
final class ArtLoader: @unchecked Sendable {
    static let shared = ArtLoader()

    private let memory = NSCache<NSString, UIImage>()
    private let session: URLSession

    private init() {
        memory.totalCostLimit = 160 * 1024 * 1024
        let config = URLSessionConfiguration.default
        config.urlCache = URLCache(memoryCapacity: 8 << 20, diskCapacity: 400 << 20)
        config.requestCachePolicy = .returnCacheDataElseLoad
        config.timeoutIntervalForRequest = 20
        config.httpMaximumConnectionsPerHost = 6
        if Demo.isOn { config.protocolClasses = [DemoProtocol.self] }
        session = URLSession(configuration: config)
    }

    func cached(_ url: String, _ maxPixel: Int) -> UIImage? { memory.object(forKey: key(url, maxPixel)) }

    func load(_ url: String, _ maxPixel: Int) async -> UIImage? {
        if let hit = cached(url, maxPixel) { return hit }
        guard let address = URL(string: url), let (data, _) = try? await session.data(from: address),
              !Task.isCancelled else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
        ]
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let small = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        let image = UIImage(cgImage: small)
        memory.setObject(image, forKey: key(url, maxPixel), cost: small.bytesPerRow * small.height)
        return image
    }

    private func key(_ url: String, _ maxPixel: Int) -> NSString { "\(maxPixel)|\(url)" as NSString }
}

struct Art<Placeholder: View>: View {
    let url: String?
    var maxPixel = 700
    var fit = false
    @ViewBuilder var placeholder: () -> Placeholder
    @State private var image: UIImage?

    var body: some View {
        // The clear base takes the offered size, so a large image can never push the layout around.
        Color.clear
            .overlay {
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .aspectRatio(contentMode: fit ? .fit : .fill)
                        .transition(.opacity)
                } else {
                    placeholder()
                }
            }
            .clipped()
            .task(id: url) {
                guard let url, !url.isEmpty else { image = nil; return }
                if let hit = ArtLoader.shared.cached(url, maxPixel) { image = hit; return }
                image = nil
                let loaded = await ArtLoader.shared.load(url, maxPixel)
                guard !Task.isCancelled else { return }
                withAnimation(.easeOut(duration: 0.3)) { image = loaded }
            }
    }
}

struct TitlePlaceholder: View {
    let title: String

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(white: 0.17), Color(white: 0.09)], startPoint: .top, endPoint: .bottom)
            Text(title)
                .font(.system(size: 26, weight: .semibold))
                .multilineTextAlignment(.center)
                .foregroundStyle(Theme.secondary)
                .lineLimit(4)
                .padding(20)
        }
    }
}

struct ChannelLogo: View {
    let item: Playable
    var size = CGSize(width: 96, height: 60)

    var body: some View {
        Art(url: item.art, maxPixel: 320, fit: true) {
            Image(systemName: "tv").font(.system(size: size.height * 0.45)).foregroundStyle(Theme.faint)
        }
        .padding(8)
        .frame(width: size.width, height: size.height)
        .background(Color(white: 0.13), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

/// 2:3 poster with its title below.
struct PosterCard: View {
    let title: String
    let art: String?
    var rating: String?
    var width: CGFloat = 250
    @Environment(\.cardFocused) private var focused

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Art(url: art, maxPixel: 560) { TitlePlaceholder(title: title) }
                .overlay(alignment: .topTrailing) {
                    if let score = rating.flatMap(Double.init) {
                        Label(String(format: "%.1f", score), systemImage: "star.fill")
                            .font(.system(size: 19, weight: .bold))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(.black.opacity(0.62), in: Capsule())
                            .padding(12)
                    }
                }
                .frame(width: width, height: width * 1.5)
                .cardFrame()
            Text(title)
                .font(.system(size: 25, weight: .medium))
                .foregroundStyle(focused ? Color.white : Theme.secondary)
                .lineLimit(1)
                .frame(width: width, alignment: .leading)
                .offset(y: focused ? 14 : 0)
        }
    }
}

/// 16:9 card, with progress and time left over the picture.
struct WideCard: View {
    let item: Playable
    var progress: Double?
    var note: String?
    @Environment(\.cardFocused) private var focused
    private let size = CGSize(width: 420, height: 236)

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            ZStack(alignment: .bottom) {
                if item.isLive {
                    LinearGradient(colors: [Color(white: 0.18), Color(white: 0.08)], startPoint: .top, endPoint: .bottom)
                    Art(url: item.art, maxPixel: 420, fit: true) { TitlePlaceholder(title: item.title) }
                        .padding(item.art == nil ? 0 : 46)
                } else {
                    Art(url: item.art, maxPixel: 900) { TitlePlaceholder(title: item.title) }
                }
                if progress != nil || note != nil {
                    LinearGradient(colors: [.clear, .black.opacity(0.85)], startPoint: .center, endPoint: .bottom)
                    HStack(spacing: 14) {
                        if let progress { ProgressLine(value: progress, track: .white.opacity(0.3)) }
                        if let note { Text(note).font(.system(size: 20, weight: .semibold)).fixedSize() }
                    }
                    .padding(18)
                }
            }
            .frame(width: size.width, height: size.height)
            .cardFrame()
            VStack(alignment: .leading, spacing: 3) {
                Text(item.title)
                    .font(.system(size: 26, weight: .semibold))
                    .foregroundStyle(focused ? Color.white : Color.white.opacity(0.85))
                if let subtitle = item.subtitle {
                    Text(subtitle).font(.system(size: 21)).foregroundStyle(Theme.faint)
                }
            }
            .lineLimit(1)
            .frame(width: size.width, alignment: .leading)
            .offset(y: focused ? 10 : 0)
        }
    }
}

struct ProgressLine: View {
    let value: Double
    var tint: Color = .white
    var track: Color = .white.opacity(0.18)
    var height: CGFloat = 6

    var body: some View {
        GeometryReader { box in
            ZStack(alignment: .leading) {
                Capsule().fill(track)
                Capsule().fill(tint).frame(width: max(height, box.size.width * min(1, max(0, value))))
            }
        }
        .frame(height: height)
    }
}

struct Rail<Content: View>: View {
    let title: String
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 26) {
            Text(title)
                .font(.system(size: 36, weight: .bold))
                .padding(.horizontal, Theme.edge)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 38) { content() }
                    .padding(.horizontal, Theme.edge)
            }
            .scrollClipDisabled()
        }
        .focusSection()
    }
}

/// "2024 · Drama · 1h 52m"
struct Facts: View {
    let items: [String?]

    var body: some View {
        Text(items.compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: "  ·  "))
            .font(.system(size: 25, weight: .medium))
            .foregroundStyle(.white.opacity(0.82))
            .lineLimit(1)
    }
}

struct Notice: View {
    let icon: String
    let title: String
    var message: String?
    var retry: (() -> Void)?

    var body: some View {
        VStack(spacing: 20) {
            Image(systemName: icon).font(.system(size: 64, weight: .light)).foregroundStyle(Theme.accent)
            Text(title).font(.system(size: 38, weight: .bold))
            if let message {
                Text(message).font(.system(size: 27)).foregroundStyle(Theme.secondary).multilineTextAlignment(.center)
            }
            if let retry { Button("Try again", action: retry).buttonStyle(PillStyle()).padding(.top, 12) }
        }
        .frame(maxWidth: 820)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
