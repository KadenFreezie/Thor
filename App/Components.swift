import SwiftUI
import ImageIO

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
    /// How far someone got, and what to say about it, over the foot of the poster.
    var progress: Double?
    var note: String?
    @Environment(\.cardFocused) private var focused

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Art(url: art, maxPixel: 560, smart: true) { TitlePlaceholder(title: title) }
                .depth(1.05)
                .overlay(alignment: .bottom) {
                    if progress != nil || note != nil {
                        VStack(alignment: .leading, spacing: 8) {
                            if let note { Text(note).font(.system(size: 20, weight: .semibold)).lineLimit(1) }
                            if let progress { ProgressLine(value: progress, track: .white.opacity(0.3)) }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(14)
                        .padding(.top, 50)
                        .background(LinearGradient(colors: [.clear, .black.opacity(0.9)], startPoint: .top, endPoint: .bottom))
                    }
                }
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
                if let quality = Sharpness.label(item) {
                    Text(quality)
                        .font(.system(size: 17, weight: .heavy))
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .background(Color.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .padding(12)
                }
            }
            VStack(alignment: .leading, spacing: 3) {
                Text((programme ?? now)?.title ?? Sharpness.title(item)).font(.system(size: 23, weight: .semibold))
                Text(note ?? programme.map(when) ?? (now == nil ? "No guide" : Sharpness.title(item))).font(.system(size: 19, weight: .medium)).foregroundStyle(Theme.faint)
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

/// Remembers for a moment which row a swipe along it is in. The Siri remote's touch surface often adds a little up or down
/// to a sideways swipe, and that carried the highlight to another row, and the page with it. Until the swipe is over, only its
/// own row takes the highlight: every other row and button is switched off. A swipe has gaps, so it is over only a little
/// after its last step.
@MainActor @Observable final class Sideways {
    static let shared = Sideways()
    private(set) var rail: UUID?
    private var release: Task<Void, Never>?

    func swipe(in rail: UUID) {
        if self.rail != rail { self.rail = rail }
        RowTops.sideways = true
        release?.cancel()
        release = Task {
            try? await Task.sleep(for: .milliseconds(650))
            guard !Task.isCancelled else { return }
            self.rail = nil
            // The rows waking up again asks the page to scroll too: it stays put a moment longer.
            try? await Task.sleep(for: .milliseconds(400))
            if !Task.isCancelled { RowTops.sideways = false }
        }
    }
}

/// Its own view, so that only this reads the swipe and the row's cards aren't made again with it.
private struct Lockout: ViewModifier {
    /// Nil for what isn't a row: it is switched off during every swipe.
    let id: UUID?
    private let sideways = Sideways.shared

    func body(content: Content) -> some View {
        content.disabled(sideways.rail != nil && sideways.rail != id)
    }
}

/// A row the highlight goes along sideways: a swipe in it keeps the highlight in it, and a swipe in another row keeps it out.
private struct SwipeRow: ViewModifier {
    @State private var id = UUID()

    func body(content: Content) -> some View {
        content
            .onMoveCommand { if $0 == .left || $0 == .right { Sideways.shared.swipe(in: id) } else { RowTops.sideways = false } }
            .modifier(Lockout(id: id))
    }
}

extension View {
    /// For a row of cards or buttons with the highlight moving along it.
    func swipeRow() -> some View { modifier(SwipeRow()) }
    /// For a button or field that is no row, above or below one: it can't take the highlight while a row is being swiped.
    func swipeLocked() -> some View { modifier(Lockout(id: nil)) }
}

struct Rail<Content: View>: View {
    /// Nil where the cards say enough by themselves.
    let title: String?
    /// A last card that leads to all of it, the size of the row's own cards.
    var viewAll: (() -> Void)?
    var card = CGSize(width: 232, height: 348)
    @ViewBuilder var content: () -> Content
    @Environment(\.pageInset) private var inset

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            if let title {
                Text(title).font(.system(size: 32, weight: .bold)).foregroundStyle(.white.opacity(0.85))
                .padding(.leading, inset)
                .padding(.trailing, Theme.edge)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 34) {
                    content()
                    if let viewAll { ViewAllCard(size: card, action: viewAll) }
                }
                .scrollTargetLayout()
            }
            // Margins rather than padding: a card scrolled into view stops beside the sidebar, never under it.
            // The alignment is what holds it there: by itself the highlight only keeps a card clear of the screen's edge.
            .scrollTargetBehavior(.viewAligned)
            .contentMargins(.leading, inset, for: .scrollContent)
            .contentMargins(.trailing, Theme.edge, for: .scrollContent)
            .scrollClipDisabled()
        }
        .focusSection()
        .swipeRow()
    }
}

private struct ViewAllCard: View {
    let size: CGSize
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 18) {
                Image(systemName: "arrow.right").font(.system(size: 52, weight: .bold))
                Text("View all").font(.system(size: 28, weight: .semibold))
            }
            .frame(width: size.width, height: size.height)
            .background(Color(white: 0.12))
            .cardFrame()
        }
        .buttonStyle(CardStyle())
        .passing()
    }
}

/// Where each row of a page begins. Not watched by any view: a scroll reads it as it sets off.
final class RowTops: @unchecked Sendable {
    static let space = "rows"
    var all: [String: CGFloat] = ["": 0]
    /// Where the page is scrolled to right now, kept up to date by the page.
    var offset: CGFloat = 0
    /// True during and just after a sideways swipe along a row: the page holds still then.
    nonisolated(unsafe) static var sideways = false
}

/// The highlight alone only brings the cards into view, which leaves names and posters cut off. This sends that same movement
/// on to where the next row begins: one move, and the row is whole.
struct RowSnap: ScrollTargetBehavior {
    let tops: RowTops

    func updateTarget(_ target: inout ScrollTarget, context: TargetContext) {
        // A step sideways never moves the page up or down: the page went up and down with every step (each time the
        // highlight, or the rows switching off and on around it, asked it to scroll).
        if RowTops.sideways {
            target.rect.origin.y = max(0, min(tops.offset, context.contentSize.height - context.containerSize.height))
            return
        }
        let from = context.originalTarget.rect.minY, to = target.rect.minY
        guard abs(to - from) > 1 else { return }
        let all = tops.all.values.sorted()
        // Some room either way, for a highlight that asks for a little more than the row's own start.
        let row = to > from ? all.first { $0 >= to - 150 && $0 > from + 1 } : all.last { $0 <= to + 150 && $0 < from - 1 }
        if let row { target.rect.origin.y = max(0, min(row, context.contentSize.height - context.containerSize.height)) }
    }
}

extension View {
    /// One row of a page that scrolls by rows. The room above it is part of it, so that its name stays whole.
    func pageRow(_ id: String, _ tops: RowTops, room: CGFloat) -> some View {
        padding(.top, room)
            .onGeometryChange(for: CGFloat.self) { $0.frame(in: .named(RowTops.space)).minY.rounded() } action: { tops.all[id] = $0 }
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
            Image(systemName: icon).font(.system(size: 64, weight: .light)).foregroundStyle(.white)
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
            Circle().fill(Color.white).frame(width: 11, height: 11)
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
        // The same full poster as in every other row.
        let card = PosterCard(title: point.item.title, art: point.item.art, rating: point.item.rating, width: 232, progress: waits ? nil : point.fraction,
                              note: waits ? "Next episode" : "\(max(1, (point.duration - point.seconds) / 60))m left")
        let title = Title.continuing(point.item)
        let lit = card.modifier(Lights(title: title, poster: point.item.art))
        return Group {
            if let title { NavigationLink(value: title) { lit } } else {
                Button { model.carryOn(point.item) } label: { lit }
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
                .modifier(Lights(title: title, poster: title.art))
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
        Button { model.play(channels, at: index) } label: { ChannelCard(item: channels[index]).modifier(Lights(title: nil, poster: nil)) }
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
