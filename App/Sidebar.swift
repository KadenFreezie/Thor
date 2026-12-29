import SwiftUI

extension MenuStyle {
    /// Where the pages start, from the left edge of the screen.
    var inset: CGFloat { hides ? Theme.edge : Theme.railInset }
    /// How far they move over while the menu is open.
    var shift: CGFloat {
        switch self {
        case .strip: return 306
        case .slide, .drop, .pill: return 386
        case .step, .plain: return 0
        }
    }
    var pace: Animation {
        switch self {
        case .strip, .slide: return Theme.menu
        case .drop: return .spring(response: 0.3, dampingFraction: 0.84)
        case .pill, .step: return .smooth(duration: 0.24)
        case .plain: return .easeOut(duration: 0.16)
        }
    }
}

/// What heights in the menu are measured in.
private let menuSpace = "menu"

private extension Page {
    var label: (name: String, icon: String) {
        switch self {
        case .home: return ("Home", "house.fill")
        case .live: return ("Live TV", "tv")
        case .sports: return ("Sports", "trophy.fill")
        case .favorites: return ("Favorites", "heart.fill")
        case .search: return ("Search", "magnifyingglass")
        case .recordings: return ("Recordings", "record.circle")
        case .discover: return ("Discover", "safari")
        case .movies: return ("Movies & TV", "film")
        case .settings: return ("Settings", "gearshape")
        }
    }
}

/// Open while it has the highlight. The rest of the time it is gone, or folded to icons, whichever is picked in Settings.
struct Sidebar: View {
    enum Item: Hashable { case page(Page), playlist(String), update, profile, exit, door }

    var focus: FocusState<Item?>.Binding
    let style: MenuStyle
    let compact: Bool
    @Environment(\.motion) private var motion
    /// Called when the viewer moves right, from any row.
    let leave: () -> Void
    @Environment(AppModel.self) private var model
    @Environment(\.moves) private var moves
    /// The height of the row that a drop comes out of.
    @State private var level: CGFloat = 240
    @State private var pillWidth: CGFloat = 220
    /// The pill still shows, a moment after closing.
    @State private var named = true

    /// Folded to icons, as opposed to gone.
    private var folded: Bool { compact && !style.hides }

    var body: some View {
        ZStack(alignment: .leading) {
            content
            if style.hides { door }
        }
        .ignoresSafeArea()
        .onMoveCommand { if $0 == .right { leave() } }
        .onChange(of: focus.wrappedValue, initial: true) { _, now in if now == .door { enter() } }
    }

    /// An unseen strip along the screen's edge, as high as the screen. Moving left from anywhere on a page lands on it, and
    /// that opens the menu: a menu that is out of sight can't take the highlight itself.
    private var door: some View {
        Button {} label: { Color.white.opacity(0.001).frame(width: 24).frame(maxHeight: .infinity) }
            .buttonStyle(UnseenStyle())
            .focused(focus, equals: .door)
            .disabled(!compact && focus.wrappedValue != .door)
            .accessibilityLabel("Menu")
    }

    /// Passes the highlight on, once the rows are there to take it.
    private func enter() {
        Task {
            for wait in [20, 60, 120, 250] {
                try? await Task.sleep(for: .milliseconds(wait))
                guard focus.wrappedValue == .door else { return }
                focus.wrappedValue = landing
            }
        }
    }

    private var content: some View {
        HStack(spacing: -20) { // The strip sits in the menu's own margin.
            menu
            // An unseen strip along the open menu's edge. Every row has it directly to its right, so moving right
            // always lands somewhere, whatever the page has at that height.
            if !compact {
                Button(action: leave) { Color.white.opacity(0.001).frame(width: 12) }
                    .buttonStyle(UnseenStyle())
                    .focused(focus, equals: .exit)
                    .accessibilityHidden(true)
            }
        }
    }

    /// Everything in the menu stays in place while it opens and folds: only the panel, the rows' width and the names'
    /// opacity change. Taking names and icons out and putting them back made them flicker and arrive late.
    private static let margin: CGFloat = 14
    private var width: CGFloat { folded ? 104 : 410 }
    private var inner: CGFloat { width - Self.margin * 2 }

    private var menu: some View {
        VStack(alignment: .leading, spacing: 0) {
            header.padding(.bottom, 30)
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 6) {
                    if model.inMenu(.search) { row(.search) }
                    row(.home)
                    if model.inMenu(.live) { row(.live) }
                    if model.inMenu(.sports) { row(.sports) }
                    if model.inMenu(.favorites) { row(.favorites) }
                    if model.inMenu(.recordings) { row(.recordings) }
                    if model.showsTitles, model.inMenu(.discover) { row(.discover) }
                    if model.showsTitles { row(.movies) }
                    if model.accounts.count > 1, !model.preferences.together, !model.profile.kids {
                        separator
                        ForEach(model.accounts) { account in
                            row(.playlist(account.id), account.name,
                                account.id == model.account?.id ? "checkmark.circle.fill" : "circle") {
                                if account.id != model.account?.id { model.use(account) }
                            }
                        }
                    }
                    separator
                    updateRow
                    row(.settings)
                    // While the menu is folded, the picture is at the top instead.
                    Button { model.choosingProfile = true } label: {
                        HStack(spacing: 20) {
                            Face(profile: model.profile, size: 40)
                            label(model.profile.name)
                        }
                        .modifier(Shown(when: !folded))
                    }
                    .buttonStyle(SideStyle(selected: false, width: inner))
                    .focused(focus, equals: .profile)
                    .disabled(closed(.profile))
                    .modifier(inTurn(11))
                    .accessibilityLabel("Profile: \(model.profile.name)")
                }
                // The highlight and its outline reach past the rows. Without this room the list cuts them off.
                .padding(.horizontal, Self.margin)
                .padding(.vertical, 24)
            }
            // Cut off above and below only: the sides move while the menu opens, and would slice through the rows.
            .scrollClipDisabled()
            .mask(alignment: .leading) { Rectangle().frame(width: 480).offset(x: -30) }
            .padding(.horizontal, -Self.margin)
            .padding(.vertical, -24)
        }
        // A drop and a pill change shape around the rows, which come once there is room for them.
        .modifier(Shown(when: !compact || style != .drop && style != .pill, after: 0.06))
        .padding(Self.margin)
        .padding(.top, 24)
        .frame(width: width, alignment: .leading)
        .frame(maxHeight: .infinity, alignment: .top)
        // Behind the menu rather than around it: glass redraws what it holds, and the icons went missing with it.
        .background { backdrop }
        .overlay(alignment: .topLeading) { if style == .pill { pill } }
        .coordinateSpace(.named(menuSpace))
        .padding(24)
        .offset(x: compact && (style == .slide || style == .step) ? -480 : 0)
        .focusSection()
        .animation(style.pace, value: compact)
        .task(id: "\(compact)|\(style)") {
            named = true
            guard compact, style == .pill else { model.named = false; return }
            // It stays at the top for a moment on every page. A page that says its own name there holds it back for as long.
            model.named = true
            try? await Task.sleep(for: .seconds(1.4))
            guard !Task.isCancelled else { return }
            named = false
            model.named = false
        }
    }

    /// The menu's glass. Closed, a drop is a small round one just past the screen's edge, and a pill sits at the top of the page.
    @ViewBuilder private var backdrop: some View {
        switch style {
        case .plain: EmptyView()
        case .strip, .slide, .step: Color.clear.glassPanel(radius: 44)
        case .drop:
            GeometryReader { box in
                // The two melt together while they are close, which is what ties the drop to the edge.
                GlassEffectContainer(spacing: 60) {
                    ZStack(alignment: .topLeading) {
                        glass(CGRect(x: compact ? -84 : -320, y: level - 100, width: 40, height: 200), radius: 20)
                        glass(compact ? CGRect(x: -150, y: level - 50, width: 100, height: 100) : CGRect(origin: .zero, size: box.size), radius: compact ? 200 : 44)
                    }
                    .frame(width: box.size.width, height: box.size.height, alignment: .topLeading)
                }
            }
        case .pill:
            GeometryReader { box in
                glass(compact ? CGRect(x: 56, y: 16, width: pillWidth, height: 72) : CGRect(origin: .zero, size: box.size), radius: compact ? 36 : 44)
            }
            .opacity(compact && !named ? 0 : 1)
            .animation(.easeOut(duration: 0.3), value: named)
        }
    }

    private func glass(_ place: CGRect, radius: CGFloat) -> some View {
        Color.clear.frame(width: place.width, height: place.height).glassPanel(radius: radius).offset(x: place.minX, y: place.minY)
    }

    /// The name of the page, on its way between the row in the menu and the pill.
    private var pill: some View {
        let label = model.page.label
        return HStack(spacing: 16) {
            Image(systemName: label.icon).font(.system(size: 27, weight: .semibold)).frame(width: 40)
            Text(label.name).font(.system(size: 28, weight: .semibold)).lineLimit(1)
        }
        .padding(.leading, 20)
        .padding(.trailing, 28)
        .frame(height: 72)
        .fixedSize()
        .onGeometryChange(for: CGFloat.self) { box in box.size.width } action: { pillWidth = $0 }
        .offset(x: compact ? 56 : 12, y: compact ? 16 : level - 36)
        .opacity(compact && named ? 1 : 0)
        .animation(.easeOut(duration: compact ? 0.3 : 0.1), value: named)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// Without a panel the rows arrive one after another.
    private func inTurn(_ place: Int) -> InTurn { InTurn(on: style == .plain, here: !compact, place: place, moves: moves) }

    private static func place(_ item: Item) -> Int {
        switch item {
        case .page(.search): return 1
        case .page(.home): return 2
        case .page(.live): return 3
        case .page(.sports): return 4
        case .page(.favorites): return 5
        case .page(.recordings): return 6
        case .page(.discover), .page(.movies): return 7
        case .page(.settings): return 10
        default: return 9
        }
    }

    /// Where the highlight arrives, from any height on the page: the row of the page that is showing. While the menu is
    /// folded that is the only row it can land on. Otherwise it lands on whatever happens to be level with where it was.
    private var landing: Item {
        switch model.page {
        case .movies where !model.showsTitles, .discover where !model.showsTitles: return .page(.home)
        default: return .page(model.page)
        }
    }

    private func closed(_ item: Item) -> Bool { compact && (style.hides || item != landing) }

    /// Choosing the page that is already showing steps into it.
    private func open(_ page: Page) {
        if model.page == page { leave() } else { model.page = page }
    }

    private var header: some View {
        let shield = model.preferences.shieldLook
        // As high folded as open, and with every shield, so that the rows below stay where they are.
        return ZStack(alignment: .topLeading) {
            Face(profile: model.profile, size: 56).frame(width: 104 - Self.margin * 2).modifier(Shown(when: folded))
            MenuHeader(shield: shield, name: model.preferences.nameLook, turns: !compact, panel: style != .plain)
                .modifier(Shown(when: !folded))
        }
        .frame(width: inner, height: MenuHeader.height, alignment: .topLeading)
        .modifier(inTurn(0))
    }

    private var separator: some View {
        Theme.hairline.frame(width: inner - 36, height: 1).padding(.horizontal, 18).padding(.vertical, 14).modifier(inTurn(8))
    }

    /// A row's name. Always as wide as in the open menu, so that it never wraps or shortens on the way.
    private func label(_ name: String) -> some View {
        Text(name).font(.system(size: 28, weight: .semibold)).lineLimit(1)
            .frame(width: 286, alignment: .leading)
            .modifier(Shown(when: !folded))
    }

    private func row(_ page: Page) -> some View {
        let lands = landing == .page(page)
        return row(.page(page), page.label.name, page.label.icon) { if page == .settings { model.guarded { open(.settings) } } else { open(page) } }
            .onGeometryChange(for: CGFloat.self) { box in lands ? box.frame(in: .named(menuSpace)).midY : -1 } action: { if $0 >= 0 { level = $0 } }
    }

    private func row(_ item: Item, _ name: String, _ icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 20) {
                Group {
                    // Only ever the one with the highlight, or the page that was just opened.
                    if motion.icons.hasMove { MovingIcon(icon, on: focus.wrappedValue == item) } else {
                        Image(systemName: icon).bounce(on: motion.icons != .still && item == .page(model.page), speed: 1.4)
                    }
                }
                    .font(.system(size: 27, weight: .semibold)).frame(width: 40)
                    // A newer Thor is out: Settings says which.
                    .overlay(alignment: .topTrailing) {
                        if item == .page(.settings), model.newVersion != nil { Circle().fill(Theme.accent).frame(width: 12, height: 12).offset(x: 2, y: -5) }
                    }
                label(name)
            }
        }
        .buttonStyle(SideStyle(selected: item == .page(model.page), width: inner))
        .focused(focus, equals: item)
        .disabled(closed(item))
        .modifier(inTurn(Self.place(item)))
        .accessibilityLabel(name)
    }

    /// Fetches channels and guide again. Says how it is going in its own place, and its arrow turns meanwhile.
    private var updateRow: some View {
        let state = model.update
        let name = state == .working ? "Updating…" : state == .done ? "Up to date" : state == .failed ? "Couldn't update" : "Update"
        let icon = state == .done ? "checkmark" : state == .failed ? "exclamationmark.triangle" : "arrow.clockwise"
        return Button { Task { await model.updateAll() } } label: {
            HStack(spacing: 20) {
                Group { if motion.icons.hasMove { MovingIcon(icon, on: focus.wrappedValue == .update) } else { Image(systemName: icon) } }
                    .font(.system(size: 27, weight: .semibold)).frame(width: 40)
                    .contentTransition(motion.icons == .still ? .identity : .symbolEffect(.replace))
                    .symbolEffect(.rotate, options: .repeat(.continuous), isActive: motion.icons != .still && state == .working)
                    .flourish(.jump, on: state == .done)
                label(name)
            }
        }
        .buttonStyle(SideStyle(selected: false, width: inner))
        .focused(focus, equals: .update)
        .disabled(closed(.update))
        .modifier(inTurn(9))
        .animation(Theme.menu, value: state)
        .accessibilityLabel(name)
    }
}

/// Comes and goes without leaving its place: quickly in, and out even quicker.
private struct Shown: ViewModifier {
    let when: Bool
    var after = 0.0

    func body(content: Content) -> some View {
        content
            .opacity(when ? 1 : 0)
            .animation(when ? .easeOut(duration: 0.14).delay(after) : .easeOut(duration: 0.07), value: when)
            .accessibilityHidden(!when)
    }
}

/// Comes in from the left when it is its turn. All of them leave together.
private struct InTurn: ViewModifier {
    let on: Bool
    let here: Bool
    let place: Int
    let moves: Bool

    func body(content: Content) -> some View {
        content
            .offset(x: on && !here && moves ? -60 : 0)
            .opacity(on && !here ? 0 : 1)
            .animation(here ? .easeOut(duration: 0.16).delay(moves ? Double(place) * 0.017 : 0) : .easeOut(duration: 0.1), value: here)
    }
}

private struct SideStyle: ButtonStyle {
    let selected: Bool
    let width: CGFloat

    func makeBody(configuration: Configuration) -> some View { Row(configuration: configuration, selected: selected, width: width) }

    private struct Row: View {
        let configuration: Configuration
        let selected: Bool
        let width: CGFloat
        @Environment(\.isFocused) private var focused

        var body: some View {
            configuration.label
                .foregroundStyle(Theme.filled(focused) ? Theme.onAccent : selected || focused ? Color.white : Theme.secondary)
                .padding(.horizontal, 18)
                .frame(width: width, alignment: .leading)
                .frame(minHeight: 68)
                .background(Color.white.opacity(selected && !Theme.filled(focused) ? 0.15 : 0), in: Capsule())
                .background(Theme.filled(focused) ? Theme.accent : Color.clear, in: Capsule())
                .rainbow(focused, Capsule())
                .scaleEffect(configuration.isPressed ? 0.97 : focused ? 1.02 : 1)
                .animation(Theme.menu, value: focused)
                .animation(Theme.menu, value: configuration.isPressed)
        }
    }
}

struct UnseenStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { configuration.label }
}
