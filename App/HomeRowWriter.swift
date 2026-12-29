import SwiftUI
import TVServices

/// Prepares the channels and games shown above the apps on the home screen.
@MainActor
enum HomeRowWriter {
    private static var written: HomeRow?
    private static let size = CGSize(width: 480, height: 270)

    static func update(_ model: AppModel, _ sports: SportsModel) async {
        guard !Demo.isOn else { return }
        guard model.preferences.homeRow, model.account != nil else {
            if written != HomeRow() { model.homeRowWay = HomeRowStore.save(HomeRow(), pictures: [:]) ?? ""; model.homeRowCount = 0; written = HomeRow(); announce() }
            return
        }
        let starred = model.library.favourites.filter(\.isLive)
        let channels = (starred.isEmpty ? model.library.recentChannels : starred).prefix(10)
        let games = sports.choices.isEmpty || sports.samples ? [] : sports.ahead.filter { $0.sides.count == 2 }.prefix(8).map { $0 }

        var row = HomeRow()
        if !games.isEmpty {
            row.sections.append(.init(title: "Your games", items: games.map {
                .init(id: "game|\($0.id)", title: title($0), link: link("game", $0.id), until: $0.end.addingTimeInterval(3600))
            }))
        }
        if !channels.isEmpty {
            row.sections.append(.init(title: starred.isEmpty ? "Recent channels" : "Favorite channels", items: channels.map {
                .init(id: $0.id, title: $0.title, link: link("channel", $0.id), until: nil)
            }))
        }
        guard row != written else { return }

        // Names first: logos can take a while, and the viewer may be gone by then.
        var pictures: [String: Data] = [:]
        for channel in channels { pictures[channel.id] = plain(channel.title) }
        for game in games { pictures["game|\(game.id)"] = plain(game.sides.map(\.team.short).joined(separator: " at ")) }
        model.homeRowWay = HomeRowStore.save(row, pictures: pictures) ?? ""
        model.homeRowCount = row.count
        testLog("Home screen row: \(row.count) cards, ways to the home screen: \(model.homeRowWay ?? "")")
        written = row
        announce()

        // Then all logos at once. One that doesn't answer holds up nobody else.
        await withTaskGroup(of: (String, Data).self) { group in
            for channel in channels { group.addTask { (channel.id, await card(channel)) } }
            for game in games { group.addTask { ("game|\(game.id)", await card(game)) } }
            for await (id, picture) in group { pictures[id] = picture }
        }
        guard !Task.isCancelled else { written = nil; return }
        _ = HomeRowStore.save(row, pictures: pictures)
        announce()
    }

    private static func announce() { TVTopShelfContentProvider.topShelfContentDidChange() }

    private static func link(_ kind: String, _ id: String) -> String { "thortv://\(kind)?id=\(XtreamClient.escape(id))" }

    private static func title(_ game: Game) -> String {
        let teams = game.sides.map(\.team.short).joined(separator: " at ")
        let calendar = Calendar.current
        let day = calendar.isDateInToday(game.start) ? "" : game.start.formatted(.dateTime.weekday(.abbreviated)) + " "
        return "\(teams), \(day)\(game.start.formatted(date: .omitted, time: .shortened))"
    }

    // MARK: Cards

    private static func plain(_ text: String) -> Data { draw([Color(white: 0.2), Color(white: 0.1)]) { write(text, in: $0) } }

    private static func card(_ channel: Playable) async -> Data {
        var colour = Color(white: 0.16), logo: UIImage?
        if let art = channel.art {
            logo = await ArtLoader.shared.load(art, 320)
            colour = await ArtLoader.shared.tone(art)
        }
        return draw([colour, colour]) { area in
            if let logo { place(logo, in: area.insetBy(dx: 110, dy: 65)) } else { write(channel.title, in: area) }
        }
    }

    private static func card(_ game: Game) -> Data {
        draw([Color(white: 0.13), Color(white: 0.07)]) { area in
            for (i, side) in game.sides.enumerated() {
                let line = CGRect(x: (CGFloat(i) + 0.5) * area.width / 2 - 45, y: 172, width: 90, height: 8)
                UIColor(Optional(side.team).line).setFill()
                UIBezierPath(roundedRect: line, cornerRadius: 4).fill()
                write(side.team.short, in: CGRect(x: CGFloat(i) * area.width / 2, y: 0, width: area.width / 2, height: area.height))
            }
        }
    }

    private static func draw(_ colours: [Color], _ content: (CGRect) -> Void) -> Data {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: size, format: format).jpegData(withCompressionQuality: 0.78) { context in
            let fills = colours.map { UIColor($0).cgColor } as CFArray
            if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: fills, locations: nil) {
                context.cgContext.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: size.width, y: size.height), options: [])
            }
            content(CGRect(origin: .zero, size: size))
        }
    }

    private static func place(_ image: UIImage, in area: CGRect) {
        guard image.size.width > 0, image.size.height > 0 else { return }
        let k = min(area.width / image.size.width, area.height / image.size.height)
        let w = image.size.width * k, h = image.size.height * k
        image.draw(in: CGRect(x: area.midX - w / 2, y: area.midY - h / 2, width: w, height: h))
    }

    private static func write(_ text: String, in area: CGRect) {
        let style = NSMutableParagraphStyle()
        style.alignment = .center
        style.lineBreakMode = .byTruncatingTail
        (text as NSString).draw(in: area.insetBy(dx: 24, dy: 112), withAttributes: [
            .font: UIFont.systemFont(ofSize: 34, weight: .bold), .foregroundColor: UIColor.white, .paragraphStyle: style,
        ])
    }
}
