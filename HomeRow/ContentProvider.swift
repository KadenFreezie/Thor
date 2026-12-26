import Foundation
import TVServices

/// Your channels and games above the apps, while Thor is highlighted on the home screen.
@objc(ContentProvider)
final class ContentProvider: TVTopShelfContentProvider {
    override func loadTopShelfContent(completionHandler: @escaping (TVTopShelfContent?) -> Void) {
        let saved = HomeRowStore.load()
        let row = saved?.current(at: Date()) ?? HomeRow()
        guard !row.sections.isEmpty else {
            HomeRowStore.report(saved == nil ? "found nothing from the app" : "had nothing to show")
            // One card of our own, so an empty row says why.
            let hint = card(id: "hint", title: "Open Thor and add favorite channels", link: "thortv://home", picture: nil)
            completionHandler(content([collection("Thor", [hint])]))
            return
        }
        var pictures = 0
        let sections = row.sections.map { section in
            collection(section.title, section.items.map { item in
                let picture = HomeRowStore.picture(item)
                if picture != nil { pictures += 1 }
                return card(id: item.id, title: item.title, link: item.link, picture: picture)
            })
        }
        HomeRowStore.report("showed \(row.count) cards, \(pictures) with pictures")
        completionHandler(content(sections))
    }

    private func card(id: String, title: String, link: String, picture: URL?) -> TVTopShelfSectionedItem {
        let card = TVTopShelfSectionedItem(identifier: id)
        card.title = title
        card.imageShape = .hdtv
        if let url = URL(string: link) {
            card.displayAction = TVTopShelfAction(url: url)
            card.playAction = TVTopShelfAction(url: url)
        }
        let image = picture ?? Bundle.main.url(forResource: "card", withExtension: "jpg")
        card.setImageURL(image, for: .screenScale1x)
        card.setImageURL(image, for: .screenScale2x)
        return card
    }

    private func collection(_ title: String, _ items: [TVTopShelfSectionedItem]) -> TVTopShelfItemCollection<TVTopShelfSectionedItem> {
        let collection = TVTopShelfItemCollection(items: items)
        collection.title = title
        return collection
    }

    private func content(_ sections: [TVTopShelfItemCollection<TVTopShelfSectionedItem>]) -> TVTopShelfContent { TVTopShelfSectionedContent(sections: sections) }
}
