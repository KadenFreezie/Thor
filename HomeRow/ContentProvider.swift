import Foundation
import TVServices

/// Your channels and games above the apps, while Thor is highlighted on the home screen.
final class ContentProvider: TVTopShelfContentProvider {
    override func loadTopShelfContent(completionHandler: @escaping (TVTopShelfContent?) -> Void) {
        guard let row = HomeRowStore.load()?.current(at: Date()), !row.sections.isEmpty else {
            completionHandler(nil) // Shows the app's own banner instead.
            return
        }
        let folder = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
        let sections = row.sections.map { section -> TVTopShelfItemCollection<TVTopShelfSectionedItem> in
            let items = section.items.enumerated().map { i, item -> TVTopShelfSectionedItem in
                let card = TVTopShelfSectionedItem(identifier: item.id)
                card.title = item.title
                card.imageShape = .hdtv
                if let url = URL(string: item.link) {
                    card.displayAction = TVTopShelfAction(url: url)
                    card.playAction = TVTopShelfAction(url: url)
                }
                if let picture = HomeRowStore.picture(item.id), let folder {
                    let file = folder.appendingPathComponent("card-\(section.title.count)-\(i)-\(picture.count).jpg")
                    try? picture.write(to: file)
                    card.setImageURL(file, for: .screenScale1x)
                    card.setImageURL(file, for: .screenScale2x)
                }
                return card
            }
            let collection = TVTopShelfItemCollection(items: items)
            collection.title = section.title
            return collection
        }
        completionHandler(TVTopShelfSectionedContent(sections: sections))
    }
}
