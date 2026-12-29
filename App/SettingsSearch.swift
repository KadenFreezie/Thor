import SwiftUI

/// The search at the top of Settings: in the middle over the tiles, and as a large line above what it found.
///
/// It draws itself. The system's own text field lies over it, all but unseen, because only that can bring up the keyboard,
/// and it stays the same one when the page changes, so the highlight stays with it.
struct SettingsSearch: View {
    @Binding var query: String
    let large: Bool
    @Environment(\.rainbow) private var rainbow
    @FocusState private var focused: Bool

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 24, style: .continuous)
        // With the rainbow around it, it stays dark. Otherwise it fills like everything else that is highlighted.
        let filled = Theme.filled(focused) && !rainbow
        ZStack {
            HStack(spacing: large ? 30 : 20) {
                Image(systemName: "magnifyingglass").font(.system(size: large ? 50 : 32, weight: .semibold))
                Text(query.isEmpty ? "Search settings" : query).font(.system(size: large ? 64 : 31, weight: large ? .heavy : .semibold)).lineLimit(1)
            }
            .padding(.horizontal, 44)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: large ? .leading : .center)
            .accessibilityHidden(true)
            TextField("Search settings", text: $query)
                .autocorrectionDisabled()
                .focused($focused)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .opacity(0.02)
        }
        .foregroundStyle(filled ? Theme.onAccent : Color.white)
        .background(filled ? Theme.accent : Color(white: large && !focused ? 0 : 0.11).opacity(large && !focused ? 0 : 1), in: shape)
        .overlay(alignment: .bottom) { if large, !focused { Color.white.opacity(0.22).frame(height: 2) } }
        .rainbow(focused, shape)
        .scaleEffect(focused ? 1.02 : 1)
        .animation(Theme.lift, value: focused)
    }
}
