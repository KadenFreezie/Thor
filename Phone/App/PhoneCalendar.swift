import SwiftUI

/// The next episode of the shows that are favorites or half watched, day by day. As the Apple TV's calendar.
struct PhoneCalendar: View {
    @Environment(PhoneModel.self) private var model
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
        let days = Dictionary(grouping: found ?? []) { Calendar.current.startOfDay(for: max($0.next.date, Date())) }
        ThorList {
            ForEach(days.keys.sorted(), id: \.self) { day in
                Section(name(day)) {
                    ForEach((days[day] ?? []).sorted { $0.next.date < $1.next.date }) { one in
                        NavigationLink(value: Title.series(one.show)) {
                            HStack(spacing: 12) {
                                PhoneArt(address: one.show.art, symbol: "tv", fill: true).frame(width: 46, height: 66).clipShape(RoundedRectangle(cornerRadius: 8))
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(one.show.title).font(.headline).lineLimit(1)
                                    Text("Season \(one.next.season), episode \(one.next.number) · \(one.next.name)").font(.caption).foregroundStyle(.secondary).lineLimit(2)
                                    Text(one.next.date.formatted(date: .omitted, time: .shortened)).font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
            }
        }
        .overlay {
            if found == nil {
                ShieldWait(height: 90)
            } else if found?.isEmpty == true {
                ContentUnavailableView("No new episodes are announced for your shows", systemImage: "calendar")
            }
        }
        .navigationTitle("Calendar")
        .task { await look() }
    }

    private func name(_ date: Date) -> String {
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
        found = out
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
