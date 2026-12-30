import SwiftUI

/// Where the guided tour is, and where on screen the things it points at are.
@MainActor @Observable final class Tour {
    static let shared = Tour()
    /// The step on screen, for a page that has to show something for it. Nil outside the tour.
    var step: TourStep?
    /// Read now and then by the tour itself. Watched, every scroll would redraw it.
    @ObservationIgnored private var frames: [String: CGRect] = [:]

    func mark(_ id: String, _ frame: CGRect?) { frames[id] = frame }

    /// The topmost thing on screen whose mark begins with `spot`. The menu is all its rows together.
    func frame(_ spot: String) -> CGRect? {
        let screen = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        let found = frames.filter { $0.key.hasPrefix(spot) && $0.value.width > 1 && screen.contains(CGPoint(x: $0.value.midX, y: $0.value.midY)) }.map(\.value)
        if spot == "menu:", let first = found.first { return found.reduce(first) { $0.union($1) } }
        return found.min { ($0.minY, $0.minX) < ($1.minY, $1.minX) }
    }
}

extension View {
    /// Says where this is, for the tour to light up.
    func tourSpot(_ id: String?) -> some View { modifier(TourSpot(id: id)) }
}

private struct TourSpot: ViewModifier {
    let id: String?

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { if let id { Tour.shared.mark(id, $0) } }
            .onDisappear { if let id { Tour.shared.mark(id, nil) } }
    }
}

enum TourStep: CaseIterable {
    case copies, versions, hold, categories, top, menu, remind, past, pause, several, multiview, watch, teams, search, phone, again

    /// Without a TV provider there are no channels to explain.
    static func shown(live: Bool, titles: Bool) -> [TourStep] {
        allCases.filter { step in
            switch step {
            case .menu, .phone, .again: return true
            case .search: return titles
            default: return live
            }
        }
    }

    var page: Page {
        switch self {
        case .watch, .teams: return .sports
        case .search: return .movies
        case .phone, .again: return .settings
        default: return .live
        }
    }

    /// What it points at. Nil where the card shows a drawing of its own.
    var spot: String? {
        switch self {
        case .copies: return "copies:"
        case .versions, .hold, .top, .past: return "row:"
        case .categories: return "categories"
        case .menu: return "menu:"
        case .remind: return "soon:"
        case .teams: return "teams"
        case .search: return "search"
        case .phone: return "phone"
        case .again: return "again"
        case .pause, .several, .multiview, .watch: return nil
        }
    }

    var words: (title: String, text: String) {
        switch self {
        case .copies: return ("Copies are folded into one", "The stack and number mean this row holds several copies of a channel. Thor plays the sharpest.")
        case .versions: return ("Pick another copy", "Hold the click on the channel and choose Versions.")
        case .hold: return ("Hold the click for more", "Favorites, multiview, record, hide and more. Hold the click on any channel.")
        case .categories: return ("The list of categories", "Press Play/Pause anywhere in the guide to open it.")
        case .top: return ("Back goes to the top", "Far down a category, press Back to jump to its first channel.")
        case .menu: return ("The menu", "Press left at the edge of a page, or Back.")
        case .remind: return ("Get reminded", "Click a show that hasn't started. Reminders show while Thor is open.")
        case .past: return ("Start over or record", "Start over and Past shows work where your provider keeps them. Recording needs Thor to stay on screen.")
        case .pause: return ("Pause and rewind live TV", "One click brings up the time bar. Click again to pause. Changing the channel clears it.")
        case .several: return ("Several channels at once", "In the player, press up for the buttons, then Multiview.")
        case .multiview: return ("Multiview", "Click one to hear it, again to fill the screen. Hold for more. It needs a plan with as many streams.")
        case .watch: return ("Where to watch", "Showing it: the teams are named in your guide or on the channel. Maybe: a network listed for the game.")
        case .teams: return ("Your teams", "Pick the teams and leagues you follow.")
        case .search: return ("The hidden search", "Press up from the first row.")
        case .phone: return ("Set up from your phone", "Scan a code to sign in, add profiles and set a PIN.")
        case .again: return ("That's it", "Run this tour again from here whenever you like.")
        }
    }
}

/// The tour: the app itself, greyed, with one thing lit and a card that says what it is. It lies over the app as a
/// screen of its own, so the highlight can't wander into the page beneath.
struct TourScreen: View {
    @Environment(AppModel.self) private var model
    @State private var at = 0
    @State private var forward = true
    @State private var lit: CGRect?
    @State private var cardHeight: CGFloat = 340
    @State private var from: Page?
    @FocusState private var button: Turn?

    private enum Turn { case back, next }

    private var moves: Bool { model.preferences.animations && !UIAccessibility.isReduceMotionEnabled }
    private var steps: [TourStep] { TourStep.shown(live: model.account != nil, titles: model.showsTitles) }

    var body: some View {
        let all = steps, index = min(at, all.count - 1), step = all[index]
        let hole = lit?.insetBy(dx: -12, dy: -12)
        let spot = cardSpot(beside: hole)
        ZStack(alignment: .topLeading) {
            ZStack(alignment: .topLeading) {
                Color.black.opacity(step.spot == nil ? 0.9 : 0.76)
                if let hole {
                    RoundedRectangle(cornerRadius: 26, style: .continuous)
                        .frame(width: hole.width, height: hole.height)
                        .offset(x: hole.minX, y: hole.minY)
                        .blendMode(.destinationOut)
                }
            }
            .compositingGroup()
            if let hole {
                RoundedRectangle(cornerRadius: 26, style: .continuous).strokeBorder(Color.white, lineWidth: 4)
                    .frame(width: hole.width, height: hole.height)
                    .offset(x: hole.minX, y: hole.minY)
            }
            card(step, index: index, of: all.count)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { cardHeight = $0 }
                .offset(x: spot.x, y: spot.y)
        }
        .frame(width: 1920, height: 1080, alignment: .topLeading)
        .ignoresSafeArea()
        .animation(moves ? Animation.spring(response: 0.45, dampingFraction: 0.85) : nil, value: lit)
        .animation(moves ? Animation.easeOut(duration: 0.25) : nil, value: index)
        .presentationBackground(.clear)
        .defaultFocus($button, .next)
        .onExitCommand(perform: finish)
        .onAppear {
            from = model.page
            button = .next
        }
        .onDisappear { Tour.shared.step = nil }
        .task(id: index) { await arrive(step) }
    }

    /// Goes to the step's page and keeps the light on its thing. A step with nothing to point at, such as no channel
    /// with copies, is passed over.
    private func arrive(_ step: TourStep) async {
        Tour.shared.step = step
        if model.page != step.page {
            lit = nil
            model.rearrange()
            model.page = step.page
        }
        guard let spot = step.spot else { lit = nil; return }
        // The old page has to be gone, or its marks would still be found.
        try? await Task.sleep(for: .milliseconds(400))
        var missed = 0
        while !Task.isCancelled {
            if let found = Tour.shared.frame(spot) {
                if found != lit { lit = found }
                missed = 0
            } else {
                lit = nil
                missed += 1
                // Channels and guide can take a moment to load.
                if missed > 40 { return pass() }
            }
            try? await Task.sleep(for: .milliseconds(150))
        }
    }

    private func pass() {
        let next = at + (forward ? 1 : -1)
        if next < 0 { forward = true; at += 1 } else if next >= steps.count { finish() } else { at = next }
    }

    private func finish() {
        Tour.shared.step = nil
        model.rearrange()
        if let from { model.page = from }
        model.tutorial = false
    }

    private func cardSpot(beside hole: CGRect?) -> CGPoint {
        let width: CGFloat = 640
        guard let hole else { return CGPoint(x: (1920 - width) / 2, y: max((1080 - cardHeight) / 2, 40)) }
        var x = min(hole.minX, 1920 - width - 40), y = hole.minY
        if hole.maxX + width + 70 < 1920 {
            x = hole.maxX + 30
        } else if hole.minX > width + 70 {
            x = hole.minX - width - 30
        } else {
            y = hole.maxY + cardHeight + 70 < 1080 ? hole.maxY + 30 : hole.minY - cardHeight - 30
        }
        return CGPoint(x: x, y: max(40, min(y, 1040 - cardHeight)))
    }

    private func card(_ step: TourStep, index: Int, of count: Int) -> some View {
        let words = step.words
        return VStack(alignment: .leading, spacing: 16) {
            drawing(step)
            Text("\(index + 1) of \(count)").font(.system(size: 21)).foregroundStyle(Theme.faint)
            Text(words.title).font(.system(size: 36, weight: .bold))
            Text(words.text).font(.system(size: 26)).lineSpacing(6).foregroundStyle(Theme.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 16) {
                Button("Back") { forward = false; at = max(index - 1, 0) }
                    .buttonStyle(PillStyle())
                    .focused($button, equals: .back)
                    .disabled(index == 0)
                Button(index == count - 1 ? "Done" : "Next") {
                    if index == count - 1 { finish() } else { forward = true; at = index + 1 }
                }
                .buttonStyle(PillStyle(primary: true))
                .focused($button, equals: .next)
            }
            .padding(.top, 12)
        }
        .foregroundStyle(.white)
        .padding(36)
        .frame(width: 640, alignment: .leading)
        .background(Color(white: 0.11), in: RoundedRectangle(cornerRadius: Theme.panelRadius, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Theme.panelRadius, style: .continuous).strokeBorder(Theme.hairline))
    }

    /// For what tvOS won't let an app open by itself, and what would take a stream or a live game to show.
    @ViewBuilder private func drawing(_ step: TourStep) -> some View {
        switch step {
        case .versions: list(["Add to Favorites", "Versions", "Multiview"], on: "Versions")
        case .hold: list(["Add to Favorites", "Record", "Multiview", "Hide this channel"], on: "Add to Favorites")
        case .past: list(["Start over", "Past shows", "Record"], on: "Start over")
        case .pause:
            VStack(spacing: 14) {
                Capsule().fill(Color.white.opacity(0.2)).frame(height: 12)
                    .overlay(alignment: .leading) { Capsule().fill(Color.white).frame(width: 390) }
                HStack { Text("Paused · 2:14 behind"); Spacer(); Text("Live") }.font(.system(size: 22)).foregroundStyle(Theme.secondary)
            }
            .padding(.bottom, 12)
        case .several: list(["Start over", "Record", "Multiview", "Audio & CC"], on: "Multiview")
        case .multiview:
            Grid(horizontalSpacing: 10, verticalSpacing: 10) {
                GridRow { pane(1, on: true); pane(2) }
                GridRow { pane(3); pane(4) }
            }
        case .watch:
            VStack(spacing: 8) {
                line("CBS", "Showing it")
                line("NFL Network", "Maybe")
            }
        default: EmptyView()
        }
    }

    private func list(_ items: [String], on: String) -> some View {
        VStack(spacing: 4) {
            ForEach(items, id: \.self) { item in
                Text(item).font(.system(size: 25, weight: .medium))
                    .foregroundStyle(item == on ? Color.black : .white)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 22).padding(.vertical, 12)
                    .background(item == on ? Color.white : Theme.subtle, in: Theme.chip)
            }
        }
        .padding(.bottom, 8)
    }

    private func pane(_ number: Int, on: Bool = false) -> some View {
        Text("\(number)").font(.system(size: 30, weight: .bold))
            .frame(width: 279, height: 150)
            .background(Color.white.opacity(on ? 0.16 : 0.07), in: Theme.chip)
            .overlay(Theme.chip.strokeBorder(on ? Color.white : .clear, lineWidth: 4))
    }

    private func line(_ name: String, _ how: String) -> some View {
        HStack { Text(name); Spacer(); Text(how).opacity(0.55) }
            .font(.system(size: 26, weight: .semibold))
            .padding(22)
            .background(Theme.subtle, in: Theme.chip)
    }
}
