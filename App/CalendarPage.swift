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
            VStack(alignment: .leading, spacing: 14) {
                Text("Calendar").font(.system(size: 57, weight: .bold))
                if let found {
                    if found.isEmpty {
                        // Something has to hold the highlight.
                        Button("No new episodes are announced for your shows") {}.buttonStyle(RowStyle())
                    }
                    ForEach(found.indices, id: \.self) { i in
                        let one = found[i]
                        if i == 0 || !Calendar.current.isDate(one.next.date, inSameDayAs: found[i - 1].next.date) {
                            Text(day(one.next.date)).font(.system(size: 25, weight: .heavy)).foregroundStyle(Theme.faint).padding(.top, 20)
                        }
                        NavigationLink(value: Title.series(one.show)) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(Watched.name(one.show.title).title).font(.system(size: 29, weight: .semibold))
                                Text("Season \(one.next.season), episode \(one.next.number) · \(one.next.name) · \(one.next.date.timeOfDay)")
                                    .font(.system(size: 22)).opacity(0.65)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .buttonStyle(RowStyle())
                    }
                } else {
                    Button("Looking…") {}.buttonStyle(RowStyle())
                }
            }
            .frame(width: 1100, alignment: .leading)
            .padding(.vertical, 90)
            .padding(.horizontal, Theme.edge)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .ignoresSafeArea()
        .background(Color.black.ignoresSafeArea())
        .task { await look() }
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
