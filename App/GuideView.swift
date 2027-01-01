import SwiftUI

/// What the guide shows first, kept for the next visit. Without it the page came up empty and filled in while it was still arriving.
struct GuideMemory {
    let generation: Int
    let group: String
    let groups: [Category]
    let channels: [Playable]
    /// Of the first rows only: the guide opens at the top.
    let schedule: [String: [Programme]]
    let tone: Color

    /// Nothing was hidden, reordered or loaded anew since, and it is the same category.
    @MainActor func fits(_ model: AppModel) -> Bool { generation == model.generation && group == model.category[.live] ?? groups.first?.id }
}

/// Live TV: a preview and the programme's details on top, the timeline below.
struct GuideView: View {
    @Environment(AppModel.self) private var model
    @State private var groups: [Category] = []
    @State private var channels: [Playable] = []
    @State private var schedule: [String: [Programme]] = [:]
    @State private var loading = true
    @State private var error: String?
    /// The channels of this group couldn't be had.
    @State private var missing = false
    /// Counts the times everything was loaded anew, so that each row asks for its programmes again.
    @State private var round = 0
    @State private var shown: Playable?
    @State private var cell: GuideCell?
    @State private var tone = Theme.glowCool
    /// The colour that goes with the first channel.
    @State private var topTone = Theme.glowCool
    /// Which list is on show, and as of when. Loading it once more changes it in place.
    @State private var listed: String?
    /// How far ahead the timeline has been moved, in half hours.
    @State private var ahead = 0
    @State private var preview = GuidePreview()
    @State private var opened = Date()
    @State private var entered = false
    /// Set to bring a row into view, and counted up to highlight the category button.
    @State private var scrollTo: String?
    @State private var summons = 0
    /// Another category was picked: go straight to its first channel.
    @State private var switched = false
    /// The list of sections is open, and which of its rows has the highlight.
    @State private var choosing = false
    @State private var held = false
    /// The row it was on last. It is let go of for a moment when the list closes.
    @State private var aimed: String?
    /// How the guide was when the list opened, for going back to it.
    @State private var was: Before?
    @State private var counts: [String: Int] = [:]
    /// The list's headings, worked out once and not at every step through it.
    @State private var sides: [PlaylistSide] = []
    /// The menu of playlists is open over the list.
    @State private var picking = false
    /// What is being given a new name, and what has been typed for it.
    @State private var renaming: Renaming?
    @State private var typed = ""
    /// The channel that was highlighted last, and since when none is.
    @State private var lastRow: String?
    @State private var away: Date?
    @Environment(\.scenePhase) private var phase
    @Environment(\.moves) private var moves
    @Environment(\.pageInset) private var inset
    @FocusState private var focus: Spot?

    init(_ memory: GuideMemory?) {
        guard let memory, let first = memory.channels.first else { return }
        _groups = State(initialValue: memory.groups)
        _channels = State(initialValue: memory.channels)
        _schedule = State(initialValue: memory.schedule)
        _loading = State(initialValue: false)
        _shown = State(initialValue: first)
        _cell = State(initialValue: Self.running(memory.schedule[first.id]))
        _tone = State(initialValue: memory.tone)
        _topTone = State(initialValue: memory.tone)
        _listed = State(initialValue: Self.mark(memory.generation, memory.group))
    }

    private static func mark(_ generation: Int, _ group: String) -> String { "\(generation)|\(group)" }

    private static func running(_ programmes: [Programme]?) -> GuideCell? {
        let now = Date()
        return programmes?.first { $0.isOn(at: now) }.map { GuideCell(start: $0.start, end: $0.end, programme: $0) }
    }

    private func remember() {
        guard let group = groupID, listed == Self.mark(model.generation, group), !channels.isEmpty else { return }
        let top = Dictionary(channels.prefix(12).compactMap { one in schedule[one.id].map { (one.id, $0) } }, uniquingKeysWith: { a, _ in a })
        model.guideMemory = GuideMemory(generation: model.generation, group: group, groups: groups, channels: channels, schedule: top, tone: topTone)
    }

    enum Spot: Hashable {
        case cell(String, Date)
        /// Unseen stops at the ends of a row: landing on one turns the page.
        case later(String), earlier(String)
        /// The same at the very beginning of a row, where left opens the sections.
        case sections(String)
    }

    private struct Before {
        let category: String?
        let group: String?
        let channels: [Playable]
        let listed: String?
        let ahead: Int
        /// Nil when it was opened from the section's name.
        let spot: Spot?
    }

    private static let half: TimeInterval = 1800
    private static let halves = 5
    /// How far the timeline goes either way, in half hours. The past is off until switched on in Settings.
    private var furthest: Int { model.preferences.guideAhead * 2 - Self.halves + 1 }
    private var earliest: Int { model.preferences.guidePast * -2 }
    private var style: SectionStyle { model.preferences.guideSections }
    private var nameWidth: CGFloat { choosing ? style.names : 320 }
    private var narrow: Bool { nameWidth < 320 }
    /// Takes what the menu leaves free.
    private var timeWidth: CGFloat { 1370 + Theme.railInset - inset }
    private var rowHeight: CGFloat { model.preferences.compactGuide ? 84 : 106 }

    var body: some View {
        ZStack {
            background
            if let error {
                Notice(icon: "wifi.exclamationmark", title: "Live TV didn't load", message: error) { Task { await start() } }
            } else {
                TimelineView(.periodic(from: .now, by: 30)) { context in
                    let from = windowStart(context.date, ahead)
                    VStack(alignment: .leading, spacing: 22) {
                        top(now: context.date)
                        grid(from: from, now: context.date).entrance(5)
                    }
                    .onChange(of: focus) { _, spot in moved(to: spot, from: from) }
                }
                .padding(.leading, inset)
                .padding(.trailing, 50)
                .padding(.top, 34)
                .ignoresSafeArea()
                .besideMenu()
            }
        }
        .task(id: model.generation) { await start() }
        .modifier(RenameQuestion(renaming: $renaming, typed: $typed, save: save))
        .task(id: model.category[.live]) {
            // Moving through the sections only shows what is in them, and going back finds everything as it was.
            switched = entered && !choosing && listed != groupID.map { Self.mark(model.generation, $0) }
            await loadChannels()
        }
        .task(id: shown?.id) {
            guard let art = shown?.art else { return }
            // Only for a channel that is rested on: going down the list would fetch and fade a colour for every one passed.
            try? await Task.sleep(for: .milliseconds(200))
            guard !Task.isCancelled else { return }
            let first = shown?.id == channels.first?.id
            let next = await ArtLoader.shared.glow(art)[0]
            if !Task.isCancelled, first { topTone = next }
            if !Task.isCancelled { withAnimation(.easeInOut(duration: 0.6)) { tone = next } }
        }
        .task(id: previewKey) {
            guard let shown, previewAllowed else {
                preview.stop(model, keep: phase != .background && !model.dozing && (model.playing == nil || shown.map(model.hasRoom) ?? false))
                return
            }
            // Wait until the highlight settles, so passing over a channel never opens it. A channel that was just left
            // goes on at once, and where the plan has no second stream for it, a short look around doesn't end it.
            if !model.carries(shown) { try? await Task.sleep(for: .seconds(preview.kept && !model.hasRoom(shown) ? 6 : model.preferences.previewWait == 0 ? 1.2 : Double(model.preferences.previewWait) / 10)) }
            if !Task.isCancelled { preview.play(shown, app: model) }
        }
        .onDisappear {
            remember()
            preview.stop(model, keep: true)
            model.heard = nil
            if model.stepPage == .live { model.stepPage = nil }
        }
        // From anywhere in the list: Back returns to the top, Play/Pause opens the categories.
        .onChange(of: choosing || !atTop, initial: true) { _, steps in if steps { model.stepPage = .live } else if model.stepPage == .live { model.stepPage = nil } }
        .onChange(of: model.steps) { _, _ in
            if choosing, picking {
                model.rearrange()
                picking = false
            } else if choosing { leaveSections() } else if !atTop { toTop() }
        }
        .onPlayPauseCommand { if choosing { pick(aimed) } else { openSections(from: focus) } }
        // Closing a panel that was opened from a channel brings the highlight back to it.
        .onChange(of: model.drawer) { closed, now in
            guard now == nil else { return }
            let channel: Playable
            switch closed {
            case .guide(let one)?, .versions(let one)?, .past(let one)?: channel = entry(for: one) ?? one
            case .arrange(_, _, let id?)?:
                guard let moved = channels.first(where: { $0.id == id }) else { return }
                Task {
                    // By now the list is on its way in its new order, if that changed.
                    try? await Task.sleep(for: .milliseconds(120))
                    if model.drawer == nil { model.guideTarget = GuideTarget(channel: moved) }
                }
                return
            default: return
            }
            Task {
                try? await Task.sleep(for: .milliseconds(120))
                let from = windowStart(Date(), ahead), to = from.addingTimeInterval(Self.half * Double(Self.halves))
                let cells = GuideCell.row(schedule[channel.id] ?? [], from: from, to: to)
                focus = .cell(channel.id, cells.first?.start ?? from)
            }
        }
        .onChange(of: model.guideTarget) { _, target in if target != nil { choosing = false; Task { await goToTarget() } } }
        .onChange(of: model.entries) { _, _ in
            if choosing { return }
            guard let channel = shown ?? channels.first else { return }
            let from = windowStart(Date(), ahead), to = from.addingTimeInterval(Self.half * Double(Self.halves))
            let cells = GuideCell.row(schedule[channel.id] ?? [], from: from, to: to)
            focus = .cell(channel.id, cells.first { $0.start == cell?.start }?.start ?? from)
        }
        .onChange(of: model.library.favourites) { _, _ in
            guard groupID == AppModel.favoritesGroup.id else { return }
            channels = model.favouriteChannels
        }
        // Another version was picked, or a channel was split: the list changes in place.
        .onChange(of: model.library.picks.map(\.id)) { _, _ in Task { await refold() } }
        .onChange(of: model.library.splits) { _, _ in Task { await refold() } }
        .onChange(of: groups) { _, now in sides = model.guideSides(now); SectionName.prepare(now) }
        // The lists were fetched again behind the scenes.
        .onChange(of: model.listRound) { _, _ in Task { await relist() } }
    }

    /// On the first channel, or up in the bar, Back goes on to the sidebar as everywhere else.
    private var atTop: Bool {
        guard case .cell(let id, _)? = focus else { return true }
        return id == channels.first?.id
    }

    /// The entry in the list that stands for a channel, which may be another copy of it.
    private func entry(for channel: Playable) -> Playable? {
        channels.first { $0.id == channel.id } ?? {
            let copies = Set(model.versions(of: channel).map(\.id))
            return copies.count > 1 ? channels.first { copies.contains($0.id) } : nil
        }()
    }

    /// Takes over new groups and channels without emptying anything.
    private func relist() async {
        if let fresh = try? await model.groups(.live), !fresh.isEmpty {
            // With no group picked it is the first one that shows. If that is another one now, it stays as it is until the next visit.
            if model.category[.live] != nil || fresh.first?.id == groups.first?.id { groups = fresh }
        }
        await refold()
        await model.findCopies()
        await count()
    }

    private func refold() async {
        guard let group = groupID, !loading else { return }
        let old = channels, spot = focus
        guard let list = try? await model.channels(group), list != old, !list.isEmpty || old.isEmpty, group == groupID else { return }
        // The highlighted channel may be gone. The highlight then goes to a neighbor, and not to the menu.
        if case .cell(let id, _)? = spot, !list.contains(where: { $0.id == id }) { model.rearrange() }
        let known = Set(old.map(\.id))
        for new in list where !known.contains(new.id) {
            // Same channel, same programmes.
            let copies = model.versions(of: new)
            if let before = old.first(where: { one in copies.contains { $0.id == one.id } }) { schedule[new.id] = schedule[before.id] }
        }
        channels = list
        if let was = shown, !list.contains(where: { $0.id == was.id }), let now = entry(for: was) {
            shown = now
            if case .cell(was.id, let start)? = spot { focus = .cell(now.id, start) }
        }
    }

    // MARK: Sections

    /// `spot` is what to go back to: a programme, or nil for the section's name.
    private func openSections(from spot: Spot?) {
        guard !choosing else { return }
        // With every group hidden there is nothing to pick from, only something to bring back.
        guard !groups.isEmpty else { model.drawer = .categories(.live); return }
        was = Before(category: model.category[.live], group: groupID, channels: channels, listed: listed, ahead: ahead, spot: spot)
        aimed = groupID
        held = false
        sides = model.guideSides(groups)
        picking = false
        choosing = true
        Task { await count() }
    }

    /// The numbers beside the sections. They are there before the list opens, and stay as they are when nothing changed.
    private func count() async {
        let new = await model.channelCounts()
        if !new.isEmpty, new != counts { counts = new }
    }

    /// Closes the list on a section, and goes to its first channel.
    private func pick(_ id: String?) {
        guard choosing, let group = id ?? groupID else { return }
        if group == was?.group { leaveSections(); return }
        model.rearrange()
        choosing = false
        was = nil
        guard group == groupID, listed == Self.mark(model.generation, group), let first = channels.first else {
            // Still on its way. The section's name has the highlight until then, and enter() passes it on.
            switched = true
            loading = true
            channels = []
            summons += 1
            if group != groupID { model.category[.live] = group } else { Task { await loadChannels() } }
            return
        }
        shown = first
        cell = Self.running(schedule[first.id])
        settle(on: .cell(first.id, firstStart(first.id)))
    }

    /// Closes the list and puts everything back as it was.
    private func leaveSections() {
        guard choosing, let was else { return }
        model.rearrange()
        choosing = false
        self.was = nil
        if listed != was.listed || missing {
            channels = was.channels
            listed = was.listed
            ahead = was.ahead
            loading = false
            missing = false
        }
        if model.category[.live] != was.category { model.category[.live] = was.category }
        if let spot = was.spot { settle(on: spot) } else { summons += 1 }
    }

    /// Closes the list for a panel that was opened from it.
    private func leaveSections(for drawer: Drawer) {
        leaveSections()
        model.drawer = drawer
    }

    /// The row has to be on screen, and out of the list's hands, before it can be highlighted.
    private func settle(on spot: Spot) {
        if case .cell(let id, _) = spot { scrollTo = id }
        Task {
            for (turn, wait) in [50, 150, 300].enumerated() {
                try? await Task.sleep(for: .milliseconds(wait))
                guard !choosing, model.drawer == nil, turn == 0 || focus == nil else { return }
                focus = spot
            }
        }
    }

    private func firstStart(_ id: String) -> Date {
        let from = windowStart(Date(), ahead)
        return GuideCell.row(schedule[id] ?? [], from: from, to: from.addingTimeInterval(Self.half * Double(Self.halves))).first?.start ?? from
    }

    private func toTop() {
        scrollTo = channels.first?.id
        summons += 1
    }

    /// Opens the right category, scrolls to the channel and highlights the programme.
    private func goToTarget() async {
        guard let target = model.guideTarget, !loading else { return }
        guard let channel = entry(for: target.channel) else {
            // Loading that category ends up here again.
            if let group = target.channel.group, group != groupID, groups.contains(where: { $0.id == group }) {
                model.category[.live] = group
            } else {
                model.guideTarget = nil
            }
            return
        }
        model.guideTarget = nil
        entered = true
        let id = channel.id, now = windowStart(Date(), 0)
        ahead = target.start.map { min(furthest, max(0, Int($0.timeIntervalSince(now) / Self.half))) } ?? 0
        shown = channel
        scrollTo = id
        // The row has to be on screen, and to know its programmes, before one can be highlighted.
        // Coming from the player, the screen also needs a moment to close.
        for round in 0..<12 {
            try? await Task.sleep(for: .milliseconds(150))
            if round > 2, schedule[id] != nil { break }
        }
        let from = windowStart(Date(), ahead)
        let cells = GuideCell.row(schedule[id] ?? [], from: from, to: from.addingTimeInterval(Self.half * Double(Self.halves)))
        focus = .cell(id, target.start.flatMap { start in cells.first { $0.start <= start && start < $0.end } }?.start ?? from)
    }

    private var previewAllowed: Bool { model.preferences.preview && model.playing == nil && !model.opening && !model.dozing && !model.addingPlaylist && !model.settingUp && phase != .background }
    private var previewKey: String { "\(shown?.id ?? "")|\(previewAllowed)" }

    private var background: some View {
        ZStack {
            Theme.canvas
            RadialGradient(colors: [tone.opacity(0.32), .clear], center: .topLeading, startRadius: 0, endRadius: 1500)
            RadialGradient(colors: [Theme.glowWarm.opacity(0.55), .clear], center: .bottomTrailing, startRadius: 0, endRadius: 1300)
        }
        .ignoresSafeArea()
    }

    // MARK: Top

    private func top(now: Date) -> some View {
        HStack(spacing: 26) {
            previewBox.frame(width: 590, height: 332).entrance(0)
            details(now: now).frame(maxWidth: .infinity).frame(height: 332).entrance(2)
        }
    }

    private var previewBox: some View {
        let shape = RoundedRectangle(cornerRadius: 34, style: .continuous)
        return ZStack(alignment: .topLeading) {
            Color.black.opacity(0.35)
            if let shown {
                Art(url: shown.art, maxPixel: 420, fit: true) {
                    Image(systemName: "tv").font(.system(size: 70, weight: .light)).foregroundStyle(Theme.faint)
                }
                .padding(90)
            }
            if Demo.isOn {
                Art(url: Demo.still, maxPixel: 900) { Color.clear }
            } else {
                VideoSurface(view: preview.surface).opacity(preview.quality == nil ? 0 : 1)
            }
        }
        .clipShape(shape)
        .overlay(shape.strokeBorder(Theme.hairline, lineWidth: 2))
        .animation(.easeOut(duration: 0.4), value: preview.quality)
    }

    private func details(now: Date) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            if let shown {
                HStack(spacing: 14) {
                    SectionName.text(shown.title, size: 27, weight: .semibold).foregroundStyle(Theme.secondary).lineLimit(1)
                    if let quality = preview.measured(for: shown) { chip(model.sharpMarks >= 0 && (quality == "4K" || Sharpness.isDenied(shown)) ? Sharpness.label(shown) ?? quality : quality).transition(.opacity) }
                    if let badge = cell?.programme?.badge { chip(badge) }
                    if model.isFavourite(shown) { Image(systemName: "heart.fill").font(.system(size: 22)) }
                }
                if let programme = cell?.programme {
                    // Fitting a title with letters from other fonts means slow tries, so those have one size.
                    let rare = programme.title.contains(where: SmallPrint.isRare)
                    SectionName.text(programme.title, size: rare ? 36 : 44, weight: .bold).lineLimit(1).minimumScaleFactor(rare ? 1 : 0.7)
                    Text(programme.summary ?? "No description")
                        .font(.system(size: 25))
                        .foregroundStyle(programme.summary == nil ? Theme.faint : .white.opacity(0.78))
                        .lineLimit(3)
                    Spacer(minLength: 0)
                    HStack(spacing: 24) {
                        Text("\(when(programme, now)) · \(Int(programme.end.timeIntervalSince(programme.start) / 60)) min")
                        if programme.end <= now { Text(model.archived(shown).map { CatchUp.reaches($0, programme.start) } == true ? "Click to watch it" : "Over").foregroundStyle(Theme.faint) }
                        if model.recordings.open(shown, programme.start) != nil { RecordingBadge() }
                        if programme.start > now {
                            let on = model.library.reminds(Reminder.id(shown, programme.start))
                            Label { Text(on ? "Reminder set" : "Click for a reminder") } icon: { MovingSymbol(on ? "bell.fill" : "bell") }
                                .foregroundStyle(on ? Color.white : Theme.faint)
                                // Another show's bell is another bell. It rings only when this one is switched on.
                                .id(Reminder.id(shown, programme.start))
                        }
                    }
                    .font(.system(size: 26, weight: .medium))
                    if programme.isOn(at: now) { ProgressLine(value: programme.progress(at: now), height: 8) }
                } else {
                    Text("No guide information").font(.system(size: 44, weight: .bold))
                    Text("You can still watch this channel.").font(.system(size: 25)).foregroundStyle(Theme.secondary)
                    Spacer(minLength: 0)
                }
            }
        }
        .padding(34)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .glassPanel(radius: 34)
        .animation(.easeOut(duration: 0.2), value: preview.quality)
    }

    private func chip(_ words: String) -> some View {
        Text(words).font(.system(size: 19, weight: .heavy)).padding(.horizontal, 12).padding(.vertical, 5).background(Color.white.opacity(0.16), in: Theme.badge)
    }

    private func when(_ p: Programme, _ now: Date) -> String {
        let day = Calendar.current.isDate(p.start, inSameDayAs: now) || p.isOn(at: now) ? "" : weekday(p.start) + ", "
        return "\(day)\(clock(p.start)) – \(clock(p.end))"
    }

    // MARK: Timeline

    private func grid(from: Date, now: Date) -> some View {
        ZStack(alignment: .topLeading) {
            timeline(from: from, now: now)
                .offset(x: choosing ? style.shift : 0)
                // Not before the list has the highlight: taken from under it, it would land in the menu.
                .disabled(choosing && held)
            if choosing {
                if style == .drop { SectionShade().transition(.opacity) }
                SectionColumn(groups: groups, sides: sides, picking: $picking, counts: counts, current: groupID, start: groupID, radius: style.radius, held: $held,
                              aim: { aimed = $0 }, pick: pick, open: leaveSections(for:),
                              rename: { ask(.group($0), $0.name) }) { group in
                    leaveSections()
                    model.setHidden(true, .live, groups: [group.id])
                    model.applyHiding()
                }
                .frame(width: style.width)
                .padding(.top, -style.rise)
                .padding(.bottom, 24)
                .offset(x: style.place)
                .transition(SectionMove(style: style, edge: inset + style.place))
            }
        }
        .animation(moves ? style.pace : nil, value: choosing)
    }

    private func timeline(from: Date, now: Date) -> some View {
        let to = from.addingTimeInterval(Self.half * Double(Self.halves))
        return ZStack(alignment: .top) {
            ScrollViewReader { scroll in
                // tvOS's own list, which reuses its rows. A lazy stack keeps every row passed and stands still in a long group.
                // No .id on a row: it would have the list build them all.
                List {
                    ForEach(channels) { channel in
                        row(channel, from: from, to: to, now: now)
                            // Room for the outline of a programme at either end.
                            .listRowInsets(EdgeInsets(top: 0, leading: 24, bottom: 10, trailing: 24))
                            .listRowBackground(Color.clear)
                    }
                }
                .listStyle(.plain)
                .scrollIndicators(.hidden)
                .contentMargins(.top, 92, for: .scrollContent)
                .contentMargins(.bottom, 60, for: .scrollContent)
                .environment(\.defaultMinListRowHeight, 1)
                .focusSection()
                .padding(.horizontal, -24)
                .onChange(of: scrollTo) { _, id in
                    guard let id else { return }
                    scroll.scrollTo(id, anchor: id == channels.first?.id ? .top : .center)
                    scrollTo = nil
                }
            }
            if loading {
                ShieldWait().padding(.top, 200)
            } else if channels.isEmpty {
                Text(nothing).font(.system(size: 28)).foregroundStyle(Theme.faint).padding(.top, 220)
            }
            ruler(from: from, now: now)
        }
    }

    /// Why there are no channels to see.
    private var nothing: String {
        if missing { return "The channels didn't load. Trying again shortly." }
        if groupID == AppModel.favoritesGroup.id { return "Hold the click on a channel to add it here" }
        guard groups.isEmpty else { return "No channels in this group" }
        return model.profile.kids ? "No groups were picked for \(model.profile.name) yet. Settings > Profiles and Help" : "Every group is hidden. Settings > TV Guide"
    }

    /// Rows pass beneath this strip, so its glass has something to bend.
    private func ruler(from: Date, now: Date) -> some View {
        HStack(spacing: 10) {
            HStack(spacing: 6) {
                CategoryButton(section: .live, name: groupName, plain: true, summons: summons) { openSections(from: nil) }
                    .tourSpot("categories")
                Spacer(minLength: 0)
                if ahead != 0 { Button("Now") { ahead = 0 }.buttonStyle(LinkStyle()) }
            }
            .padding(.leading, 10)
            .frame(width: 320)
            .opacity(narrow ? 0 : 1)
            .frame(width: nameWidth, alignment: .leading)
            ZStack(alignment: .leading) {
                Color.clear
                ForEach(0..<Self.halves, id: \.self) { i in
                    let tick = from.addingTimeInterval(Self.half * Double(i))
                    let fullHour = Calendar.current.component(.minute, from: tick) == 0
                    let named = i == 0 && !Calendar.current.isDate(tick, inSameDayAs: now)
                    Text(named ? "\(weekday(tick)) \(clock(tick))" : clock(tick))
                        .font(.system(size: 25, weight: fullHour ? .bold : .medium))
                        .foregroundStyle(fullHour ? Color.white : Theme.secondary)
                        .offset(x: timeWidth / CGFloat(Self.halves) * CGFloat(i) + 16)
                }
            }
        }
        .frame(height: 74)
        .glassPanel(radius: Theme.cardRadius)
        // Shorter while the names step aside, and still at the left.
        .frame(maxWidth: .infinity, alignment: .leading)
        .focusSection()
    }

    private func row(_ channel: Playable, from: Date, to: Date, now: Date) -> some View {
        let key = RowKey(channel: channel, programmes: schedule[channel.id], from: from, to: to, now: now, copies: model.versions(of: channel).count,
                         archive: model.archived(channel), earlier: ahead > earliest, later: ahead < furthest,
                         nameWidth: nameWidth, timeWidth: timeWidth, rowHeight: rowHeight,
                         quality: Sharpness.label(channel), marked: model.sharpMarks)
        return Row(key: key, focus: $focus, page: self)
            .equatable()
        .task(id: "\(model.guideVersion)|\(round)") {
            // Rows flying past during a fast scroll are gone before this ends, and ask for nothing. So are those of a section passed by.
            try? await Task.sleep(for: .milliseconds(!choosing ? 180 : schedule[channel.id] == nil ? 300 : 700))
            guard !Task.isCancelled else { return }
            // Each row written draws the whole guide again, so a filled one waits until the sections are closed.
            while choosing, schedule[channel.id] != nil, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(200)) }
            guard !Task.isCancelled else { return }
            let found = await model.guide(channel)
            let now = Date()
            await SectionName.learn(found.filter { $0.end > now }.prefix(6).map(\.title), size: 26, weight: .semibold)
            guard !Task.isCancelled else { return }
            if schedule[channel.id] != found { schedule[channel.id] = found }
            if shown?.id == channel.id || shown == nil { showCurrent(channel) }
        }
    }

    // MARK: Moving about

    private func windowStart(_ now: Date, _ ahead: Int) -> Date {
        let t = now.timeIntervalSince1970
        return Date(timeIntervalSince1970: t - t.truncatingRemainder(dividingBy: Self.half) + Self.half * Double(ahead))
    }

    private func moved(to spot: Spot?, from: Date) {
        model.stir()
        let length = Self.half * Double(Self.halves)
        // Going left keeps the highlight in the row without a break. Anything else that lands there comes from elsewhere.
        let stayed = away.map { Date().timeIntervalSince($0) < 0.1 } ?? true
        away = spot == nil ? Date() : nil
        switch spot {
        case .cell(let id, let start)?:
            lastRow = id
            guard let channel = channels.first(where: { $0.id == id }) else { return }
            shown = channel
            cell = GuideCell.row(schedule[id] ?? [], from: from, to: from.addingTimeInterval(length)).first { $0.start == start }
        case .later(let id)?: turn(id, from: from, by: 3)
        case .earlier(let id)?: turn(id, from: from, by: -3)
        case .sections(let id)?:
            let first = Spot.cell(id, firstStart(id))
            if stayed, lastRow == id, !choosing { openSections(from: first) } else { Task { await Task.yield(); focus = first } }
        case nil: break
        }
    }

    /// Moves the timeline and puts the highlight on the programme that comes next in that direction.
    private func turn(_ id: String, from: Date, by step: Int) {
        let length = Self.half * Double(Self.halves)
        let target = min(furthest, max(earliest, ahead + step))
        let start = from.addingTimeInterval(Self.half * Double(target - ahead))
        let cells = GuideCell.row(schedule[id] ?? [], from: start, to: start.addingTimeInterval(length))
        let edge = step > 0 ? from.addingTimeInterval(length) : from
        let next = step > 0 ? cells.first { $0.start >= edge } ?? cells.last : cells.last { $0.end <= edge } ?? cells.first
        ahead = target
        guard let next else { return }
        Task {
            await Task.yield()
            focus = .cell(id, next.start)
        }
    }

    private func showCurrent(_ channel: Playable) {
        shown = channel
        if case .cell(channel.id, _)? = focus, cell?.programme != nil { return }
        cell = Self.running(schedule[channel.id])
    }

    private func ask(_ what: Renaming, _ name: String) {
        typed = name
        renaming = what
    }

    /// The list changes in place, so the highlight stays where it is.
    private func save(_ what: Renaming, _ name: String) {
        switch what {
        case .channel(let channel):
            let title = model.rename(channel: channel, to: name)
            if shown?.id == channel.id { shown?.title = title }
            Task { await refold() }
        case .group(let group):
            model.rename(group: group, to: name)
            Task { if let fresh = try? await model.groups(.live) { groups = fresh } }
        }
    }

    private func hide(_ channel: Playable) {
        // All copies, or the next one would take its place.
        for one in model.versions(of: channel) { model.setHidden(true, channel: one) }
        channels.removeAll { $0.id == channel.id }
        if shown?.id == channel.id { shown = channels.first; cell = nil }
    }

    /// A click: what is on plays, what is over plays from the archive, and what is still to come gets a reminder.
    private func choose(_ block: GuideCell, on channel: Playable, _ later: Reminder?, _ now: Date) {
        if let later { model.toggle(later); return }
        if let programme = block.programme, programme.end <= now, startOver(programme, on: channel) { return }
        watch(channel)
    }

    @discardableResult
    private func startOver(_ programme: Programme, on channel: Playable) -> Bool {
        guard let source = model.archived(channel), CatchUp.reaches(source, programme.start) else { return false }
        // Its stream may be the only one.
        preview.stop(model, keep: false)
        return model.startOver(programme, on: channel)
    }

    private func watch(_ channel: Playable) {
        guard let index = channels.firstIndex(where: { $0.id == channel.id }) else { return }
        preview.handOver(channel, to: model)
        model.play(channels, at: index)
    }

    // MARK: Loading

    private var groupID: String? { model.category[.live] ?? groups.first?.id }

    private var groupName: String {
        // The first favorite makes a group that wasn't there when these were loaded.
        groups.first { $0.id == groupID }?.name ?? (groupID == AppModel.favoritesGroup.id ? AppModel.favoritesGroup.name : "Channels")
    }

    private func start() async {
        error = nil
        do {
            groups = try await model.groups(.live)
            // On the side: nothing on screen waits for it.
            Task { await count() }
            if groupID == nil || listed != Self.mark(model.generation, groupID ?? "") {
                schedule = [:]
                round += 1
            }
            guard groupID != nil else {
                channels = []
                shown = nil
                cell = nil
                missing = false
                loading = false
                return
            }
            await loadChannels()
        } catch is CancellationError {
        } catch {
            testLog("Guide: the groups didn't load, \(error.localizedDescription)")
            self.error = error.localizedDescription
        }
    }

    private func loadChannels() async {
        guard let group = groupID else { return }
        let mark = Self.mark(model.generation, group)
        missing = false
        // With the sections open, the channels there stay until the next ones are.
        if listed != mark, !choosing {
            loading = true
            channels = []
        }
        let list: [Playable]
        do { list = try await model.channels(group) } catch {
            if !Task.isCancelled { testLog("Guide: a group didn't load, \(error.localizedDescription)") }
            guard !Task.isCancelled, group == groupID, listed != mark else { return }
            missing = true
            loading = false
            channels = []
            try? await Task.sleep(for: .seconds(10))
            if !Task.isCancelled, group == groupID, missing { await loadChannels() }
            return
        }
        guard !Task.isCancelled else { return }
        // The first rows come filled, where the programmes are already here.
        var filled: [String: [Programme]] = [:]
        for one in list.prefix(12) where schedule[one.id] == nil { filled[one.id] = model.guideAtHand(one) }
        // Letters of other scripts are looked for before anything is drawn with them, away from the main thread.
        await SectionName.learn(list.prefix(40).map(\.title), size: 23, weight: .semibold)
        let now = Date()
        await SectionName.learn(filled.values.flatMap { $0.filter { $0.end > now }.prefix(6).map(\.title) }, size: 26, weight: .semibold)
        guard !Task.isCancelled else { return }
        schedule.merge(filled) { own, _ in own }
        channels = list
        // The rest of the names while the first rows are looked at.
        Task.detached(priority: .utility) { await SectionName.learn(list.map(\.title), size: 23, weight: .semibold) }
        if choosing {
            // The picture and the details stay with the channel it was opened from until a section is picked.
            ahead = 0
            listed = mark
            loading = false
            scrollTo = list.first?.id
            return
        }
        if listed != mark || shown == nil || !list.contains(where: { $0.id == shown?.id }) {
            ahead = 0
            shown = list.first
            cell = Self.running(list.first.flatMap { schedule[$0.id] })
        }
        listed = mark
        loading = false
        if model.guideTarget != nil { await goToTarget() } else { await enter() }
        guard !Task.isCancelled else { return }
        await model.findCopies()
        await count()
    }

    /// Highlights the first channel once there is one, for a viewer who has already left the menu or picked another category.
    /// As long as the menu is open it stays open, as on every other page. Moving right then steps in, see model.entries.
    private func enter() async {
        guard !entered || switched, let first = channels.first else { return }
        guard switched || !model.menuOpen && focus == nil && Date().timeIntervalSince(opened) < 5 else { entered = true; return }
        entered = true
        switched = false
        try? await Task.sleep(for: .milliseconds(300))
        guard !Task.isCancelled, model.drawer == nil, !model.menuOpen, !choosing else { return }
        // The list may still stand where the last section left it, with the first row not there to be highlighted.
        settle(on: .cell(first.id, firstStart(first.id)))
    }

    private func clock(_ date: Date) -> String { date.timeOfDay }
    private func weekday(_ date: Date) -> String { date.formatted(.dateTime.weekday(.abbreviated)) }
}

private enum Renaming { case channel(Playable), group(Category) }

/// Asks for the new name. Apart from the guide, whose own list of what it does is long enough.
private struct RenameQuestion: ViewModifier {
    @Binding var renaming: Renaming?
    @Binding var typed: String
    let save: (Renaming, String) -> Void

    func body(content: Content) -> some View {
        content.alert("Rename", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } }), presenting: renaming) { what in
            TextField("Name", text: $typed)
            Button("Save") { save(what, typed) }
            Button("Cancel", role: .cancel) {}
        } message: { _ in Text("Leave it empty to go back to your provider's name.") }
    }
}

/// The list of sections with a highlight of its own, so that going through it doesn't draw the whole guide again at every step.
private struct SectionColumn: View {
    let groups: [Category]
    let sides: [PlaylistSide]
    @Binding var picking: Bool
    let counts: [String: Int]
    let current: String?
    let start: String?
    let radius: CGFloat
    /// Whether the list has the highlight.
    @Binding var held: Bool
    let aim: (String) -> Void
    let pick: (String?) -> Void
    let open: (Drawer) -> Void
    let rename: (Category) -> Void
    let hide: (Category) -> Void
    @Environment(AppModel.self) private var model
    @FocusState private var section: String?
    @State private var aimed: String?
    /// The playlist on show.
    @State private var side: String?

    var body: some View {
        SectionList(groups: groups, sides: sides, side: side ?? first, picking: $picking, choose: choose,
                    makeDefault: model.profile.kids ? nil : { model.setDefault(model.accounts[$0.number - 1]) }, counts: counts, current: current, radius: radius, focus: $section, pick: { pick($0) }, open: open, rename: rename, hide: hide)
            .task {
                // Kept from here on: a new default playlist mustn't turn the list over.
                if side == nil { side = first }
                // The list can't take the highlight before it is on screen.
                for wait in [40, 120, 250, 300] {
                    try? await Task.sleep(for: .milliseconds(wait))
                    guard !Task.isCancelled, section == nil, !model.menuOpen else { break }
                    section = start
                }
            }
            // For the Test Log: how often the whole app stood still while the list was open, for how long at most, and on which playlist.
            .task {
                var stalls: [Int: (short: Int, times: Int, longest: Double)] = [:]
                while !Task.isCancelled {
                    let before = Date()
                    try? await Task.sleep(for: .milliseconds(50))
                    let late = Date().timeIntervalSince(before) - 0.05
                    guard late > 0.035, !Task.isCancelled else { continue }
                    let number = sides.first { $0.id == side }?.number ?? 0
                    var one = stalls[number] ?? (short: 0, times: 0, longest: 0)
                    if late > 0.1 { one.times += 1 } else { one.short += 1 }
                    one.longest = max(one.longest, late)
                    stalls[number] = one
                }
                for (number, one) in stalls.sorted(by: { $0.key < $1.key }) {
                    testLog("Sections: playlist \(number) stood still \(one.times) times and stuttered \(one.short) times, \(Int(one.longest * 1000)) ms at most")
                }
            }
            .onChange(of: model.entries) { _, _ in section = picking ? side : aimed ?? start }
            .onChange(of: picking) { _, open in
                if open {
                    // The menu can't take the highlight before it is on screen.
                    Task {
                        for wait in [40, 120, 250] {
                            try? await Task.sleep(for: .milliseconds(wait))
                            guard picking, section == nil || section == SectionList.pill else { break }
                            section = side
                        }
                    }
                } else if section == nil || isOption(section) {
                    section = SectionList.pill
                }
            }
            .onChange(of: section) { was, now in
                // Only ever switched on here: a moment between two rows mustn't switch the whole timeline on and off.
                if now != nil, !held { held = true }
                guard let now else { return }
                model.stir()
                if isOption(now) { return }
                // Up out of the menu closes it.
                if picking, isOption(was) { picking = false }
                if now == SectionList.exit { pick(aimed ?? start) }
                else if now != SectionList.edit, now != SectionList.pill { aimed = now; aim(now) }
            }
    }

    /// The playlist picked last, as long as the section on show is in it. Otherwise the section's own.
    private var first: String {
        if let kept = model.sectionSide, let one = sides.first(where: { $0.id == kept }),
           start == nil || one.place[start ?? ""] != nil { return kept }
        return model.side(of: start)
    }

    private func isOption(_ id: String?) -> Bool { sides.contains { $0.id == id } }

    private func choose(_ id: String) {
        model.rearrange()
        // The button has the highlight before the menu goes.
        section = SectionList.pill
        picking = false
        if side != id { aimed = nil }
        side = id
        model.sectionSide = id
    }
}

private struct CellLabel: View {
    let cell: GuideCell
    /// False while the row's guide is still on its way.
    let known: Bool
    let reminds: Bool
    let records: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let programme = cell.programme {
                HStack(spacing: 8) {
                    if reminds { Image(systemName: "bell.fill").accessibilityLabel("Reminder set") }
                    if records { Image(systemName: "record.circle").accessibilityLabel("Records") }
                    Text(programme.start.timeOfDay + (programme.badge.map { " · \($0)" } ?? ""))
                }
                .font(.system(size: 19, weight: .medium)).opacity(0.6)
                SectionName.text(programme.title, size: 26, weight: .semibold)
            } else {
                Text(known ? "No information" : " ").font(.system(size: 24, weight: .medium)).opacity(0.45)
            }
        }
        .lineLimit(1)
        .padding(.horizontal, 18)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}

/// Everything a channel's row is drawn from. A row is only drawn again when this changes, not at every move of the highlight.
private struct RowKey: Equatable {
    let channel: Playable
    let programmes: [Programme]?
    let from, to, now: Date
    let copies: Int
    let archive: Playable?
    let earlier, later: Bool
    let nameWidth, timeWidth, rowHeight: CGFloat
    let quality: String?
    let marked: Int
}

extension GuideView {
    fileprivate struct Row: View, Equatable {
        fileprivate let key: RowKey
        fileprivate let focus: FocusState<Spot?>.Binding
        /// For what a press does. Whatever is drawn comes from the key, or from what the model tells of by itself.
        fileprivate let page: GuideView

        nonisolated static func == (a: Row, b: Row) -> Bool { a.key == b.key }

        var body: some View {
        let channel = key.channel, from = key.from, to = key.to, now = key.now, copies = key.copies, model = page.model
        let nameWidth = key.nameWidth, timeWidth = key.timeWidth, rowHeight = key.rowHeight, narrow = nameWidth < 320
        return HStack(spacing: 10) {
            HStack(spacing: 16) {
                ChannelLogo(item: channel, size: CGSize(width: 100, height: 70))
                VStack(alignment: .leading, spacing: 6) {
                    SectionName.text(Sharpness.title(channel), size: 23, weight: .semibold).lineLimit(model.preferences.compactGuide ? 1 : 2)
                    let quality = key.quality
                    if quality != nil || copies > 1 {
                        HStack(spacing: 10) {
                            if let quality { Text(quality) }
                            if copies > 1 {
                                HStack(spacing: 4) { Image(systemName: "square.stack.3d.up.fill").font(.system(size: 14)); Text("\(copies)") }
                                    .accessibilityLabel("\(copies) versions")
                                    .tourSpot("copies:\(channel.id)")
                            }
                        }
                        .font(.system(size: 16, weight: .heavy))
                        .foregroundStyle(Theme.secondary)
                    }
                }
                .opacity(narrow ? 0 : 1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 14)
            .frame(width: 320, height: rowHeight)
            .frame(width: nameWidth, alignment: .leading)
            .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .tourSpot("row:\(channel.id)")

            HStack(spacing: 0) {
                stop(key.earlier ? .earlier(channel.id) : .sections(channel.id))
                ForEach(GuideCell.row(key.programmes ?? [], from: from, to: to)) { block in
                    let width = timeWidth * block.end.timeIntervalSince(block.start) / to.timeIntervalSince(from)
                    let later = block.programme.flatMap { $0.start > now ? Reminder($0, on: channel) : nil }
                    let recording = block.programme.flatMap { model.recordings.open(channel, $0.start) }
                    Button { page.choose(block, on: channel, later, now) } label: {
                        CellLabel(cell: block, known: key.programmes != nil, reminds: later.map { model.library.reminds($0.id) } ?? false, records: recording != nil)
                    }
                        .buttonStyle(CellStyle(live: block.start <= now && now < block.end, elapsed: elapsed(block, now)))
                        .focused(focus, equals: .cell(channel.id, block.start))
                        .contextMenu {
                            if later != nil || block.end <= now { Button { page.watch(channel) } label: { Label("Watch this channel", systemImage: "play") } }
                            if let recording {
                                Button { model.recordings.stop(recording.id) } label: { Label(recording.state == .running ? "Stop recording" : "Don't record", systemImage: "stop.circle") }
                            } else if let programme = block.programme, programme.end > now {
                                Button { model.recordings.record(channel, programme, model) } label: { Label("Record", systemImage: "record.circle") }
                            }
                            if let source = key.archive {
                                if let programme = block.programme, programme.isOn(at: now), CatchUp.reaches(source, programme.start) {
                                    Button { page.startOver(programme, on: channel) } label: { Label("Start over", systemImage: "backward.end") }
                                }
                                Button { model.drawer = .past(channel) } label: { Label("Past shows", systemImage: "clock.arrow.circlepath") }
                            }
                            FavouriteButton(item: channel)
                            if copies > 1 {
                                Button { model.drawer = .versions(channel) } label: { Label("Versions (\(copies))", systemImage: "square.stack.3d.up") }
                            } else if model.preferences.fold, model.library.splits.contains(channel.id) {
                                Button { Task { await model.unsplit(channel) } } label: { Label("Fold its copies again", systemImage: "square.stack.3d.up") }
                            }
                            Button { model.multiview(page.channels, at: page.channels.firstIndex(of: channel) ?? 0) } label: { Label("Multiview", systemImage: "rectangle.split.2x2") }
                            Menu {
                                if Sharpness.canMark(channel) {
                                    Button { model.toggleStretched(channel) } label: { Label(Sharpness.mark(channel), systemImage: "4k.tv") }
                                }
                                Button { model.drawer = .arrange(.live, page.groups.first { $0.id == page.groupID }, at: channel.id) } label: { Label("Move this channel", systemImage: "arrow.up.arrow.down") }
                                if !model.profile.kids { Button { model.drawer = .guide(channel) } label: { Label("Fix the guide", systemImage: "wand.and.stars") } }
                                if !model.profile.kids { Button { page.ask(.channel(channel), channel.title) } label: { Label("Rename this channel", systemImage: "pencil") } }
                                if !model.profile.kids { Button { page.hide(channel) } label: { Label("Hide this channel", systemImage: "eye.slash") } }
                            } label: { Label("Edit channel", systemImage: "pencil") }
                        }
                        .padding(.trailing, 8)
                        .frame(width: width, height: rowHeight)
                        .tourSpot(later == nil ? nil : "soon:\(channel.id)")
                }
                if key.later { stop(.later(channel.id)) }
            }
            .frame(width: timeWidth, alignment: .leading)
        }
        }

        private func stop(_ spot: Spot) -> some View {
            Button {} label: { Color.white.opacity(0.001).frame(width: 2, height: key.rowHeight) }
                .buttonStyle(StopStyle())
                .focused(focus, equals: spot)
                .accessibilityHidden(true)
        }

        private func elapsed(_ cell: GuideCell, _ now: Date) -> Double {
            min(1, max(0, now.timeIntervalSince(cell.start) / cell.end.timeIntervalSince(cell.start)))
        }
    }
}

/// What's on now is glass, with the part already shown filled in. Later programmes are plain.
private struct CellStyle: ButtonStyle {
    let live: Bool
    let elapsed: Double

    func makeBody(configuration: Configuration) -> some View { Block(configuration: configuration, live: live, elapsed: elapsed) }

    private struct Block: View {
        let configuration: Configuration
        let live: Bool
        let elapsed: Double
        @Environment(\.isFocused) private var focused

        var body: some View {
            let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
            configuration.label
                .foregroundStyle(Theme.filled(focused) ? Theme.onAccent : Color.white)
                .background {
                    if live && !Theme.filled(focused) {
                        GeometryReader { box in
                            Rectangle().fill(Color.white.opacity(0.13)).frame(width: box.size.width * elapsed)
                        }
                    }
                }
                .background(Theme.filled(focused) ? Theme.accent : Color.white.opacity(live ? 0.06 : 0.05))
                .clipShape(shape)
                .glassEffect(live && !Theme.filled(focused) ? .regular : .identity, in: shape)
                .rainbow(focused, shape)
                .zIndex(focused ? 1 : 0)
                .scaleEffect(configuration.isPressed ? 0.98 : 1)
                .shadow(color: .black.opacity(focused ? 0.45 : 0), radius: focused ? 16 : 0, y: 8)
                .animation(.easeOut(duration: 0.16), value: focused)
        }
    }
}

private struct StopStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { configuration.label }
}
