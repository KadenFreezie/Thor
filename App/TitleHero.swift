import SwiftUI

/// Shows up only if nothing has taken its place in a moment.
private struct Late<Content: View>: View {
    @ViewBuilder let content: Content
    @State private var shown = false

    var body: some View {
        content.opacity(shown ? 1 : 0)
            .task {
                try? await Task.sleep(for: .milliseconds(700))
                if !Task.isCancelled { shown = true }
            }
    }
}

/// Name, facts and plot of the highlighted title. What the list says is there at once, the rest follows.
struct HeroFacts: View {
    let title: Title?
    let point: ResumePoint?
    let glance: TitleGlance?
    let detail: TitleDetail?
    let extra: TitleExtra?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let logo = glance?.logo ?? extra?.logo {
                Art(url: logo, maxPixel: 900, fit: true, anchor: .leading) { Late { name }.id(logo).transition(.identity) }
                    .frame(width: 560, height: 124)
                    .accessibilityLabel(title?.name ?? "")
            } else {
                // A logo may still be on its way, and the words would show through it as it fades in.
                Late { name }.id(title?.id).transition(.identity).frame(height: 124, alignment: .leading)
            }
            HStack(spacing: 18) {
                if let point {
                    Facts(items: [point.item.subtitle, point.seconds == 0 ? "Next episode" : "\(max(1, (point.duration - point.seconds) / 60)) minutes left"])
                } else {
                    Facts(items: [rating, year, length, genre])
                }
                ForEach(badges, id: \.self) { badge in
                    Text(badge).font(.system(size: 20, weight: .bold)).fixedSize().padding(.horizontal, 11).padding(.vertical, 4)
                        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Color.white.opacity(0.45), lineWidth: 1.5))
                }
            }
            if let plot = glance?.plot ?? detail?.plot ?? extra?.plot {
                Text(plot).font(.system(size: 26)).foregroundStyle(.white.opacity(0.85)).lineLimit(3)
            }
        }
        .frame(width: 960, alignment: .leading)
        .shadow(color: .black.opacity(0.6), radius: 12, y: 2)
    }

    private var name: some View {
        Text(title?.name ?? point?.item.title ?? "").font(.system(size: 60, weight: .heavy)).lineLimit(2).minimumScaleFactor(0.6)
    }

    private var rating: String? { (title?.rating.flatMap(Double.init) ?? extra?.score).flatMap { $0 > 0 ? String(format: "★ %.1f", $0) : nil } }

    private var year: String? {
        switch title {
        case .movie(let one)?: return one.year.map(String.init) ?? detail?.year
        case .series(let one)?: return one.year.map(String.init) ?? detail?.year
        case nil: return nil
        }
    }

    private var length: String? {
        guard let minutes = glance?.minutes ?? extra?.minutes else { return detail?.duration }
        return minutes >= 60 ? "\(minutes / 60) h \(minutes % 60) min" : "\(minutes) min"
    }

    /// The first two: some titles come with ten.
    private var genre: String? {
        let own: String?
        switch title {
        case .movie(let one)?: own = one.genre
        case .series(let one)?: own = one.genre
        case nil: own = nil
        }
        return (own ?? detail?.genre).map { $0.split(separator: ",").prefix(2).map { $0.trimmingCharacters(in: .whitespaces) }.joined(separator: ", ") }
    }

    private var badges: [String] { [glance?.age ?? detail?.age ?? extra?.age].compactMap { $0 } + (detail?.badges ?? []) }
}

/// The highlighted title's picture over the whole screen, darker to the left and towards the rows. Without one, its poster lights the page.
/// The last picture stays until the next one is there, so the screen never goes black in between.
struct HeroBackdrop: View {
    let wide: String?
    let poster: String?
    @Environment(\.moves) private var moves
    @State private var shown: Shown?

    private struct Shown {
        let url: String
        let image: UIImage
        let soft: Bool
    }

    private struct Wish: Equatable { let wide: String?; let poster: String? }

    var body: some View {
        ZStack {
            if let shown {
                // The clear base takes the screen's size, so the picture can't push it around.
                Color.clear
                    .overlay {
                        Image(uiImage: shown.image).resizable().interpolation(.high).aspectRatio(contentMode: .fill)
                            .blur(radius: shown.soft ? 50 : 0, opaque: true)
                    }
                    .clipped()
                    .opacity(shown.soft ? 0.45 : 0.9)
                    .id(shown.url)
                    .transition(.opacity)
            }
            LinearGradient(stops: [.init(color: Theme.canvas.opacity(0.92), location: 0), .init(color: Theme.canvas.opacity(0.6), location: 0.36), .init(color: .clear, location: 0.72)],
                           startPoint: .leading, endPoint: .trailing)
            LinearGradient(stops: [.init(color: Theme.canvas.opacity(0.55), location: 0), .init(color: .clear, location: 0.2), .init(color: .clear, location: 0.36),
                                   .init(color: Theme.canvas.opacity(0.9), location: 0.68), .init(color: Theme.canvas, location: 1)],
                           startPoint: .top, endPoint: .bottom)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .task(id: Wish(wide: wide, poster: poster)) { await load() }
    }

    private func load() async {
        // Going past a row of posters loads nothing.
        try? await Task.sleep(for: .milliseconds(70))
        guard !Task.isCancelled else { return }
        // A wide picture that has to be fetched first takes a moment. Meanwhile the poster, which is at hand, shows the change.
        if let wide, ArtLoader.shared.cached(wide, 1920) == nil, let poster, let image = await ArtLoader.shared.load(poster, 48) {
            show(Shown(url: poster, image: image, soft: true))
        }
        if let wide, let image = await ArtLoader.shared.load(wide, 1920) {
            show(Shown(url: wide, image: image, soft: false))
        } else if !Task.isCancelled, let poster, let image = await ArtLoader.shared.load(poster, 48) {
            show(Shown(url: poster, image: image, soft: true))
        } else {
            show(nil)
        }
    }

    private func show(_ next: Shown?) {
        guard !Task.isCancelled, next?.url != shown?.url else { return }
        withAnimation(moves ? Animation.easeOut(duration: 0.2) : nil) { shown = next }
    }
}

// MARK: The picture follows the highlight

private struct LightKey: EnvironmentKey { static let defaultValue: ((Spotlight.Stage, Bool) -> Void)? = nil }

extension EnvironmentValues {
    /// For a page that puts the picture of the highlighted card behind itself. The flag says whether the card has the highlight.
    var light: ((Spotlight.Stage, Bool) -> Void)? {
        get { self[LightKey.self] }
        set { self[LightKey.self] = newValue }
    }
}

/// Goes on what is inside a card's button, where the highlight is known.
struct Lights: ViewModifier {
    let title: Title?
    let poster: String?
    @Environment(\.cardFocused) private var focused
    @Environment(\.light) private var light
    @Environment(AppModel.self) private var model

    func body(content: Content) -> some View {
        content.onChange(of: focused) { _, now in
            light?(Spotlight.Stage(wide: title.flatMap { model.glance($0) }?.backdrop, poster: poster), now)
        }
    }
}
