import SwiftUI

/// An actor or a studio, and what the Jellyfin server has of theirs.
struct Maker: Hashable {
    let name: String
    var studio = false
    var photo: String?
}

struct MakerPage: View {
    let maker: Maker
    @Environment(AppModel.self) private var model
    @State private var found: [Title]?

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 40) {
                HStack(spacing: 40) {
                    if let photo = maker.photo {
                        Art(url: photo, maxPixel: 540) { Color(white: 0.15) }
                            .frame(width: 200, height: 300)
                            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                    }
                    Text(maker.name).font(.system(size: 70, weight: .bold))
                }
                if let found, !found.isEmpty {
                    LazyVGrid(columns: Array(repeating: GridItem(.fixed(232), spacing: 45), count: 6), alignment: .leading, spacing: 50) {
                        ForEach(found) { PosterLink(title: $0) }
                    }
                } else {
                    // Something has to hold the highlight.
                    Button(found == nil ? "Looking…" : "Your server has nothing else here") {}.buttonStyle(RowStyle())
                        .frame(width: 800)
                }
            }
            .padding(.vertical, 90)
            .padding(.horizontal, Theme.edge)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .ignoresSafeArea()
        .background(Color.black.ignoresSafeArea())
        .task { if found == nil { found = (try? await model.jelly.works(maker.name, studio: maker.studio)) ?? [] } }
    }
}
