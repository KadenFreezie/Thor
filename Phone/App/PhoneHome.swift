import SwiftUI

/// Home in the Apple TV's order. Its top is films, never live TV.
struct PhoneHome: View {
    let signOut: () -> Void
    @Environment(PhoneModel.self) private var model

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 26) {
                    if !model.newest.isEmpty { hero }
                    if !model.library.resume.isEmpty {
                        row("Continue watching", model.library.resume.map(\.item)) { item in
                            model.library.resume.first { $0.id == item.id }?.fraction
                        }
                    }
                    let starred = model.library.favourites.filter(\.isLive)
                    if !starred.isEmpty { row("Favorite channels", starred) }
                    let recent = model.library.recentChannels.filter { !model.library.isFavourite($0) }
                    if !recent.isEmpty { row("Recent channels", recent) }
                    if starred.isEmpty, recent.isEmpty, !model.channels.isEmpty { row("Live TV", Array(model.channels.prefix(20))) }
                }
                .padding(.vertical)
            }
            .overlay {
                if let problem = model.problem {
                    ContentUnavailableView { Label(problem, systemImage: "wifi.slash") } actions: {
                        Button("Try Again") { Task { await model.load() } }
                    }
                } else if !model.loaded {
                    ProgressView()
                }
            }
            .navigationTitle("Thor")
            .toolbar {
                Menu {
                    Text(model.account.name)
                    Button("Sign Out", systemImage: "rectangle.portrait.and.arrow.right", action: signOut)
                } label: { Image(systemName: "person.crop.circle") }
            }
        }
    }

    private var hero: some View {
        TabView {
            ForEach(model.newest) { film in
                Button { model.play(film) } label: {
                    ZStack(alignment: .bottomLeading) {
                        // Over a plain colour, so that a wide picture doesn't widen the card.
                        Color.white.opacity(0.08)
                            .overlay { PhoneArt(address: film.art, symbol: "film", fill: true) }
                            .clipped()
                        LinearGradient(colors: [.clear, .black.opacity(0.9)], startPoint: .center, endPoint: .bottom)
                        VStack(alignment: .leading, spacing: 8) {
                            Text(film.title).font(.title2.bold()).lineLimit(2)
                            Label("Play", systemImage: "play.fill").font(.headline).foregroundStyle(.black)
                                .padding(.horizontal, 22).padding(.vertical, 10).background(.white, in: Capsule())
                        }
                        .padding(18).padding(.bottom, 22)
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 26))
                    .padding(.horizontal)
                }
                .buttonStyle(.plain)
            }
        }
        .tabViewStyle(.page)
        .frame(height: 430)
    }

    private func row(_ name: String, _ items: [Playable], part: ((Playable) -> Double?)? = nil) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(name).font(.title3.bold()).padding(.horizontal)
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: 12) {
                    ForEach(items) { item in
                        Button { model.play(item, in: item.isLive ? items : []) } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                PhoneArt(address: item.art, symbol: item.isLive ? "tv" : "film", fill: !item.isLive)
                                    .frame(width: 150, height: 86)
                                    .background(.white.opacity(0.08))
                                    .clipShape(RoundedRectangle(cornerRadius: 14))
                                if let done = part?(item) { PhoneBar(part: done) }
                                Text(item.title).font(.caption).lineLimit(1)
                            }
                            .frame(width: 150)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal)
            }
            .scrollIndicators(.hidden)
        }
    }
}
