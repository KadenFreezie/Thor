import SwiftUI

struct LiveView: View {
    @Environment(AppModel.self) private var model
    @State private var categories: [Category] = []
    @State private var selected: String?
    @State private var channels: [Playable] = []
    @State private var shown: Playable?
    @State private var error: String?
    @State private var loading = true
    @FocusState private var focused: String?

    private static let favourites = "favourites"

    var body: some View {
        ZStack {
            AmbientBackground(art: shown?.art)
            if let error, categories.isEmpty {
                Notice(icon: "wifi.exclamationmark", title: "Live TV didn't load", message: error) { Task { await start() } }
            } else {
                HStack(alignment: .top, spacing: 36) {
                    categoryList.frame(width: 400)
                    channelList.frame(width: 640)
                    ChannelPanel(channel: shown).frame(maxWidth: .infinity)
                }
                .padding(.horizontal, 60)
            }
        }
        .task(id: model.generation) { await start() }
        .task(id: selected) { await loadChannels() }
        .task(id: focused) {
            // Wait for focus to settle so scrolling fast doesn't ask the provider about every channel.
            guard let focused, let channel = channels.first(where: { $0.id == focused }) else { return }
            try? await Task.sleep(for: .milliseconds(300))
            if !Task.isCancelled { shown = channel }
        }
    }

    private var categoryList: some View {
        ScrollView(showsIndicators: false) {
            LazyVStack(alignment: .leading, spacing: 6) {
                if model.library.favourites.contains(where: \.isLive) {
                    row(id: Self.favourites, name: "Favourites", icon: "heart.fill")
                }
                ForEach(categories) { row(id: $0.id, name: $0.name, icon: nil) }
            }
            .padding(18)
        }
        .scrollClipDisabled()
        .focusSection()
    }

    private func row(id: String, name: String, icon: String?) -> some View {
        Button { selected = id } label: {
            HStack(spacing: 14) {
                if let icon { Image(systemName: icon) }
                Text(name).lineLimit(1)
            }
            .font(.system(size: 27, weight: selected == id ? .semibold : .medium))
        }
        .buttonStyle(RowStyle(selected: selected == id))
    }

    private var channelList: some View {
        ScrollView(showsIndicators: false) {
            LazyVStack(spacing: 6) {
                if loading {
                    ProgressView().padding(80)
                } else if channels.isEmpty {
                    Text("No channels here").font(.system(size: 27)).foregroundStyle(Theme.faint).padding(80)
                }
                ForEach(Array(channels.enumerated()), id: \.element.id) { index, channel in
                    Button { model.play(channels, at: index) } label: {
                        HStack(spacing: 22) {
                            ChannelLogo(item: channel)
                            Text(channel.title).font(.system(size: 28, weight: .medium)).lineLimit(1)
                            Spacer(minLength: 0)
                            if model.library.isFavourite(channel) { Image(systemName: "heart.fill").font(.system(size: 22)) }
                        }
                    }
                    .buttonStyle(RowStyle())
                    .focused($focused, equals: channel.id)
                    .contextMenu { FavouriteButton(item: channel) }
                }
            }
            .padding(18)
        }
        .scrollClipDisabled()
        .focusSection()
    }

    private func start() async {
        error = nil
        do {
            categories = try await model.categories(.live)
            if selected == nil {
                selected = model.library.favourites.contains(where: \.isLive) ? Self.favourites : categories.first?.id
            } else {
                await loadChannels()
            }
            if categories.isEmpty { loading = false }
        } catch is CancellationError {
        } catch { self.error = error.localizedDescription }
    }

    private func loadChannels() async {
        guard let selected else { return }
        loading = true
        channels = []
        let list: [Playable]
        if selected == Self.favourites {
            list = model.library.favourites.filter(\.isLive)
        } else {
            list = (try? await model.channels(selected)) ?? []
        }
        guard !Task.isCancelled else { return }
        channels = list
        shown = list.first
        loading = false
    }
}

/// What's on now and later, on glass.
struct ChannelPanel: View {
    let channel: Playable?
    @Environment(AppModel.self) private var model
    @State private var guide: [Programme] = []

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { context in
            let now = context.date
            VStack(alignment: .leading, spacing: 24) {
                if let channel {
                    HStack(spacing: 24) {
                        ChannelLogo(item: channel, size: CGSize(width: 170, height: 106))
                        Text(channel.title).font(.system(size: 38, weight: .bold)).lineLimit(2)
                    }
                    if let on = guide.first(where: { $0.isOn(at: now) }) {
                        VStack(alignment: .leading, spacing: 14) {
                            LiveBadge()
                            Text(on.title).font(.system(size: 34, weight: .semibold)).lineLimit(2)
                            ProgressLine(value: on.progress(at: now))
                            Text("\(time(on.start)) – \(time(on.end))").font(.system(size: 23)).foregroundStyle(Theme.secondary)
                            if let summary = on.summary {
                                Text(summary).font(.system(size: 24)).foregroundStyle(Theme.secondary).lineLimit(4)
                            }
                        }
                    }
                    let later = guide.filter { $0.start > now }.prefix(5)
                    if !later.isEmpty {
                        Divider().overlay(Theme.hairline)
                        VStack(alignment: .leading, spacing: 16) {
                            ForEach(later) { p in
                                HStack(alignment: .firstTextBaseline, spacing: 20) {
                                    Text(time(p.start)).foregroundStyle(Theme.faint).frame(width: 120, alignment: .leading)
                                    Text(p.title).lineLimit(1)
                                }
                                .font(.system(size: 25, weight: .medium))
                            }
                        }
                    } else if guide.isEmpty {
                        Text("No guide for this channel").font(.system(size: 25)).foregroundStyle(Theme.faint)
                    }
                }
            }
            .padding(40)
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .glassPanel()
        }
        .task(id: channel?.id) {
            guide = []
            guard let channel else { return }
            let found = await model.guide(channel)
            if !Task.isCancelled { withAnimation(.easeOut(duration: 0.25)) { guide = found } }
        }
    }

    private func time(_ date: Date) -> String { date.formatted(date: .omitted, time: .shortened) }
}

struct LiveBadge: View {
    var body: some View {
        HStack(spacing: 9) {
            Circle().fill(Theme.accent).frame(width: 11, height: 11)
            Text("LIVE").font(.system(size: 20, weight: .heavy))
        }
        .padding(.horizontal, 15)
        .padding(.vertical, 7)
        .background(Color.white.opacity(0.12), in: Capsule())
    }
}
