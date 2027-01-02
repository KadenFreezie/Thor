import SwiftUI
import ImageIO

// Also part of the iPhone app: see Phone/project.yml.

/// Downloads, shrinks and caches artwork. Providers often serve 4K posters; decoding them full size would exhaust memory.
final class ArtLoader: @unchecked Sendable {
    static let shared = ArtLoader()

    private let memory = NSCache<NSString, UIImage>()
    private let tones = NSCache<NSString, AnyObject>()
    /// Addresses that gave no picture, and until when to leave them alone.
    private let blanks = NSCache<NSString, NSDate>()
    private let store = URLCache(memoryCapacity: 8 << 20, diskCapacity: 400 << 20, directory: Kept.pictures)
    private let session: URLSession
    private let flights = Flights()

    /// Bytes on disk.
    var kept: Int { store.currentDiskUsage }

    /// Memory is short: what is on screen stays there, the rest comes back from disk.
    func lighten() { memory.removeAllObjects() }

    func forget() {
        store.removeAllCachedResponses()
        memory.removeAllObjects()
        tones.removeAllObjects()
        blanks.removeAllObjects()
    }

    private init() {
        memory.totalCostLimit = 160 * 1024 * 1024
        let config = URLSessionConfiguration.default
        config.urlCache = store
        config.requestCachePolicy = .returnCacheDataElseLoad
        config.timeoutIntervalForRequest = 20
        config.httpMaximumConnectionsPerHost = 6
        if Demo.isOn { config.protocolClasses = [DemoProtocol.self] }
        session = URLSession(configuration: config)
    }

    func cached(_ url: String, _ maxPixel: Int) -> UIImage? { memory.object(forKey: key(url, maxPixel)) }

    func load(_ url: String, _ maxPixel: Int) async -> UIImage? {
        if let hit = cached(url, maxPixel) { return hit }
        // Many playlists are full of dead logos. Asking for them again on every scroll slows down the good ones.
        if let until = blanks.object(forKey: url as NSString), Date() < until as Date { return nil }
        // A card asks for its logo twice, to show and for its colour, and a channel can be on several cards.
        return await flights.join("\(maxPixel)|\(url)") { await self.fetch(url, maxPixel) }
    }

    private func fetch(_ url: String, _ maxPixel: Int) async -> UIImage? {
        if let hit = cached(url, maxPixel) { return hit }
        guard let real = JellyfinArt.address(url, width: maxPixel), let address = URL(string: real) else { return nil }
        let data: Data
        do { data = try await session.data(from: address).0 } catch {
            // Not when it is this end that has no connection, or when nobody was waiting any more.
            let code = (error as? URLError)?.code
            if !Task.isCancelled, code != .cancelled, code != .notConnectedToInternet, code != .networkConnectionLost { blank(url, for: 120) }
            return nil
        }
        guard !Task.isCancelled else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
        ]
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let small = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            blank(url, for: 1800)
            return nil
        }
        let image = UIImage(cgImage: small)
        memory.setObject(image, forKey: key(url, maxPixel), cost: small.bytesPerRow * small.height)
        return image
    }

    private func blank(_ url: String, for seconds: Double) { blanks.setObject(NSDate(timeIntervalSinceNow: seconds), forKey: url as NSString) }

    /// A card colour that suits a logo. Remembered, since it is asked for on every appearance.
    func tone(_ url: String) async -> Color {
        if let hit = tones.object(forKey: url as NSString) as? ToneBox { return hit.color }
        guard let image = await load(url, 320)?.cgImage else { return Color(white: 0.16) }
        let pick = LogoTone.pick(Self.tiny(image))
        let color = Color(red: pick.red, green: pick.green, blue: pick.blue)
        tones.setObject(ToneBox(color), forKey: url as NSString)
        return color
    }

    /// The colours of a picture's left and right side, to light a page with.
    func glow(_ url: String) async -> [Color] {
        let standby = [Theme.glowCool, Theme.glowWarm]
        guard let image = await load(url, 48)?.cgImage else { return standby }
        return zip(ArtGlow.pick(Self.tiny(image)), standby).map { pick, other in
            pick.map { Color(red: $0.red, green: $0.green, blue: $0.blue) } ?? other
        }
    }

    /// 16 by 16 pixels, premultiplied RGBA.
    private static func tiny(_ image: CGImage) -> [UInt8] {
        var pixels = [UInt8](repeating: 0, count: 16 * 16 * 4)
        pixels.withUnsafeMutableBytes { raw in
            let context = CGContext(data: raw.baseAddress, width: 16, height: 16, bitsPerComponent: 8, bytesPerRow: 64,
                                    space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            context?.draw(image, in: CGRect(x: 0, y: 0, width: 16, height: 16))
        }
        return pixels
    }

    private final class ToneBox { let color: Color; init(_ color: Color) { self.color = color } }

    private func key(_ url: String, _ maxPixel: Int) -> NSString { "\(maxPixel)|\(url)" as NSString }
}

/// One download for everyone who wants the same picture. It ends early only when nobody is left waiting.
private actor Flights {
    private var under: [String: (task: Task<UIImage?, Never>, waiting: Int)] = [:]

    func join(_ key: String, _ work: @escaping @Sendable () async -> UIImage?) async -> UIImage? {
        let task: Task<UIImage?, Never>
        if let running = under[key] {
            task = running.task
            under[key] = (task, running.waiting + 1)
        } else {
            task = Task.detached(priority: .userInitiated) { await work() }
            under[key] = (task, 1)
        }
        let image = await withTaskCancellationHandler { await task.value } onCancel: { Task { await self.leave(key, task) } }
        if !Task.isCancelled, under[key]?.task == task { under[key] = nil }
        return image
    }

    private func leave(_ key: String, _ task: Task<UIImage?, Never>) {
        guard let running = under[key], running.task == task else { return }
        if running.waiting > 1 { under[key] = (task, running.waiting - 1) } else { under[key] = nil; task.cancel() }
    }
}

struct Art<Placeholder: View>: View {
    let url: String?
    var maxPixel = 700
    var fit = false
    /// Where a picture goes that doesn't fill its place.
    var anchor = Alignment.center
    /// Shows the whole picture, and fills what is left with a blurred copy of it. Cropping cut heads off posters.
    var smart = false
    /// Width by height of the place, if known. A picture of that shape needs no blurred copy.
    var shape: CGFloat?
    @ViewBuilder var placeholder: () -> Placeholder
    @State private var image: UIImage?

    @ViewBuilder private func picture(_ image: UIImage) -> some View {
        if smart, shape.map({ abs(image.size.width / max(1, image.size.height) / $0 - 1) > 0.05 }) ?? true {
            // The blurred copy only shows where the picture doesn't reach, so the whole of it stays in view.
            ZStack {
                Image(uiImage: image).resizable().scaledToFill()
                    .blur(radius: 24).overlay(Color.black.opacity(0.45))
                Image(uiImage: image).resizable().scaledToFit()
            }
        } else {
            Image(uiImage: image)
                .resizable()
                .aspectRatio(contentMode: fit ? .fit : .fill)
        }
    }

    var body: some View {
        // The clear base takes the offered size, so a large image can never push the layout around.
        Color.clear
            .overlay(alignment: anchor) {
                // One that is in memory shows in the very first frame, or a card scrolled back to would blink.
                if let image = image ?? url.flatMap({ ArtLoader.shared.cached($0, maxPixel) }) {
                    picture(image)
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
