import SwiftUI

/// Open while it has the highlight, folded to icons the rest of the time.
struct Sidebar: View {
    enum Item: Hashable { case page(Page), playlist(String), update, profile, exit }

    var focus: FocusState<Item?>.Binding
    let compact: Bool
    /// Called when the viewer moves right, from any row.
    let leave: () -> Void
    @Environment(AppModel.self) private var model
    @Environment(\.moves) private var moves

    var body: some View {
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
        .ignoresSafeArea()
        .onMoveCommand { if $0 == .right { leave() } }
    }

    /// Everything in the menu stays in place while it opens and folds: only the panel, the rows' width and the names'
    /// opacity change. Taking names and icons out and putting them back made them flicker and arrive late.
    private static let margin: CGFloat = 14
    private var width: CGFloat { compact ? 104 : 410 }
    private var inner: CGFloat { width - Self.margin * 2 }

    private var menu: some View {
        VStack(alignment: .leading, spacing: 0) {
            header.padding(.bottom, 30)
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 6) {
                    row(.page(.home), "Home", "house.fill") { open(.home) }
                    row(.page(.live), "Live TV", "tv") { open(.live) }
                    if model.inMenu(.sports) { row(.page(.sports), "Sports", "trophy.fill") { open(.sports) } }
                    if model.inMenu(.favorites) { row(.page(.favorites), "Favorites", "heart.fill") { open(.favorites) } }
                    if model.inMenu(.search) { row(.page(.search), "Search", "magnifyingglass") { open(.search) } }
                    if model.shows(.movie) { row(.page(.movies), "Movies", "film") { open(.movies) } }
                    if model.shows(.series) { row(.page(.series), "Series", "rectangle.stack") { open(.series) } }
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
                    row(.page(.settings), "Settings", "gearshape") { model.guarded { open(.settings) } }
                    // While the menu is folded, the picture is at the top instead.
                    Button { model.choosingProfile = true } label: {
                        HStack(spacing: 20) {
                            Face(profile: model.profile, size: 40)
                            label(model.profile.name)
                        }
                        .modifier(Shown(when: !compact))
                    }
                    .buttonStyle(SideStyle(selected: false, width: inner))
                    .focused(focus, equals: .profile)
                    .disabled(closed(.profile))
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
        .padding(Self.margin)
        .padding(.top, 24)
        .frame(width: width, alignment: .leading)
        .frame(maxHeight: .infinity, alignment: .top)
        // Behind the menu rather than around it: glass redraws what it holds, and the icons went missing with it.
        .background { Color.clear.glassPanel(radius: 44) }
        .padding(24)
        .focusSection()
        .animation(Theme.menu, value: compact)
    }

    /// Where the highlight arrives, from any height on the page: the row of the page that is showing. While the menu is
    /// folded that is the only row it can land on. Otherwise it lands on whatever happens to be level with where it was.
    private var landing: Item {
        switch model.page {
        case .movies where !model.shows(.movie), .series where !model.shows(.series): return .page(.home)
        default: return .page(model.page)
        }
    }

    private func closed(_ item: Item) -> Bool { compact && item != landing }

    /// Choosing the page that is already showing steps into it.
    private func open(_ page: Page) {
        if model.page == page { leave() } else { model.page = page }
    }

    private var header: some View {
        ZStack(alignment: .leading) {
            Face(profile: model.profile, size: 56).frame(width: 104 - Self.margin * 2).modifier(Shown(when: compact))
            HStack {
                Text("Thor").font(.system(size: 38, weight: .heavy))
                Spacer()
                TimelineView(.periodic(from: .now, by: 5)) { context in
                    Text(context.date.formatted(date: .omitted, time: .shortened))
                        .font(.system(size: 25, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(Theme.secondary)
                }
            }
            .lineLimit(1)
            .padding(.horizontal, 18)
            .frame(width: 410 - Self.margin * 2)
            .modifier(Shown(when: !compact))
        }
        .frame(width: inner, height: 56, alignment: .leading)
    }

    private var separator: some View {
        Theme.hairline.frame(width: inner - 36, height: 1).padding(.horizontal, 18).padding(.vertical, 14)
    }

    /// A row's name. Always as wide as in the open menu, so that it never wraps or shortens on the way.
    private func label(_ name: String) -> some View {
        Text(name).font(.system(size: 28, weight: .semibold)).lineLimit(1)
            .frame(width: 286, alignment: .leading)
            .modifier(Shown(when: !compact))
    }

    private func row(_ item: Item, _ name: String, _ icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 20) {
                Image(systemName: icon).font(.system(size: 27, weight: .semibold)).frame(width: 40)
                    .symbolEffect(.bounce, options: .speed(1.4), value: moves && item == .page(model.page))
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
        .accessibilityLabel(name)
    }

    /// Fetches channels and guide again. Says how it is going in its own place, and its arrow turns meanwhile.
    private var updateRow: some View {
        let state = model.update
        let name = state == .working ? "Updating…" : state == .done ? "Up to date" : state == .failed ? "Couldn't update" : "Update"
        let icon = state == .done ? "checkmark" : state == .failed ? "exclamationmark.triangle" : "arrow.clockwise"
        return Button { Task { await model.updateAll() } } label: {
            HStack(spacing: 20) {
                Image(systemName: icon).font(.system(size: 27, weight: .semibold)).frame(width: 40)
                    .contentTransition(moves ? .symbolEffect(.replace) : .identity)
                    .symbolEffect(.rotate, options: .repeat(.continuous), isActive: moves && state == .working)
                label(name)
            }
        }
        .buttonStyle(SideStyle(selected: false, width: inner))
        .focused(focus, equals: .update)
        .disabled(closed(.update))
        .animation(Theme.menu, value: state)
        .accessibilityLabel(name)
    }
}

/// Comes and goes without leaving its place: quickly in, and out even quicker.
private struct Shown: ViewModifier {
    let when: Bool

    func body(content: Content) -> some View {
        content
            .opacity(when ? 1 : 0)
            .animation(when ? .easeOut(duration: 0.14) : .easeOut(duration: 0.07), value: when)
            .accessibilityHidden(!when)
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
                .animation(Theme.menu, value: selected)
        }
    }
}

struct UnseenStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { configuration.label }
}
