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
    @Namespace private var space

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

    private var margin: CGFloat { compact ? 14 : 22 }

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
                    if !compact {
                        Button { model.choosingProfile = true } label: {
                            HStack(spacing: 20) {
                                face(40)
                                Text(model.profile.name).font(.system(size: 28, weight: .semibold)).lineLimit(1).transition(label(8))
                            }
                        }
                        .buttonStyle(SideStyle(selected: false, space: space))
                        .focused(focus, equals: .profile)
                        .accessibilityLabel("Profile: \(model.profile.name)")
                    }
                }
                // The highlight and its outline reach past the rows. Without this room the list cuts them off.
                .padding(.horizontal, margin)
                .padding(.vertical, 24)
            }
            .padding(.horizontal, -margin)
            .padding(.vertical, -24)
            if !compact { Credit(text: "Made by Kaden").padding(.leading, 18).padding(.vertical, 12) }
        }
        .padding(margin)
        .padding(.top, 16)
        .frame(width: compact ? 104 : 410, alignment: .leading)
        .frame(maxHeight: .infinity, alignment: .top)
        .clipShape(RoundedRectangle(cornerRadius: 44, style: .continuous))
        .glassPanel(radius: 44)
        .padding(24)
        .focusSection()
    }

    /// Choosing the page that is already showing steps into it.
    private func open(_ page: Page) {
        if model.page == page { leave() } else { model.page = page }
    }

    private var header: some View {
        HStack {
            if compact {
                face(56).frame(maxWidth: .infinity)
            } else {
                Text("Thor").font(.system(size: 38, weight: .heavy)).transition(label(0))
                Spacer()
                TimelineView(.periodic(from: .now, by: 5)) { context in
                    Text(context.date.formatted(date: .omitted, time: .shortened))
                        .font(.system(size: 25, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(Theme.secondary)
                }
            }
        }
        .frame(height: 56)
        .padding(.horizontal, compact ? 0 : 18)
    }

    private var separator: some View {
        Theme.hairline.frame(height: 1).padding(.horizontal, compact ? 12 : 18).padding(.vertical, 14)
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
                if !compact { Text(name).font(.system(size: 28, weight: .semibold)).lineLimit(1).transition(label(order(item))) }
            }
        }
        .buttonStyle(SideStyle(selected: item == .page(model.page), space: space))
        .focused(focus, equals: item)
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
                if !compact { Text(name).font(.system(size: 28, weight: .semibold)).lineLimit(1).transition(label(7)) }
            }
        }
        .buttonStyle(SideStyle(selected: false, space: space))
        .focused(focus, equals: .update)
        .animation(Theme.spring, value: state)
        .accessibilityLabel(name)
    }

    /// The same picture in both places, so it glides from one to the other.
    private func face(_ size: CGFloat) -> some View {
        Face(profile: model.profile, size: size).matchedGeometryEffect(id: "face", in: space, properties: moves ? .frame : [])
    }

    /// Names come in one after the other as the menu opens, and all leave at once.
    private func label(_ place: Int) -> AnyTransition {
        guard moves else { return .opacity }
        return .asymmetric(insertion: .opacity.combined(with: .offset(x: -16)).animation(Theme.spring.delay(0.04 + 0.025 * Double(place))),
                           removal: .opacity.animation(.easeOut(duration: 0.1)))
    }

    private func order(_ item: Item) -> Int {
        guard case .page(let page) = item else { return 6 }
        return [Page.home, .live, .sports, .favorites, .search, .movies, .series].firstIndex(of: page) ?? 7
    }
}

private struct SideStyle: ButtonStyle {
    let selected: Bool
    let space: Namespace.ID

    func makeBody(configuration: Configuration) -> some View { Row(configuration: configuration, selected: selected, space: space) }

    private struct Row: View {
        let configuration: Configuration
        let selected: Bool
        let space: Namespace.ID
        @Environment(\.isFocused) private var focused

        var body: some View {
            configuration.label
                .foregroundStyle(Theme.filled(focused) ? Theme.onAccent : selected || focused ? Color.white : Theme.secondary)
                .padding(.horizontal, 18)
                .frame(maxWidth: .infinity, minHeight: 68, alignment: .leading)
                .background {
                    // One mark for the page that is open. It slides to the next one.
                    if selected { Capsule().fill(Color.white.opacity(Theme.filled(focused) ? 0 : 0.15)).matchedGeometryEffect(id: "here", in: space) }
                }
                .background(Theme.filled(focused) ? Theme.accent : Color.clear, in: Capsule())
                .rainbow(focused, Capsule())
                .scaleEffect(configuration.isPressed ? 0.97 : focused ? 1.03 : 1)
                .animation(Theme.spring, value: focused)
                .animation(Theme.spring, value: configuration.isPressed)
                .animation(Theme.spring, value: selected)
        }
    }
}

struct UnseenStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { configuration.label }
}

/// Who made this.
struct Credit: View {
    var text = "Built by Kaden Ward"

    var body: some View {
        Text(text).font(.system(size: 21, weight: .medium)).foregroundStyle(Theme.faint).lineLimit(1)
    }
}
