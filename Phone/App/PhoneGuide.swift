import SwiftUI

/// How far the guide is scrolled sideways, so the channels can stay at the left.
@Observable private final class GuideScroll { var x: CGFloat = 0 }

private struct Stuck: ViewModifier {
    let scroll: GuideScroll
    func body(content: Content) -> some View { content.offset(x: scroll.x) }
}

private enum GuideSize {
    static let minute: CGFloat = 5
    static let row: CGFloat = 66
    static let hours = 12
    static var width: CGFloat { CGFloat(hours * 60) * minute }
}

/// The guide as on the Apple TV: channels down the side, time across the top.
struct PhoneGuide: View {
    let list: [Playable]
    @Environment(\.horizontalSizeClass) private var size
    @State private var scroll = GuideScroll()
    @State private var schedule: Playable?
    @Environment(PhoneModel.self) private var model

    var body: some View {
        let side: CGFloat = size == .regular ? 220 : 82
        TimelineView(.periodic(from: .now, by: 60)) { clock in
            // From the last half hour.
            let origin = Date(timeIntervalSinceReferenceDate: (clock.date.timeIntervalSinceReferenceDate / 1800).rounded(.down) * 1800)
            ScrollView([.horizontal, .vertical]) {
                LazyVStack(alignment: .leading, spacing: 4, pinnedViews: .sectionHeaders) {
                    Section {
                        ForEach(list) { channel in
                            PhoneGuideRow(channel: channel, list: list, origin: origin, now: clock.date, side: side, scroll: scroll) { schedule = channel }
                        }
                    } header: { times(origin, side) }
                }
                .frame(width: side + GuideSize.width, alignment: .leading)
            }
            .defaultScrollAnchor(.topLeading)
            .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.x + $0.contentInsets.leading } action: { _, x in scroll.x = max(0, x) }
        }
        .sheet(item: $schedule) { PhoneSchedule(channel: $0).environment(model).presentationDetents([.medium, .large]) }
    }

    private func times(_ origin: Date, _ side: CGFloat) -> some View {
        HStack(spacing: 0) {
            Color.black.frame(width: side, height: 26).modifier(Stuck(scroll: scroll)).zIndex(1)
            ForEach(0..<GuideSize.hours * 2, id: \.self) { half in
                Text(origin.addingTimeInterval(Double(half) * 1800).formatted(date: .omitted, time: .shortened))
                    .font(.caption.bold()).foregroundStyle(.secondary)
                    .frame(width: 30 * GuideSize.minute, height: 26, alignment: .leading)
            }
        }
        .background(.black)
    }
}

private struct PhoneGuideRow: View {
    let channel: Playable
    let list: [Playable]
    let origin: Date
    let now: Date
    let side: CGFloat
    let scroll: GuideScroll
    let schedule: () -> Void
    @Environment(PhoneModel.self) private var model

    var body: some View {
        let end = origin.addingTimeInterval(Double(GuideSize.hours) * 3600)
        let on = model.guide(channel, count: 60).filter { $0.start < end }
        HStack(spacing: 0) {
            name.modifier(Stuck(scroll: scroll)).zIndex(1)
            ZStack(alignment: .topLeading) {
                if on.isEmpty {
                    block(model.guideAnswered(channel) ? "No guide" : "Loading…", nil, from: origin, to: end, now: true) { model.play(channel, in: list) }
                }
                ForEach(on) { programme in
                    let playing = programme.start <= now && programme.end > now
                    block(programme.title, programme, from: max(origin, programme.start), to: min(end, programme.end), now: playing) {
                        if playing { model.play(channel, in: list) } else { schedule() }
                    }
                }
                Rectangle().fill(model.tint)
                    .frame(width: 2, height: GuideSize.row)
                    .offset(x: CGFloat(now.timeIntervalSince(origin) / 60) * GuideSize.minute)
                    .allowsHitTesting(false)
            }
            .frame(width: GuideSize.width, height: GuideSize.row, alignment: .topLeading)
        }
        .task { await model.askGuide(channel) }
    }

    private var name: some View {
        Button { model.play(channel, in: list) } label: {
            HStack(spacing: 10) {
                PhoneArt(address: channel.art)
                    .padding(5)
                    .frame(width: 66, height: 48)
                    .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
                if side > 100 { Text(channel.title).font(.subheadline.bold()).lineLimit(2).multilineTextAlignment(.leading) }
                Spacer(minLength: 0)
            }
            .padding(.leading, 8)
            .frame(width: side, height: GuideSize.row)
            .background(.black)
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button("Schedule", systemImage: "calendar", action: schedule)
            RecordButton(channel: channel)
            Button("Watch Several", systemImage: "rectangle.split.2x2") { model.multi = PhoneWatching(item: channel, list: list) }
            Button("Favorite", systemImage: model.library.isFavourite(channel) ? "heart.fill" : "heart") { model.library.toggleFavourite(channel) }
        }
        .accessibilityLabel(channel.title)
    }

    private func block(_ title: String, _ programme: Programme?, from: Date, to: Date, now playing: Bool, action: @escaping () -> Void) -> some View {
        let x = CGFloat(from.timeIntervalSince(origin) / 60) * GuideSize.minute
        let width = max(0, CGFloat(to.timeIntervalSince(from) / 60) * GuideSize.minute - 4)
        return Button(action: action) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 4) {
                    if let programme, model.library.reminds(Reminder(programme, on: channel).id) { Image(systemName: "bell.fill").font(.caption) }
                    Text(title).font(.subheadline.bold()).lineLimit(1)
                }
                if let programme {
                    Text(programme.start.formatted(date: .omitted, time: .shortened)).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            .padding(.horizontal, 8)
            .frame(width: width, height: GuideSize.row, alignment: .leading)
            .background(playing && programme != nil ? model.tint.opacity(0.3) : .white.opacity(0.08))
            .clipShape(RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain)
        .offset(x: x)
    }
}
