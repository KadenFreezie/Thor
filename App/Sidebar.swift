import SwiftUI

struct Sidebar: View {
    enum Item: Hashable { case page(Page), playlist(String), settings, add }

    var focus: FocusState<Item?>.Binding
    let compact: Bool
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header.padding(.bottom, 30)
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 6) {
                    row(.page(.home), "Home", "house.fill") { model.page = .home }
                    row(.page(.search), "Search", "magnifyingglass") { model.page = .search }
                    row(.page(.favorites), "Favorites", "heart.fill") { model.page = .favorites }
                    row(.page(.live), "Live TV", "tv") { model.page = .live }
                    row(.page(.sports), "Sports", "sportscourt.fill") { model.page = .sports }
                    row(.page(.series), "Series", "rectangle.stack") { model.page = .series }
                    row(.page(.movies), "Movies", "film") { model.page = .movies }
                    if model.accounts.count > 1 {
                        Divider().overlay(Theme.hairline).padding(.vertical, 14)
                        ForEach(model.accounts) { account in
                            row(.playlist(account.id), account.name,
                                account.id == model.account?.id ? "checkmark.circle.fill" : "circle") {
                                if account.id != model.account?.id { model.use(account) }
                            }
                        }
                    }
                    Divider().overlay(Theme.hairline).padding(.vertical, 14)
                    row(.settings, "Settings", "gearshape") { model.drawer = .settings }
                    row(.add, "Add playlist", "plus") { model.addingPlaylist = true }
                }
            }
        }
        .padding(compact ? 14 : 22)
        .padding(.top, 16)
        .frame(width: compact ? 104 : 410, alignment: .leading)
        .frame(maxHeight: .infinity, alignment: .top)
        .clipShape(RoundedRectangle(cornerRadius: 44, style: .continuous))
        .glassPanel(radius: 44)
        .padding(24)
        .ignoresSafeArea()
        .focusSection()
    }

    private var header: some View {
        HStack {
            if compact {
                Image("Mark").resizable().aspectRatio(contentMode: .fit).frame(width: 76, height: 48)
            } else {
                Text("OdinTV").font(.system(size: 38, weight: .heavy))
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
