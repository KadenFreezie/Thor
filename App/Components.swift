import SwiftUI
import ImageIO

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
    @ViewBuilder var placeholder: () -> Placeholder
    @State private var image: UIImage?

    var body: some View {
        // The clear base takes the offered size, so a large image can never push the layout around.
        Color.clear
            .overlay(alignment: anchor) {
                // One that is in memory shows in the very first frame, or a card scrolled back to would blink.
                if let image = image ?? url.flatMap({ ArtLoader.shared.cached($0, maxPixel) }) {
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
                .depth(1.05)
                .overlay(alignment: .topTrailing) {
                    if let score = rating.flatMap(Double.init) {
                        Label(String(format: "%.1f", score), systemImage: "star.fill")
                            .font(.system(size: 19, weight: .bold))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(.black.opacity(0.62), in: Theme.badge)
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
                Art(url: item.art, maxPixel: 900) { TitlePlaceholder(title: item.title) }.depth(1.05)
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

/// A channel: its logo on a matching colour, with what's on now underneath.
struct ChannelCard: View {
    let item: Playable
    /// A programme to show instead of what's on now.
    var programme: Programme?
    /// What the second line says instead.
    var note: String?
    @Environment(AppModel.self) private var model
    @Environment(\.cardFocused) private var focused
    @State private var tone = Color(white: 0.16)
    @State private var now: Programme?
    /// Moves the progress line along.
    @State private var clock = Date()

    static let width: CGFloat = 300

    var body: some View {
        VStack(spacing: 0) {
            ZStack(alignment: .bottom) {
                tone
                Art(url: item.art, maxPixel: 320, fit: true) {
                    Text(item.title).font(.system(size: 26, weight: .bold)).multilineTextAlignment(.center).lineLimit(2)
                }
                .padding(.horizontal, 48)
                .padding(.vertical, 30)
                .depth(1.1)
                if let now, programme == nil { ProgressLine(value: now.progress(at: clock), track: .black.opacity(0.35), height: 5) }
            }
            .frame(height: 164)
            .overlay(alignment: .topTrailing) {
                if let quality = Quality.of(item.title) {
                    Text(quality)
                        .font(.system(size: 17, weight: .heavy))
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .background(Color.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .padding(12)
                }
            }
            VStack(alignment: .leading, spacing: 3) {
                Text((programme ?? now)?.title ?? item.title).font(.system(size: 23, weight: .semibold))
                Text(note ?? programme.map(when) ?? (now == nil ? "No guide" : item.title)).font(.system(size: 19, weight: .medium)).foregroundStyle(Theme.faint)
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 18)
            .padding(.vertical, 14)
            .background(Color(white: focused ? 0.22 : 0.12))
        }
        .frame(width: Self.width)
        .cardFrame()
        // Apart from the guide, which a logo that takes its time would hold up.
        .task(id: item.art) { if let art = item.art { tone = await ArtLoader.shared.tone(art) } }
        .task(id: "\(item.id)|\(model.guideVersion)") {
            // A page can stay open for hours, so the card follows along when one programme ends and the next begins.
            while !Task.isCancelled {
                let guide = await model.guide(item)
                guard !Task.isCancelled else { return }
                clock = Date()
                let next = guide.first { $0.isOn(at: clock) }
                if next != now { now = next }
                guard programme == nil else { return }
                try? await Task.sleep(for: .seconds(max(1, min(60, next?.end.timeIntervalSinceNow ?? 60))))
            }
        }
    }
}

extension ChannelCard {
    /// "9:30 PM · ESPN", or "Sun 1:00 PM · FOX"
    private func when(_ p: Programme) -> String {
        guard p.start > Date() else { return item.title }
        let time = p.start.timeOfDay
        let day = Calendar.current.isDateInToday(p.start) ? "" : p.start.formatted(.dateTime.weekday(.abbreviated)) + " "
        return "\(day)\(time) · \(item.title)"
    }
}

struct Rail<Content: View>: View {
    /// Nil where the cards say enough by themselves.
    let title: String?
    var viewAll: (() -> Void)?
    @ViewBuilder var content: () -> Content
    @Environment(\.pageInset) private var inset

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            if let title {
                HStack {
                    Text(title).font(.system(size: 32, weight: .bold)).foregroundStyle(.white.opacity(0.85))
                    Spacer()
                    if let viewAll { Button("View all", action: viewAll).buttonStyle(LinkStyle()) }
                }
                .padding(.leading, inset)
                .padding(.trailing, Theme.edge)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 34) { content() }
            }
            // Margins rather than padding: a card scrolled into view stops beside the sidebar, never under it.
            .contentMargins(.leading, inset, for: .scrollContent)
            .contentMargins(.trailing, Theme.edge, for: .scrollContent)
            .scrollClipDisabled()
        }
        .focusSection()
    }
}

/// The page's own name steps aside while the menu's pill says it in the same place.
private struct BelowPill: ViewModifier {
    @Environment(AppModel.self) private var model
    func body(content: Content) -> some View {
        content.opacity(model.named ? 0 : 1).animation(.easeOut(duration: 0.3), value: model.named)
    }
}

extension View {
    func belowPill() -> some View { modifier(BelowPill()) }
}

/// Large heading at the top of a page, with an optional button beside it.
struct PageHeader<Accessory: View>: View {
    let title: String
    @ViewBuilder var accessory: () -> Accessory

    var body: some View {
        HStack(spacing: 30) {
            Text(title).font(.system(size: 60, weight: .bold)).lineLimit(1).belowPill()
            Spacer()
            accessory()
        }
        .focusSection()
    }
}

/// The button that names the current category and opens the list of all of them.
struct CategoryButton: View {
    let section: Catalogue
    let name: String
    /// For use on a surface that is already glass.
    var plain = false
    /// Each change brings the highlight here.
    var summons = 0
    /// What a click does, if it isn't to open the panel.
    var open: (() -> Void)?
    @Environment(AppModel.self) private var model
    @FocusState private var focused: Bool

    var body: some View {
        Group {
            if plain { button.buttonStyle(LinkStyle()) } else { button.buttonStyle(PillStyle()) }
        }
        .focused($focused)
        .onChange(of: summons) { _, _ in focused = true }
        // Closing the list brings the highlight back here.
        .onChange(of: model.drawer) { closed, now in if now == nil, closed == .categories(section) { focused = true } }
    }

    private var button: some View {
        Button { if let open { open() } else { model.drawer = .categories(section) } } label: {
            HStack(spacing: 16) {
                Text(name).lineLimit(1)
                Image(systemName: "chevron.up.chevron.down").font(.system(size: 22, weight: .bold))
            }
        }
        .accessibilityLabel("Category: \(name)")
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
    var button = "Try again"
    var retry: (() -> Void)?
    @Environment(\.motion) private var motion

    var body: some View {
        VStack(spacing: 20) {
            Image(systemName: icon).font(.system(size: 64, weight: .light)).foregroundStyle(Theme.accent)
                .symbolEffect(.pulse, options: .repeat(.continuous), isActive: motion.icons == .lively)
            Text(title).font(.system(size: 38, weight: .bold))
            if let message {
                Text(message).font(.system(size: 27)).foregroundStyle(Theme.secondary).multilineTextAlignment(.center)
            }
            if let retry { Button(button, action: retry).buttonStyle(PillStyle()).padding(.top, 12) }
        }
        .frame(maxWidth: 820)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct LiveBadge: View {
    /// Seconds behind the broadcast.
    var behind = 0

    /// Breathes slowly, as the light on a camera does.
    private struct Dot: View {
        @Environment(\.moves) private var moves
        @State private var dim = false

        var body: some View {
            Circle().fill(Theme.accent).frame(width: 11, height: 11)
                // For the dot alone: an endless animation must never reach anything else on the page.
                .animation(moves ? Animation.easeInOut(duration: 1.1).repeatForever(autoreverses: true) : nil) { $0.opacity(dim ? 0.35 : 1) }
                .onAppear { dim = moves }
        }
    }

    var body: some View {
        HStack(spacing: 9) {
            if behind > 0 {
                Text("\(Clock.text(behind)) behind").font(.system(size: 20, weight: .heavy)).monospacedDigit()
            } else {
                Dot()
                Text("LIVE").font(.system(size: 20, weight: .heavy))
            }
        }
        .padding(.horizontal, 15)
        .padding(.vertical, 7)
        .background(Color.black.opacity(0.5), in: Theme.badge)
    }
}

/// A film or series poster that opens its page. Holding the click offers favorites.
/// Opens the page of a movie or show that was started, where it goes on from there or another episode can be picked.
struct ResumeCard: View {
    let point: ResumePoint
    @Environment(AppModel.self) private var model

    var body: some View {
        let waits = point.seconds == 0
        let card = WideCard(item: point.item, progress: waits ? nil : point.fraction,
                            note: waits ? "Next episode" : "\(max(1, (point.duration - point.seconds) / 60))m left")
        return Group {
            if let title = Title.continuing(point.item) { NavigationLink(value: title) { card } } else {
                Button { model.carryOn(point.item) } label: { card }
            }
        }
        .buttonStyle(CardStyle())
        .contextMenu {
            if !waits { Button("Start from the beginning") { model.carryOn(point.item, fromStart: true) } }
            Button("Remove from this row", role: .destructive) { model.forget(point.item) }
        }
    }
}

struct PosterLink: View {
    let title: Title
    var width: CGFloat = 232

    var body: some View {
        NavigationLink(value: title) {
            PosterCard(title: title.name, art: title.art, rating: title.rating, width: width)
        }
        .buttonStyle(CardStyle())
        .contextMenu { FavouriteButton(item: title.playable) }
        .passing()
    }
}

/// A channel card that starts playing, with its neighbours in the list a press away.
struct ChannelButton: View {
    let channels: [Playable]
    let index: Int
    @Environment(AppModel.self) private var model

    var body: some View {
        Button { model.play(channels, at: index) } label: { ChannelCard(item: channels[index]) }
            .buttonStyle(CardStyle())
            // Belongs to the button itself: around anything that moves, holding the click is unreliable.
            .contextMenu { FavouriteButton(item: channels[index]) }
            .arrive(after: index < 8 ? 0.04 * Double(index) : 0, rise: 26)
            .passing()
    }
}

struct FavouriteButton: View {
    let item: Playable
    @Environment(AppModel.self) private var model

    var body: some View {
        let on = model.isFavourite(item)
        Button { model.toggleFavourite(item) } label: {
            Label(on ? "Remove from favorites" : "Add to favorites", systemImage: on ? "heart.slash" : "heart")
        }
    }
}

/// Whether Settings > Appearance asks for the 24-hour clock. Kept here, for text that is written where the settings aren't at hand.
enum TimeOfDay {
    nonisolated(unsafe) static var full = false
}

extension Date {
    /// The time as the viewer wants to read it.
    var timeOfDay: String {
        guard TimeOfDay.full else { return formatted(date: .omitted, time: .shortened) }
        let parts = Calendar.current.dateComponents([.hour, .minute], from: self)
        return String(format: "%02d:%02d", parts.hour ?? 0, parts.minute ?? 0)
    }

    var dayAndTime: String {
        TimeOfDay.full ? "\(formatted(date: .abbreviated, time: .omitted)), \(timeOfDay)" : formatted(date: .abbreviated, time: .shortened)
    }
}
