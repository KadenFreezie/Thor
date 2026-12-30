import SwiftUI

/// What a Jellyfin server found for a movie or episode, to pick from. It stands where the player will be, and the player takes its place.
struct SourcesScreen: View {
    let request: PlayRequest
    @Environment(AppModel.self) private var model
    @State private var answer: JellyfinHome.Answer?
    @State private var face: JellyfinHome.Face?
    @State private var trouble: String?
    @State private var busy = true
    /// A sharpness, or who found it. Nil for everything.
    @State private var filter: String?
    /// How often the server was asked to look anew.
    @State private var looks = 0
    @FocusState private var focus: String?

    private var item: Playable { request.queue[request.index] }
    private var sources: [JellyfinSource] { answer?.sources ?? [] }
    private var shown: [JellyfinSource] {
        guard let filter else { return sources }
        return sources.filter { $0.sharpness == filter || $0.finder == filter }
    }

    var body: some View {
        ZStack {
            AmbientBackground(art: item.art)
            HStack(alignment: .top, spacing: 60) {
                list.frame(maxWidth: .infinity, alignment: .topLeading)
                side.frame(width: 600).padding(.top, 86)
            }
            .padding(.horizontal, Theme.edge)
            .padding(.top, 70)
            .ignoresSafeArea()
        }
        .onExitCommand { model.leave(nil) }
        .task { face = await model.jelly.face(item) }
        .task(id: looks) { await look(again: looks > 0) }
        .task { if answer == nil { await highlight("wait") } }
        // The player may have kept the Apple TV awake until now.
        .onAppear { UIApplication.shared.isIdleTimerDisabled = model.recordings.isBusy }
    }

    // MARK: The list

    private var list: some View {
        ScrollViewReader { scroll in
            VStack(alignment: .leading, spacing: 14) {
                Text("Choose a source").font(.system(size: 48, weight: .bold)).frame(height: 72)
                if filters.count > 1 { chips }
                ScrollView(showsIndicators: false) {
                    LazyVStack(alignment: .leading, spacing: 16) {
                        if answer == nil, trouble == nil { waiting }
                        ForEach(shown) { one in
                            Button { play(one) } label: { SourceRow(source: one, picked: one.id == model.jelly.picked(item)) }
                                .buttonStyle(RowStyle(selected: true))
                                .focused($focus, equals: one.id)
                                .id(one.id)
                        }
                        if let trouble, sources.isEmpty { words(trouble) } else if answer != nil, sources.isEmpty { words("Your Jellyfin server has nothing to play for this title.") }
                        ForEach(Array((answer?.notes ?? []).enumerated()), id: \.offset) { words($0.element) }
                    }
                    // Room for the highlight, which is a little bigger than the row.
                    .padding(.horizontal, 30)
                    .padding(.top, 18)
                    .padding(.bottom, 80)
                }
                .padding(.horizontal, -30)
                .focusSection()
            }
            .environment(\.rowRadius, 24)
            .onChange(of: answer?.at) { old, _ in
                // Looking again leaves the highlight where it is.
                guard old == nil else { return }
                let first = model.jelly.expected(item, in: sources)?.id
                Task {
                    // Far down the list a row isn't there before the list has gone to it.
                    if let first { scroll.scrollTo(first, anchor: .center) }
                    await highlight(first ?? "again")
                }
            }
        }
    }

    /// Something has to have the highlight meanwhile.
    private var waiting: some View {
        VStack(spacing: 60) {
            Button {} label: {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Looking for sources").font(.system(size: 28, weight: .semibold))
                    Text("This can take a moment").font(.system(size: 22, weight: .medium)).opacity(0.65)
                }
            }
            .buttonStyle(RowStyle(selected: true))
            .focused($focus, equals: "wait")
            ShieldWait().frame(maxWidth: .infinity)
        }
    }

    private var filters: [String] {
        var seen = Set<String>()
        let sharp: [String] = ["4K", "1080p", "720p"].filter { one in sources.contains { $0.sharpness == one } }
        let finders: [String] = sources.compactMap(\.finder).filter { seen.insert($0).inserted }
        // One alone would only repeat what All shows.
        return (sharp.count > 1 ? sharp : []) + (finders.count > 1 ? finders : [])
    }

    private var chips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 18) {
                Button("All") { filter = nil }.buttonStyle(PillStyle(primary: filter == nil))
                ForEach(filters, id: \.self) { one in
                    Button(one) { filter = one }.buttonStyle(PillStyle(primary: filter == one))
                }
            }
            .padding(.horizontal, 30)
            .padding(.vertical, 14)
        }
        .padding(.horizontal, -30)
        .focusSection()
    }

    private func words(_ text: String) -> some View {
        Text(text).font(.system(size: 24)).foregroundStyle(Theme.secondary).fixedSize(horizontal: false, vertical: true).padding(.horizontal, 22).padding(.vertical, 6)
    }

    // MARK: Beside it

    private var place: String? {
        guard item.kind == .episode else { return (face?.year ?? item.year).map(String.init) }
        guard let place = Watched.place(item.subtitle) else { return item.title }
        return "\(item.title) · Season \(place.season), Episode \(place.number)"
    }

    private var side: some View {
        VStack(alignment: .leading, spacing: 26) {
            Art(url: face?.art ?? item.art, maxPixel: 1200) { Color(white: 0.12) }
                .frame(width: 600, height: 338)
                .cardFrame()
            VStack(alignment: .leading, spacing: 8) {
                Text(face?.name ?? (item.kind == .episode ? "" : item.title)).font(.system(size: 36, weight: .bold)).lineLimit(2)
                if let place { Text(place).font(.system(size: 24, weight: .medium)).foregroundStyle(Theme.secondary).lineLimit(2) }
                if let start = request.startAt, start > 0 {
                    Text("Goes on at \(Clock.text(start))").font(.system(size: 24, weight: .medium)).foregroundStyle(Theme.secondary)
                }
            }
            if !sources.isEmpty {
                Text(shown.count == 1 ? "1 source" : "\(shown.count) sources").font(.system(size: 24, weight: .medium)).monospacedDigit().foregroundStyle(Theme.faint)
            }
            Button { if !busy { looks += 1 } } label: { Label(busy ? "Looking" : "Look again", systemImage: "arrow.clockwise") }
                .buttonStyle(PillStyle())
                .focused($focus, equals: "again")
            if let trouble, !sources.isEmpty { Text(trouble).font(.system(size: 22)).foregroundStyle(Theme.secondary) }
        }
        .focusSection()
    }

    // MARK: What it does

    private func look(again: Bool) async {
        busy = true
        do {
            let found = try await model.jelly.versions(of: item, again: again)
            guard !Task.isCancelled else { return }
            trouble = nil
            answer = found
            if let filter, !filters.contains(filter) { self.filter = nil }
        } catch {
            guard !Task.isCancelled else { return }
            trouble = error is CancellationError ? JellyfinError.unreachable.localizedDescription : error.localizedDescription
            if sources.isEmpty { Task { await highlight("again") } }
        }
        busy = false
    }

    private func play(_ source: JellyfinSource) {
        model.jelly.pick(source, of: item)
        model.playing = PlayRequest(queue: request.queue, index: request.index, startAt: request.startAt, picked: true)
    }

    /// Nothing can take the highlight before it is on screen.
    private func highlight(_ row: String) async {
        for (i, wait) in [60, 200, 300, 300].enumerated() {
            try? await Task.sleep(for: .milliseconds(wait))
            if Task.isCancelled || focus == row { return }
            // The answer came while this was still trying.
            if row == "wait", answer != nil || trouble != nil { return }
            // Somebody has moved on by themselves.
            if i > 1, let focus, focus != "wait" { return }
            focus = row
        }
    }
}

/// One source: its name, and what the server wrote about it.
private struct SourceRow: View {
    let source: JellyfinSource
    let picked: Bool

    var body: some View {
        HStack(alignment: .top, spacing: 20) {
            VStack(alignment: .leading, spacing: 6) {
                Text(source.name).font(.system(size: 28, weight: .semibold)).lineLimit(2)
                if let about = source.about ?? (source.facts.isEmpty ? nil : source.facts), !about.isEmpty {
                    Text(about).font(.system(size: 22, weight: .medium)).opacity(0.75).lineLimit(9).lineSpacing(3)
                }
            }
            .multilineTextAlignment(.leading)
            Spacer(minLength: 0)
            if picked { Image(systemName: "checkmark").font(.system(size: 26, weight: .bold)).accessibilityLabel("Picked last") }
        }
        .padding(.vertical, 5)
    }
}
