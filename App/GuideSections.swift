import CoreText
import SwiftUI

/// The measures of each way to open the sections, for the guide itself and for its small copy in Settings.
extension SectionStyle {
    var width: CGFloat {
        switch self {
        case .unfold, .logos: return 320
        case .push: return 400
        case .drop: return 420
        }
    }
    /// How far the timeline moves over.
    var shift: CGFloat {
        switch self {
        case .unfold, .drop: return 0
        case .push: return 420
        case .logos: return 334
        }
    }
    /// What is left of the column with the channels' names.
    var names: CGFloat { self == .logos ? 128 : 320 }
    /// How far the list reaches up over the picture, and in from the left.
    var rise: CGFloat { self == .drop ? 92 : 0 }
    var place: CGFloat { self == .drop ? 24 : 0 }
    var radius: CGFloat { self == .drop ? 48 : 37 }
    var pace: Animation {
        switch self {
        case .unfold: return .smooth(duration: 0.24)
        case .push, .logos: return .smooth(duration: 0.2)
        case .drop: return .spring(response: 0.3, dampingFraction: 0.84)
        }
    }
}

/// How the list comes and goes, with the panel it lies on.
struct SectionMove: Transition {
    let style: SectionStyle
    /// From the edge of the screen to the list.
    var edge: CGFloat = 0

    @ViewBuilder func body(content: Content, phase: TransitionPhase) -> some View {
        let here = phase.isIdentity
        switch style {
        case .unfold:
            // Closed, it is as high as the strip with the section's name.
            content
                .solidPanel(radius: style.radius)
                .mask {
                    GeometryReader { box in
                        RoundedRectangle(cornerRadius: style.radius, style: .continuous).frame(width: box.size.width, height: here ? box.size.height : 74)
                    }
                }
                .opacity(here ? 1 : 0)
        case .push, .logos:
            content
                .solidPanel(radius: style.radius)
                .offset(x: here ? 0 : -60)
                .opacity(here ? 1 : 0)
        case .drop:
            content
                .opacity(here ? 1 : 0)
                .background { drop(here) }
        }
    }

    /// As in the left menu: two pieces of glass that melt together while they are close, which ties the drop to the edge.
    private func drop(_ here: Bool) -> some View {
        GeometryReader { box in
            let level = box.size.height * 0.4
            GlassEffectContainer(spacing: 60) {
                ZStack(alignment: .topLeading) {
                    glass(CGRect(x: here ? -edge - 320 : -edge - 60, y: level - 100, width: 40, height: 200), radius: 20)
                    glass(here ? CGRect(origin: .zero, size: box.size) : CGRect(x: -edge - 126, y: level - 50, width: 100, height: 100), radius: here ? style.radius : 50)
                }
                .frame(width: box.size.width, height: box.size.height, alignment: .topLeading)
            }
        }
    }

    private func glass(_ place: CGRect, radius: CGFloat) -> some View {
        Color.clear.frame(width: place.width, height: place.height).glassPanel(radius: radius).offset(x: place.minX, y: place.minY)
    }
}

/// Darkens the page behind the drop.
struct SectionShade: View {
    var body: some View {
        // Far past what it lies on, so that it reaches every edge of the screen.
        Color.black.opacity(0.5).padding(-2000).allowsHitTesting(false).accessibilityHidden(true)
    }
}

/// One playlist's part of the list, behind its square.
struct PlaylistSide: Identifiable, Equatable {
    /// Nil for the main one.
    let mark: String?
    let name: String
    let number: Int
    /// One for each group, made once.
    let lines: [Line]
    /// Where each group stands in the list.
    let place: [String: Int]
    /// How far down each line begins, and at the end how high they are together. Rows that aren't built leave exactly this much room.
    let tops: [CGFloat]
    /// The heights are fixed, so that the room is right.
    static let row: CGFloat = 72, gap: CGFloat = 5, head: CGFloat = 45
    struct Line: Identifiable, Equatable {
        let id: String
        let name: String
        /// Stands above the first group under it.
        let heading: String?
    }
    init(mark: String?, name: String, number: Int, runs: [SectionRun]) {
        self.mark = mark
        self.name = name
        self.number = number
        var seen = Set<String>(), lines: [Line] = []
        for run in runs {
            var heading = run.heading
            for row in run.rows where seen.insert(row.id).inserted {
                lines.append(Line(id: row.id, name: row.name, heading: heading))
                heading = nil
            }
        }
        self.lines = lines
        var place: [String: Int] = [:], tops: [CGFloat] = [0]
        for (i, line) in lines.enumerated() {
            place[line.id] = i
            tops.append(tops[i] + (line.heading == nil ? 0 : Self.head) + Self.row + Self.gap)
        }
        self.place = place
        self.tops = tops
    }
    var id: String { Self.id(mark) }
    /// Also what the highlight knows the square by.
    static func id(_ mark: String?) -> String { "side:\(mark ?? "")" }
}

/// The guide's sections, one under the other.
struct SectionList: View {
    /// The unseen strip along the list's right side. Going right from any row lands on it.
    static let exit = "exit"
    static let edit = "edit"

    let groups: [Category]
    /// The same under their headings, for each playlist.
    let sides: [PlaylistSide]
    /// The playlist on show.
    let side: String
    /// Nil where the viewer may not say which comes first.
    let makeDefault: ((PlaylistSide) -> Void)?
    /// Channels in each, where they are known.
    let counts: [String: Int]
    let current: String?
    let radius: CGFloat
    var focus: FocusState<String?>.Binding
    let pick: (String) -> Void
    /// Closes the list and opens a panel.
    let open: (Drawer) -> Void
    let hide: (Category) -> Void
    @Environment(AppModel.self) private var model

    private var shown: PlaylistSide? { sides.first { $0.id == side } ?? sides.first }

    var body: some View {
        VStack(spacing: 0) {
            if sides.count > 1 { squares }
            list
        }
        .focusSection()
        .overlay(alignment: .trailing) {
            Button {} label: { Color.white.opacity(0.001).frame(width: 8).frame(maxHeight: .infinity) }
                .buttonStyle(UnseenStyle())
                .focused(focus, equals: Self.exit)
                .accessibilityHidden(true)
                .offset(x: 9)
        }
    }

    private var squares: some View {
        HStack(spacing: 14) {
            ForEach(sides) { one in
                Button {} label: {
                    VStack(spacing: 4) {
                        Text("\(one.number)").font(.system(size: 40, weight: .bold))
                        Text(one.name).font(.system(size: 20, weight: .semibold)).opacity(0.7).lineLimit(1)
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 86)
                }
                .buttonStyle(RowStyle(selected: one.id == side))
                .focused(focus, equals: one.id)
                .contextMenu {
                    if let makeDefault { Button { makeDefault(one) } label: { Label("Make default", systemImage: "pin") } }
                }
            }
        }
        .padding([.horizontal, .top], 15)
        .focusSection()
    }

    @ViewBuilder private var list: some View {
        if let shown {
            SectionLines(side: shown, groups: groups, counts: counts, current: current, kids: model.profile.kids, radius: radius, focus: focus, pick: pick, open: open, hide: hide)
                .equatable()
                // Another playlist's list starts where it should, not where the last one was.
                .id(side)
        }
    }

}

/// The rows of the list, apart from what has the highlight: a step through hundreds of groups then draws none of this again.
private struct SectionLines: View, Equatable {
    let side: PlaylistSide
    let groups: [Category]
    let counts: [String: Int]
    let current: String?
    let kids: Bool
    let radius: CGFloat
    var focus: FocusState<String?>.Binding
    let pick: (String) -> Void
    let open: (Drawer) -> Void
    let hide: (Category) -> Void
    /// The row in the middle of what is on screen, and the highlighted one, which stays built when the list is far from it.
    @State private var middle: Int?
    @State private var held: Int?
    /// Set once the list stands at its first row: before that, where it is says nothing.
    @State private var ready = false

    /// Only the rows around what is on screen exist, so that hundreds of groups cost no more than a few. They change every `turn` rows.
    private static let turn = 4, reach = 16

    private var at: Int { middle ?? (current.flatMap { side.place[$0] } ?? 0) / Self.turn * Self.turn }

    /// It follows the scrolling, not the highlight: a fast scroll runs far ahead of the highlight.
    private func follow(_ now: Int) {
        guard ready, now != at else { return }
        var still = Transaction()
        still.disablesAnimations = true
        withTransaction(still) {
            held = focus.wrappedValue.flatMap { side.place[$0] }
            middle = now
        }
    }

    /// The rows to build, each with the room of the ones left out above it.
    private func built(_ from: Int, _ to: Int) -> [(line: PlaylistSide.Line, space: CGFloat)] {
        var numbers = Array(from..<to)
        if let held, held < from { numbers.insert(held, at: 0) }
        if let held, held >= to, held < side.lines.count { numbers.append(held) }
        var above = 0
        return numbers.map { i in
            defer { above = i + 1 }
            return (line: side.lines[i], space: side.tops[i] - side.tops[above])
        }
    }

    nonisolated static func == (a: SectionLines, b: SectionLines) -> Bool {
        a.side == b.side && a.groups == b.groups && a.counts == b.counts && a.current == b.current && a.kids == b.kids && a.radius == b.radius
    }

    var body: some View {
        let found = Dictionary(groups.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        ScrollViewReader { scroll in
            ScrollView(showsIndicators: false) {
                let from = max(0, at - Self.reach), to = min(side.lines.count, at + Self.turn + Self.reach)
                let ends = to == side.lines.count
                let rows = built(from, to)
                let last = max(to, held.map { min($0 + 1, side.lines.count) } ?? 0)
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(rows, id: \.line.id) { entry in
                        let line = entry.line
                        VStack(alignment: .leading, spacing: 0) {
                            if let heading = line.heading {
                                SectionName.text(heading, size: 21, weight: .bold).foregroundStyle(Theme.secondary)
                                    .lineLimit(1).padding(.leading, 22).frame(height: 26).padding(.top, 14).padding(.bottom, PlaylistSide.gap)
                            }
                            SectionRowView(id: line.id, name: line.name, count: counts[line.id], selected: line.id == current, kids: kids,
                                           group: found[line.id], pick: pick, open: open, hide: hide)
                                .equatable()
                                .focused(focus, equals: line.id)
                                .frame(height: PlaylistSide.row)
                                .padding(.bottom, PlaylistSide.gap)
                        }
                        .padding(.top, entry.space)
                    }
                    // The room of the rows below, and of the button under the last one.
                    Color.clear.frame(height: side.tops[side.lines.count] - side.tops[last] + (ends || kids ? 0 : PlaylistSide.row + 14))
                    // Only with the last rows, or a fast way down would jump to it.
                    if !kids, ends {
                        Button { open(.categories(.live)) } label: { SectionLabel(name: "Edit this list", icon: "slider.horizontal.3") }
                            .buttonStyle(RowStyle())
                            .focused(focus, equals: SectionList.edit)
                            .frame(height: PlaylistSide.row)
                            .padding(.top, 14)
                    }
                }
                .padding(15)
            }
            .onScrollGeometryChange(for: Int.self) { [tops = side.tops, turn = Self.turn] shape in
                let y = shape.contentOffset.y + shape.containerSize.height / 2
                return max(0, min(tops.count - 2, tops.lastIndex { $0 <= y } ?? 0)) / turn * turn
            } action: { _, now in follow(now) }
            .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
            // The row is among the first ones built, with exactly its room above.
            .task {
                if let current, side.place[current] != nil { scroll.scrollTo(current, anchor: .center) }
                ready = true
            }
        }
    }
}

/// A group's row. It is only drawn again when something it shows has changed, not at every step through the list.
private struct SectionRowView: View, Equatable {
    let id: String
    let name: String
    let count: Int?
    let selected: Bool
    let kids: Bool
    let group: Category?
    let pick: (String) -> Void
    let open: (Drawer) -> Void
    let hide: (Category) -> Void

    nonisolated static func == (a: SectionRowView, b: SectionRowView) -> Bool {
        a.id == b.id && a.name == b.name && a.count == b.count && a.selected == b.selected && a.kids == b.kids && a.group?.id == b.group?.id && a.group?.name == b.group?.name
    }

    var body: some View {
        Button { pick(id) } label: { SectionLabel(name: name, count: count) }
            .buttonStyle(RowStyle(selected: selected))
            .contextMenu {
                if let group {
                    if group.id != AppModel.favoritesGroup.id {
                        Button { open(.arrange(.live, nil, at: group.id)) } label: { Label("Move this group", systemImage: "arrow.up.arrow.down") }
                    }
                    Button { open(.arrange(.live, group)) } label: { Label("Arrange its channels", systemImage: "list.number") }
                    if group.id != AppModel.favoritesGroup.id, !kids {
                        Button { hide(group) } label: { Label("Hide this group", systemImage: "eye.slash") }
                    }
                }
            }
    }
}

/// How the names of groups are drawn.
enum SectionName {
    /// The one size for names that hold letters the system font doesn't have.
    static let rare: CGFloat = 25

    static func text(_ name: String, size: CGFloat, weight: Font.Weight) -> Text {
        let parts = SmallPrint.parts(name).map { part -> Text in
            switch part.look {
            case .normal: return Text(verbatim: part.text).font(.system(size: size, weight: weight))
            case .raised: return Text(verbatim: part.text).font(.system(size: size * 0.62, weight: weight)).baselineOffset(size * 0.3)
            case .small: return Text(verbatim: part.text).font(.system(size: size * 0.74, weight: weight))
            }
        }
        guard let first = parts.first else { return Text(verbatim: "") }
        return parts.dropFirst().reduce(first) { $0 + $1 }
    }

    /// Has the system look for the letters it lacks before the list opens, away from the main thread.
    static func prepare(_ groups: [Category]) {
        Task.detached(priority: .userInitiated) {
            let names = groups.map(\.name), before = Date()
            let found = await learned.learn(names, size: SectionName.rare, weight: .semibold)
            _ = await learned.learn(names, size: 21, weight: .bold)
            guard found > 0 else { return }
            testLog("Sections: \(found) unusual letters in \(names.count) names, found in \(Int(Date().timeIntervalSince(before) * 1000)) ms")
        }
    }

    /// The same for any other text that is about to be drawn, in the size it is drawn in.
    static func learn(_ texts: [String], size: CGFloat, weight: UIFont.Weight) async {
        _ = await learned.learn(texts, size: size, weight: weight)
    }

    private static let learned = Learned()
}

/// Which letters from other fonts the system has found already. Each is looked for once, away from the main thread.
private actor Learned {
    private var known: [String: Set<Character>] = [:]

    /// Returns how many were new.
    func learn(_ texts: [String], size: CGFloat, weight: UIFont.Weight) -> Int {
        let key = "\(size)|\(weight.rawValue)", old = known[key] ?? []
        var new = Set<Character>()
        for text in texts { for one in text where SmallPrint.isRare(one) && !old.contains(one) { new.insert(one) } }
        guard !new.isEmpty else { return 0 }
        let font = UIFont.systemFont(ofSize: size, weight: weight)
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: String(new), attributes: [.font: font]))
        _ = CTLineGetTypographicBounds(line, nil, nil, nil)
        known[key] = old.union(new)
        return new.count
    }
}

private struct SectionLabel: View {
    let name: String
    var count: Int?
    var icon: String?

    var body: some View {
        HStack(spacing: 10) {
            // Fitting a name means trying it at one size after another. With letters from other fonts, each try is slow.
            let rare = name.contains(where: SmallPrint.isRare)
            SectionName.text(name, size: rare ? SectionName.rare : 28, weight: .semibold).lineLimit(1).minimumScaleFactor(rare ? 1 : 0.8)
            Spacer(minLength: 0)
            if let count { Text("\(count)").font(.system(size: 23, weight: .medium)).opacity(0.65).lineLimit(1).fixedSize() }
            if let icon { Image(systemName: icon).font(.system(size: 24)) }
        }
    }
}

// MARK: Settings

/// The four ways. The one with the highlight is played beside them.
struct SectionRows: View {
    @Binding var shown: SectionStyle?
    @Environment(AppModel.self) private var model
    @FocusState private var focus: SectionStyle?

    var body: some View {
        PanelHeading(text: "Opening the sections")
        ForEach(SectionStyle.allCases, id: \.self) { one in
            PanelRow(title: one.name, note: one.note, icon: radio(model.preferences.guideSections == one)) { model.setPreferences { $0.guideSections = one } }
                .focused($focus, equals: one)
        }
        .onChange(of: focus) { _, now in if let now { shown = now } }
        Text("In the guide, go left from the first show or press Play/Pause. A click or right picks a section, and Back returns to where you were.")
            .font(.system(size: 22)).foregroundStyle(Theme.faint).padding(.horizontal, 34).padding(.top, 10)
    }
}

/// A small guide that opens and closes its sections again and again, by the same measures and with the same moves as the real one.
struct SectionStage: View {
    let style: SectionStyle
    @Environment(\.moves) private var moves
    @State private var step = 0

    private static let page = CGSize(width: 1760, height: 1100)
    private static let scale: CGFloat = 640 / 1760
    /// The section with the highlight. Nil while the list is closed.
    private static let walk: [Int?] = [nil, 0, 1, 2, nil, 2, 1, 0]
    private static let waits = [1.1, 0.9, 0.7, 0.9, 1.1, 0.9, 0.7, 0.9]
    private static let names = ["News", "Sports", "Movies", "Kids", "Music", "Local"]
    private static let tones = [Color(red: 0.18, green: 0.44, blue: 0.59), Color(red: 0.54, green: 0.29, blue: 0.21), Color(red: 0.30, green: 0.48, blue: 0.27),
                                Color(red: 0.49, green: 0.35, blue: 0.60), Color(red: 0.60, green: 0.47, blue: 0.23)]
    /// How the shows of a row share the timeline.
    private static let shows: [[CGFloat]] = [[2, 1, 2], [1, 2, 2], [3, 2], [1, 1, 3], [2, 3]]

    /// Without animations it shows the list open.
    private var at: Int? { moves ? Self.walk[step % Self.walk.count] : 0 }
    /// Which channels are listed: those of the section that was highlighted last.
    private var section: Int { at ?? (step % Self.walk.count == 0 ? 0 : 2) }

    var body: some View {
        guide
            .frame(width: Self.page.width, height: Self.page.height, alignment: .topLeading)
            .background(Theme.canvas)
            .clipped()
            .scaleEffect(Self.scale)
            .frame(width: 640, height: 400)
            .clipShape(RoundedRectangle(cornerRadius: 40, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 40, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 2))
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .task(id: "\(style)|\(moves)") {
                step = 0
                while moves, !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(Self.waits[step % Self.waits.count]))
                    if !Task.isCancelled { step += 1 }
                }
            }
    }

    private var guide: some View {
        let open = at != nil
        return VStack(alignment: .leading, spacing: 22) {
            HStack(spacing: 26) {
                block(34, 0.16).frame(width: 590)
                block(34, 0.1)
            }
            .frame(height: 332)
            ZStack(alignment: .topLeading) {
                timeline(open).offset(x: open ? style.shift : 0)
                if open {
                    if style == .drop { SectionShade().transition(.opacity) }
                    list
                        .frame(width: style.width)
                        .padding(.top, -style.rise)
                        .offset(x: style.place)
                        .transition(SectionMove(style: style, edge: 30 + style.place))
                }
            }
            .animation(moves ? style.pace : nil, value: open)
        }
        .padding(30)
    }

    private func timeline(_ open: Bool) -> some View {
        let names = open ? style.names : 320
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Text(Self.names[section]).font(.system(size: 40, weight: .bold)).lineLimit(1).fixedSize()
                    .padding(.leading, 34).frame(width: 320, alignment: .leading).opacity(names < 320 ? 0 : 1).frame(width: names, alignment: .leading)
                Spacer(minLength: 0)
            }
            .frame(height: 74)
            .background(Color.white.opacity(0.1), in: Theme.button)
            .padding(.bottom, 8)
            ForEach(0..<5, id: \.self) { row in
                HStack(spacing: 10) {
                    HStack(spacing: 16) {
                        RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Self.tones[(row + section * 2) % 5]).frame(width: 100, height: 70)
                        Capsule().fill(Color.white.opacity(0.3)).frame(width: 130, height: 20).opacity(names < 320 ? 0 : 1)
                    }
                    .padding(.leading, 14)
                    .frame(width: 320, height: 106, alignment: .leading)
                    .frame(width: names, alignment: .leading)
                    .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                    let shows = Self.shows[(row + section) % 5]
                    ForEach(shows.indices, id: \.self) { i in
                        let lit = !open && row == 0 && i == 0
                        RoundedRectangle(cornerRadius: 22, style: .continuous)
                            .fill(lit ? Theme.accent : Color.white.opacity(i == 0 ? 0.18 : 0.08))
                            .frame(width: shows[i] * 272 - 10, height: 106)
                    }
                }
            }
        }
        .frame(width: Self.page.width - 60, alignment: .leading)
    }

    private var list: some View {
        VStack(spacing: 5) {
            ForEach(Self.names.indices, id: \.self) { i in
                Text(Self.names[i]).font(.system(size: 42, weight: .bold)).lineLimit(1)
                    .foregroundStyle(i == at ? Theme.onAccent : Color.white)
                    .padding(.leading, 26)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .frame(height: 94)
                    .background(i == at ? Theme.accent : Color.clear, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
            }
        }
        .padding(15)
        .frame(maxHeight: .infinity, alignment: .top)
    }

    private func block(_ radius: CGFloat, _ light: Double) -> some View {
        RoundedRectangle(cornerRadius: radius, style: .continuous).fill(Color(white: light))
    }
}
