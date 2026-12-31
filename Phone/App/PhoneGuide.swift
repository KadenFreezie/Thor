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
            // The times stand above the channels rather than over them, so nothing shows between the two.
            VStack(spacing: 6) {
                PhoneGuideTimes(origin: origin, now: clock.date, side: side, scroll: scroll)
                ScrollView([.horizontal, .vertical]) {
                    LazyVStack(alignment: .leading, spacing: 4) {
                        ForEach(list) { channel in
                            PhoneGuideRow(channel: channel, list: list, origin: origin, now: clock.date, side: side, scroll: scroll) { schedule = channel }
                        }
                    }
                    .frame(width: side + GuideSize.width, alignment: .leading)
                }
                .defaultScrollAnchor(.topLeading)
                .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.x + $0.contentInsets.leading } action: { _, x in scroll.x = max(0, x) }
                // Cut off at the top only: it still runs on under the tab bar.
                .mask { Rectangle().padding(.bottom, -200) }
            }
        }
        .sheet(item: $schedule) { PhoneSchedule(channel: $0).environment(model).presentationDetents([.medium, .large]) }
    }
}

/// The bar of times, as the Apple TV's: a panel with the day above the channels and full hours in bold.
private struct PhoneGuideTimes: View {
    let origin: Date
    let now: Date
    let side: CGFloat
    let scroll: GuideScroll
    @Environment(PhoneModel.self) private var model

    var body: some View {
        // The day at the left edge, which scrolling can carry past midnight.
        let left = origin.addingTimeInterval(Double(scroll.x / GuideSize.minute) * 60)
        let ahead = CGFloat(now.timeIntervalSince(origin) / 60) * GuideSize.minute
        // The middle of the time now, never so far left that half of it is cut off.
        let marker = max(40, ahead)
        HStack(spacing: 0) {
            Text(Calendar.current.isDateInToday(left) ? "Today" : left.formatted(.dateTime.weekday(.abbreviated)))
                .font(.caption.bold())
                .frame(width: side - 8)
            ZStack(alignment: .leading) {
                Color.clear
                ForEach(0..<GuideSize.hours * 2, id: \.self) { half in
                    let tick = origin.addingTimeInterval(Double(half) * 1800)
                    let hour = Calendar.current.component(.minute, from: tick) == 0
                    Text(tick.timeOfDay)
                        .font(.caption.weight(hour ? .heavy : .semibold))
                        .foregroundStyle(hour ? Color.white : .secondary)
                        .fixedSize()
                        // Makes way for the time now.
                        .opacity((-90...40).contains(CGFloat(half) * 30 * GuideSize.minute - marker) ? 0 : 1)
                        .offset(x: CGFloat(half) * 30 * GuideSize.minute + 8 - scroll.x)
                }
                Text(now.timeOfDay)
                    .font(.caption2.weight(.heavy)).foregroundStyle(model.onTint)
                    .padding(.horizontal, 6).padding(.vertical, 3)
                    .background(model.tint, in: PhoneShape.badge)
                    .frame(width: 80)
                    .offset(x: marker - 40 - scroll.x)
            }
            .clipped()
        }
        .frame(height: 40)
        .background(.white.opacity(0.1), in: PhoneShape.card)
        .padding(.horizontal, 8)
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

    private var height: CGFloat { model.preferences.compactGuide ? 50 : GuideSize.row }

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
                    .frame(width: 2, height: height)
                    .offset(x: CGFloat(now.timeIntervalSince(origin) / 60) * GuideSize.minute)
                    .allowsHitTesting(false)
            }
            .frame(width: GuideSize.width, height: height, alignment: .topLeading)
        }
        .task { await model.askGuide(channel) }
    }

    private var name: some View {
        Button { model.play(channel, in: list) } label: {
            HStack(spacing: 10) {
                PhoneArt(address: channel.art)
                    .padding(5)
                    .frame(width: 66, height: height - 18)
                    .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
                if side > 100 { Text(channel.title).font(.subheadline.bold()).lineLimit(model.preferences.compactGuide ? 1 : 2).multilineTextAlignment(.leading) }
                Spacer(minLength: 0)
            }
            .padding(.leading, 8)
            .frame(width: side, height: height)
            .background(.black)
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button("Schedule", systemImage: "calendar", action: schedule)
            Button("Watch Several", systemImage: "rectangle.split.2x2") { model.multi = PhoneWatching(item: channel, list: list) }
            Button("Favorite", systemImage: model.isFavourite(channel) ? "heart.fill" : "heart") { model.toggleFavourite(channel) }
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
                    Text(programme.start.timeOfDay).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            .padding(.horizontal, 8)
            .frame(width: width, height: height, alignment: .leading)
            .background(.white.opacity(playing && programme != nil ? 0.18 : 0.08))
            .clipShape(RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain)
        .offset(x: x)
    }
}
