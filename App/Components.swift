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
            Art(url: art, maxPixel: 560, smart: true, shape: 2.0 / 3) { TitlePlaceholder(title: title) }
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

/// A row of cards. It is one section for the highlight, as wide as the screen, so there is nothing of another row beside it.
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

/// What the heights of a page's rows are measured in.
private let rowSpace = "rows"

/// Scrolls a page of rows, and is the only one that does. tvOS scrolls a page with every step of the highlight, sideways too, to
/// bring the card closer to the middle. With rows that stop at the top that went wrong: a step along the row sent the page to the
/// next row, and the step after it back again. So here the page has one place for each row, and goes there only when the
/// highlight comes to another row. Which card of the row has it makes no difference.
@MainActor @Observable final class RowScroll {
    /// The top of the page, for what comes before the rows.
    nonisolated static let top = ""

    struct Move: Equatable {
        let to: CGFloat
        let glides: Bool
    }

    /// The last scroll that was asked for. The page carries it out, see RowPage.
    private(set) var move: Move?
    /// Where the page is, where it can go at most, and where it belongs. Read by RowHold, outside the main actor as far as Swift knows.
    @ObservationIgnored nonisolated(unsafe) private(set) var offset: CGFloat = 0
    @ObservationIgnored nonisolated(unsafe) private(set) var limit: CGFloat = .infinity
    @ObservationIgnored nonisolated(unsafe) private(set) var aim: CGFloat = 0
    /// The page leaves tvOS alone: the row with the highlight has no known place, or the page won't go there when asked. Holding the page then
    /// would keep that row out of sight for good, as a row tells its place only once it is near the screen.
    @ObservationIgnored nonisolated(unsafe) private(set) var free = false
    /// Where tvOS last wanted the page, and when.
    @ObservationIgnored nonisolated(unsafe) private var wanted: (y: CGFloat, at: TimeInterval) = (0, 0)
    /// How much of the page is on screen.
    @ObservationIgnored private var view: CGFloat = 0
    /// Room kept free at the top of the page for something that stays there, like Movies & TV's big picture. A row belongs that far below the top.
    @ObservationIgnored var lead: CGFloat = 0
    /// The page is on its way to a row it can't bring all the way up yet.
    @ObservationIgnored private var short = false
    @ObservationIgnored private var tops: [String: CGFloat] = [:]
    /// The row that has the highlight, or had it last.
    @ObservationIgnored private var row: String?
    /// There while the page is on its way.
    @ObservationIgnored private var watch: Task<Void, Never>?
    /// For the test log: when RowHold last wrote a line, and how often it has stepped in since.
    @ObservationIgnored nonisolated(unsafe) private var heldAt: TimeInterval = 0
    @ObservationIgnored nonisolated(unsafe) private var held = 0

    /// Where the page belongs, as far as it can get there.
    nonisolated var goal: CGFloat { max(0, min(aim, limit)) }

    /// A card or button of this row has the highlight now.
    func enter(_ id: String) {
        if id == row {
            guard watch == nil, abs(offset - goal) > 1 else { return }
            go("same row, but the page is off", glides: true)
        } else {
            row = id
            go("highlight", glides: true)
        }
    }

    /// Where a row begins. It moves when rows above it load, and the page goes along if the highlight is in it.
    func place(_ id: String, at top: CGFloat, height: CGFloat) {
        let old = tops.updateValue(top, forKey: id)
        guard old != top, id == row else { return }
        // Home's big picture often loads after the first row, and comes in above it. The page stays at its top then, as the row is still
        // in sight: only the names under its posters may hang over the edge.
        if old != nil, watch == nil, aim == 0, offset <= 1, top - lead + height <= view + 120 { return }
        go("rows moved", glides: watch != nil || old == nil)
    }

    /// The page is here now.
    func moved(to now: CGFloat) {
        offset = now
        // Nobody asked for this one: tvOS scrolled past RowHold.
        guard watch == nil, !free, row != nil, abs(now - goal) > 1 else { return }
        short = false
        settle(strayed: true)
    }

    /// The page can go this far. Rows that load make it longer, maybe while it is on its way to one it couldn't reach yet.
    func reaches(_ now: CGFloat, view: CGFloat) {
        limit = now
        self.view = view
        if watch != nil, short, let spot, min(limit, spot) > aim { go("more room", glides: true) }
    }

    /// Where the row with the highlight wants the page. The first row has only the page's margin above it, which stays on screen.
    private var spot: CGFloat? {
        guard let row, let place = row == Self.top ? 0 : tops[row] else { return nil }
        let top = row == Self.top ? 0 : place - lead
        return top < 60 ? 0 : top
    }

    private func go(_ why: String, glides: Bool) {
        guard let spot else { search(why); return }
        free = false
        aim = min(limit, spot)
        short = aim < spot
        // On its way it may be passing that very place, bound for another row.
        guard watch != nil || abs(offset - aim) > 1 else { testLog("Scroll: \(why), row \(label), stays at \(Self.points(offset)), \(size)"); return }
        ask(why, glides: glides)
        settle(strayed: false)
    }

    /// Nobody knows where the row is. tvOS does: the page goes where that wanted it, and the row tells its place as it comes near.
    private func search(_ why: String) {
        watch?.cancel()
        watch = nil
        free = true
        let recent = ProcessInfo.processInfo.systemUptime - wanted.at < 0.5
        testLog("Scroll: \(why), row \(label) has no place yet, page at \(Self.points(offset)), tvOS wanted \(recent ? Self.points(wanted.y) : "nothing"), \(size)")
        guard recent else { return }
        aim = max(0, min(limit, wanted.y))
        if abs(offset - aim) > 1 { ask("looking for it", glides: true) }
    }

    /// Looks after the page until it is where it belongs.
    private func settle(strayed: Bool) {
        watch?.cancel()
        watch = Task {
            if strayed {
                // A moment, as a page that got shorter or rows that moved are heard of just after this.
                try? await Task.sleep(for: .milliseconds(20))
                guard !Task.isCancelled else { return }
                if abs(offset - goal) > 1 { ask("tvOS moved the page, back", glides: false) }
            }
            var last = offset, quiet = 0, tries = 0
            for _ in 0..<14 {
                try? await Task.sleep(for: .milliseconds(100))
                guard !Task.isCancelled else { return }
                quiet = abs(offset - last) < 0.5 ? quiet + 1 : 0
                last = offset
                if quiet > 0, abs(offset - goal) <= 1 { break }
                // Twice, as a glide can take a moment to set off.
                guard quiet > 1 else { continue }
                if tries == 4 { break }
                // tvOS was scrolling itself at that moment, which can swallow a scroll that is asked for. Without a glide it is surer.
                tries += 1
                quiet = 0
                ask("again", glides: tries == 1 && !strayed)
            }
            let there = abs(offset - goal) <= 1
            if !there { testLog("Scroll: gave up, row \(label), page at \(Self.points(offset)), aim \(Self.points(aim)), \(size)") }
            // Far off: better tvOS's own scrolling than a highlight that can't be seen.
            if !strayed, abs(offset - goal) > 100 { free = true }
            // As far as it gets, when the page ends sooner than its rows said. From here on nothing but another row moves it.
            if there || quiet > 0 && !strayed { aim = offset }
            watch = nil
        }
    }

    private func ask(_ why: String, glides: Bool) {
        let to = goal
        testLog("Scroll: \(why), row \(label), from \(Self.points(offset)) to \(Self.points(to))\(glides ? ", glides" : "")")
        // Half a point off the second time: the same place twice would be no change, and nothing would happen.
        move = Move(to: move?.to != to ? to : to > 0 ? to - 0.5 : 0.5, glides: glides)
    }

    /// For the test log. Only now and then, as tvOS can ask with every step of the highlight.
    nonisolated func note(_ target: ScrollTarget) {
        guard abs(target.rect.minY - goal) > 1 else { return }
        held += 1
        let now = ProcessInfo.processInfo.systemUptime
        wanted = (target.rect.minY, now)
        guard now - heldAt > 0.5 else { return }
        testLog("Scroll: \(free ? "let go" : "held"), tvOS wanted \(Self.points(target.rect.minY)) (\(Self.points(target.rect.height)) high\(target.anchor == nil ? "" : ", anchored")), page at \(Self.points(offset)), aim \(Self.points(aim)), \(held)x")
        heldAt = now
        held = 0
    }

    /// The kind of row. Not all of its id: that can name a list and whose it is.
    private var label: String {
        guard let row else { return "none" }
        return row == Self.top ? "top" : String(row.prefix(while: { $0.isLetter }).prefix(12))
    }

    /// For the test log: how far the page can go, and how much of it is on screen.
    private var size: String { "end \(Self.points(limit)), \(Self.points(view)) high" }

    nonisolated private static func points(_ value: CGFloat) -> String { abs(value) < 1_000_000 ? String(Int(value.rounded())) : "?" }
}

/// Whatever scroll tvOS comes up with for the highlight ends where the page belongs already.
private struct RowHold: ScrollTargetBehavior {
    let rows: RowScroll

    func updateTarget(_ target: inout ScrollTarget, context: TargetContext) {
        // Never for a row's own scrolling, in case it gets here too.
        guard context.axes.contains(.vertical) else { return }
        rows.note(target)
        guard !rows.free else { return }
        target.rect.origin.y = rows.goal
        // A target can ask for its middle to come to the middle of the screen. This one is about the top.
        if target.anchor != nil { target.anchor = .topLeading }
    }
}

/// Keeps the scrolling in a view of its own, so that the page and its rows aren't made again with every move.
private struct RowPage: ViewModifier {
    let below: CGFloat
    let lead: CGFloat
    @Environment(\.moves) private var moves
    /// As old as the scroll view: one that is made again starts at the top, and knows no rows.
    @State private var rows = RowScroll()
    @State private var position = ScrollPosition(edge: .top)

    func body(content: Content) -> some View {
        content
            .scrollPosition($position)
            .scrollTargetBehavior(RowHold(rows: rows))
            .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y } action: { _, now in rows.moved(to: now) }
            // Two heights: how far the page can go, and how much of it is on screen.
            .onScrollGeometryChange(for: [CGFloat].self) {
                [max(0, $0.contentSize.height + $0.contentInsets.bottom - $0.containerSize.height), $0.containerSize.height]
            } action: { _, now in rows.reaches(now[0], view: now[1] - below) }
            .onChange(of: rows.move) { _, now in
                guard let now else { return }
                withAnimation(now.glides && moves ? Animation.smooth(duration: 0.32) : nil) { position.scrollTo(y: now.to) }
            }
            .environment(\.rowScroll, rows)
            .onAppear { rows.lead = lead }
    }
}

/// The room above a row is part of it, so that its name stays whole.
private struct PageRow: ViewModifier {
    let id: String
    let room: CGFloat
    @Environment(\.rowScroll) private var rows

    func body(content: Content) -> some View {
        content
            .environment(\.rowMark, rows.map { RowMark(rows: $0, id: id) })
            .padding(.top, room)
            .onGeometryChange(for: [CGFloat].self) {
                let frame = $0.frame(in: .named(rowSpace))
                return [frame.minY.rounded(), frame.height.rounded()]
            } action: { rows?.place(id, at: $0[0], height: $0[1]) }
    }
}

/// Which row something is in. Comparable, so that the cards aren't drawn again with the page.
private struct RowMark: Equatable {
    let rows: RowScroll
    let id: String

    static func == (a: RowMark, b: RowMark) -> Bool { a.rows === b.rows && a.id == b.id }
}

private struct RowTeller: ViewModifier {
    let focused: Bool
    @Environment(\.rowMark) private var mark

    func body(content: Content) -> some View {
        content.onChange(of: focused, initial: true) { _, now in if now, let mark { mark.rows.enter(mark.id) } }
    }
}

private struct RowScrollKey: EnvironmentKey { static let defaultValue: RowScroll? = nil }
private struct RowMarkKey: EnvironmentKey { static let defaultValue: RowMark? = nil }

private extension EnvironmentValues {
    var rowScroll: RowScroll? {
        get { self[RowScrollKey.self] }
        set { self[RowScrollKey.self] = newValue }
    }
    var rowMark: RowMark? {
        get { self[RowMarkKey.self] }
        set { self[RowMarkKey.self] = newValue }
    }
}

extension View {
    /// On the ScrollView of a page that goes from row to row. Its stack needs rowStack(), and each row pageRow().
    /// `below` is how much of the ScrollView hangs under the edge of the screen. The next row has to be inside the ScrollView before the highlight
    /// goes there, or it isn't made yet and can't say where it is.
    func rowPage(below: CGFloat = 0, lead: CGFloat = 0) -> some View { modifier(RowPage(below: below, lead: lead)) }
    func rowStack() -> some View { coordinateSpace(.named(rowSpace)) }
    func pageRow(_ id: String, room: CGFloat) -> some View { modifier(PageRow(id: id, room: room)) }
    /// In the style of every button that can be in such a row: says that the highlight is there. Without it the page won't scroll to it.
    /// Does nothing on other pages.
    func tellsRow(_ focused: Bool) -> some View { modifier(RowTeller(focused: focused)) }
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
