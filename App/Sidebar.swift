import SwiftUI

/// Open while it has the highlight, folded to icons the rest of the time.
struct Sidebar: View {
    enum Item: Hashable { case page(Page), playlist(String), profile, exit }

    var focus: FocusState<Item?>.Binding
    let compact: Bool
    /// Called when the viewer moves right, from any row.
    let leave: () -> Void
    @Environment(AppModel.self) private var model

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

    private var menu: some View {
        VStack(alignment: .leading, spacing: 0) {
            header.padding(.bottom, 30)
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 6) {
                    row(.page(.home), "Home", "house.fill") { open(.home) }
                    row(.page(.live), "Live TV", "tv") { open(.live) }
                    row(.page(.sports), "Sports", "trophy.fill") { open(.sports) }
                    row(.page(.favorites), "Favorites", "heart.fill") { open(.favorites) }
                    row(.page(.search), "Search", "magnifyingglass") { open(.search) }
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
                    row(.page(.settings), "Settings", "gearshape") { model.guarded { open(.settings) } }
                    Button { model.choosingProfile = true } label: {
                        HStack(spacing: 20) {
                            Face(profile: model.profile, size: 40)
                            if !compact { Text(model.profile.name).font(.system(size: 28, weight: .semibold)).lineLimit(1) }
                        }
                    }
                    .buttonStyle(SideStyle(selected: false, compact: compact))
                    .focused(focus, equals: .profile)
                    .accessibilityLabel("Profile: \(model.profile.name)")
                }
            }
            if !compact { Credit().padding(.leading, 18).padding(.vertical, 12) }
        }
        .padding(compact ? 14 : 22)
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
                Image("Mark").resizable().aspectRatio(contentMode: .fit).frame(width: 76, height: 48)
            } else {
                Text("Thor").font(.system(size: 38, weight: .heavy))
                Spacer()
                TimelineView(.periodic(from: .now, by: 5)) { context in
                    Text(context.date.formatted(date: .omitted, time: .shortened))
                        .font(.system(size: 25, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(Theme.secondary)
                }
            }
        }
        .frame(height: 48)
        .padding(.horizontal, compact ? 0 : 18)
    }

    private var separator: some View {
        Theme.hairline.frame(height: 1).padding(.horizontal, compact ? 12 : 18).padding(.vertical, 14)
    }

    private func row(_ item: Item, _ name: String, _ icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 20) {
                Image(systemName: icon).font(.system(size: 27, weight: .semibold)).frame(width: 40)
                if !compact { Text(name).font(.system(size: 28, weight: .semibold)).lineLimit(1) }
            }
        }
        .buttonStyle(SideStyle(selected: item == .page(model.page), compact: compact))
        .focused(focus, equals: item)
        .accessibilityLabel(name)
    }
}

private struct SideStyle: ButtonStyle {
    let selected: Bool
    let compact: Bool

    func makeBody(configuration: Configuration) -> some View { Row(configuration: configuration, selected: selected, compact: compact) }

    private struct Row: View {
        let configuration: Configuration
        let selected: Bool
        let compact: Bool
        @Environment(\.isFocused) private var focused

        var body: some View {
            configuration.label
                .foregroundStyle(focused ? Color.black : selected ? Color.white : Theme.secondary)
                .padding(.horizontal, 18)
                .frame(maxWidth: .infinity, minHeight: 68, alignment: .leading)
                .background(focused ? Color.white : selected ? Color.white.opacity(0.15) : Color.clear, in: Capsule())
                .animation(Theme.spring, value: focused)
        }
    }
}

struct UnseenStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { configuration.label }
}

/// Who made this.
struct Credit: View {
    var body: some View {
        Text("Built by Kaden Ward").font(.system(size: 21, weight: .medium)).foregroundStyle(Theme.faint).lineLimit(1)
    }
}
