import SwiftUI

struct CalendarRoute: Hashable {}

/// The next episode of the shows that are favorites or half watched, day by day.
struct CalendarPage: View {
    @Environment(AppModel.self) private var model
    @State private var found: [Coming]?

    private struct Coming: Identifiable {
        let show: Series
        let next: ReleaseCalendar.Next
        var id: Int { show.id }
    }

    private var shows: [Series] {
        var seen = Set<String>(), out: [Series] = []
        for item in model.resumePoints.map(\.item) + model.favourites {
            let id = item.kind == .series ? item.streamID : item.kind == .episode ? item.series : nil
            guard let id, seen.insert(Watched.name(item.title).title.lowercased()).inserted else { continue }
            var show = Series(id: id, title: item.title, art: item.art, source: item.source)
            show.remote = item.kind == .series ? item.remote : item.show
            out.append(show)
        }
        return Array(out.prefix(30))
    }

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 30) {
                Text("Calendar").font(.system(size: 57, weight: .bold))
                if let found {
                    if found.isEmpty {
                        // Something has to hold the highlight.
                        Button("No new episodes are announced for your shows") {}.buttonStyle(RowStyle())
                    } else if model.preferences.calendarLook == .week {
                        week(found)
                    } else {
                        days(found)
                    }
                } else {
                    Button("Looking…") {}.buttonStyle(RowStyle())
                }
            }
            .padding(.vertical, 90)
            .padding(.horizontal, Theme.edge)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .ignoresSafeArea()
        .background(Color.black.ignoresSafeArea())
        .task { await look() }
    }

    /// Seven days side by side, and what comes after them in a row underneath.
    @ViewBuilder private func week(_ all: [Coming]) -> some View {
        let calendar = Calendar.current, today = calendar.startOfDay(for: Date())
        let starts = (0...7).map { calendar.date(byAdding: .day, value: $0, to: today) ?? today }
        HStack(alignment: .top, spacing: 24) {
            ForEach(0..<7, id: \.self) { i in
                // What is dated before today stands with today.
                let shows = all.filter { (i == 0 || $0.next.date >= starts[i]) && $0.next.date < starts[i + 1] }
                VStack(alignment: .leading, spacing: 26) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(i == 0 ? "TODAY" : starts[i].formatted(.dateTime.weekday(.abbreviated)).uppercased())
                            .font(.system(size: 23, weight: .heavy)).foregroundStyle(Theme.faint)
                        Text(starts[i].formatted(.dateTime.day())).font(.system(size: 50, weight: .heavy))
                        Rectangle().fill(Color.white.opacity(i == 0 ? 1 : 0.15)).frame(height: i == 0 ? 6 : 2)
                    }
                    if shows.isEmpty { Text("Nothing new").font(.system(size: 21)).foregroundStyle(Theme.faint) }
                    ForEach(shows) { tile($0, note: $0.next.date.timeOfDay) }
                }
                .frame(maxWidth: .infinity, alignment: .topLeading)
                .focusSection()
            }
        }
        let later = all.filter { $0.next.date >= starts[7] }
        if !later.isEmpty {
            Text("Later").font(.system(size: 31, weight: .bold)).padding(.top, 20)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 24) {
                    ForEach(later) { tile($0, note: day($0.next.date)).frame(width: 228) }
                }
            }
            .scrollClipDisabled()
            .focusSection()
        }
    }

    private func tile(_ one: Coming, note: String) -> some View {
        NavigationLink(value: Title.series(one.show)) {
            VStack(alignment: .leading, spacing: 6) {
                // A poster's own shape, so that none of it is cut off.
                art(one).aspectRatio(2 / 3, contentMode: .fit)
                Text(Watched.name(one.show.title).title).font(.system(size: 23, weight: .bold)).lineLimit(2)
                Text("S\(one.next.season) E\(one.next.number) · \(note)").font(.system(size: 19, weight: .medium)).opacity(0.65).lineLimit(1)
            }
        }
        .buttonStyle(CardStyle())
    }

    private func art(_ one: Coming) -> some View {
        Art(url: one.show.art, maxPixel: 500, smart: true) { Color.white.opacity(0.08) }
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    /// The day large on the left, and its shows in a row beside it.
    private func days(_ all: [Coming]) -> some View {
        let calendar = Calendar.current
        let dates = Set(all.map { calendar.startOfDay(for: $0.next.date) }).sorted()
        return LazyVStack(alignment: .leading, spacing: 34) {
            ForEach(dates, id: \.self) { date in
                HStack(alignment: .center, spacing: 30) {
                    Text(day(date)).font(.system(size: 34, weight: .heavy)).frame(width: 260, alignment: .leading)
                    ScrollView(.horizontal, showsIndicators: false) {
                        LazyHStack(spacing: 24) {
                            ForEach(all.filter { calendar.isDate($0.next.date, inSameDayAs: date) }) { one in
                                poster(one)
                            }
                        }
                        .padding(.vertical, 8)
                    }
                    .scrollClipDisabled()
                }
                .focusSection()
            }
        }
    }

    private func poster(_ one: Coming) -> some View {
        NavigationLink(value: Title.series(one.show)) {
            HStack(spacing: 22) {
                art(one).frame(width: 140, height: 208)
                VStack(alignment: .leading, spacing: 6) {
                    Text(Watched.name(one.show.title).title).font(.system(size: 29, weight: .semibold)).lineLimit(2)
                    Text("S\(one.next.season) E\(one.next.number) · \(one.next.name)").font(.system(size: 21)).opacity(0.65).lineLimit(2)
                    Text(one.next.date.timeOfDay).font(.system(size: 25, weight: .bold)).padding(.top, 8)
                }
                .frame(width: 250, alignment: .leading)
            }
        }
        .buttonStyle(RowStyle())
    }

    private func day(_ date: Date) -> String {
        Calendar.current.isDateInToday(date) ? "Today" : Calendar.current.isDateInTomorrow(date) ? "Tomorrow"
            : date.formatted(.dateTime.weekday(.wide).month(.abbreviated).day())
    }

    private func look() async {
        guard found == nil else { return }
        let all = shows
        // All at once: one after the other takes half a minute with many shows.
        let out = await withTaskGroup(of: (Int, ReleaseCalendar.Next?).self) { group -> [Coming] in
            for (i, show) in all.enumerated() {
                guard let url = ReleaseCalendar.address(Watched.name(show.title).title) else { continue }
                group.addTask { (i, await Self.next(url)) }
            }
            var out: [Coming] = []
            for await (i, next) in group {
                if let next { out.append(Coming(show: all[i], next: next)) }
            }
            return out
        }
        guard !Task.isCancelled else { return }
        found = out.sorted { ($0.next.date, $0.show.title) < ($1.next.date, $1.show.title) }
    }

    /// TVmaze answers only so many questions in ten seconds, and says so: those are asked again.
    private nonisolated static func next(_ url: URL) async -> ReleaseCalendar.Next? {
        for _ in 0..<5 {
            guard !Task.isCancelled, let answer = try? await URLSession.shared.data(for: URLRequest(url: url, timeoutInterval: 10)) else { return nil }
            if (answer.1 as? HTTPURLResponse)?.statusCode != 429 { return ReleaseCalendar.read(answer.0) }
            try? await Task.sleep(for: .seconds(4))
        }
        return nil
    }
}
