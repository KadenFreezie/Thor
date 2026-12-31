import SwiftUI

struct PhoneDiscoverTab: View {
    var body: some View {
        NavigationStack {
            PhoneDiscover().navigationDestination(for: Title.self) { PhoneDetail(title: $0) }
        }
    }
}

/// What is trending, your watchlists and your own lists, and a page for each genre.
struct PhoneDiscover: View {
    @Environment(PhoneModel.self) private var model
    /// Nil for the lists.
    @State private var genre: Genre?
    @State private var opened: Title?

    var body: some View {
        let rows = genre.map { model.lists.shelved["phone|\($0.rawValue)"] ?? [] } ?? model.lists.rows
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 24) {
                ScrollView(.horizontal) {
                    HStack {
                        chip("Lists", nil)
                        ForEach(Genre.allCases, id: \.self) { chip($0.name, $0) }
                    }
                    .padding(.horizontal)
                }
                .scrollIndicators(.hidden)
                ForEach(rows) { PhoneListRail(row: $0) { opened = $0 } }
            }
            .padding(.vertical)
        }
        .overlay {
            if rows.isEmpty {
                ContentUnavailableView("Nothing here yet", systemImage: "safari",
                                       description: Text("Rows from Trakt and from links you add in Settings show the titles you can play."))
            }
        }
        .navigationTitle("Discover")
        .navigationDestination(item: $opened) { PhoneDetail(title: $0) }
        .task(id: model.lists.stamp(model)) { await model.lists.keepFresh(model) }
        .task(id: genre) { if let genre { await model.lists.load(genre, .all, "phone|\(genre.rawValue)", model) } }
    }

    private func chip(_ name: String, _ one: Genre?) -> some View {
        Button(name) { genre = one }
            .buttonStyle(.glass)
            .foregroundStyle(genre == one ? model.tint : .white)
    }
}

/// One row from Trakt, Simkl or a link: on Discover and on Home.
struct PhoneListRail: View {
    let row: ListStore.Row
    /// A title that was found on the server: the page around this one opens it. Not a sheet, over which no player would come up.
    let open: (Title) -> Void
    @Environment(PhoneModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            PhoneHeading(name: row.name).padding(.horizontal)
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: 12) {
                    ForEach(row.entries) { card($0) }
                }
                .padding(.horizontal)
            }
            .scrollIndicators(.hidden)
        }
    }

    @ViewBuilder private func card(_ entry: ListStore.Entry) -> some View {
        switch entry {
        case .title(let title):
            NavigationLink(value: title) { PhonePoster(title: title) }.buttonStyle(PhonePress())
        case .listed(let one):
            Button {
                Task {
                    await model.lists.open(one, model)
                    if case .title(let found)? = model.going { open(found) }
                    model.going = nil
                }
            } label: {
                VStack(alignment: .leading, spacing: 6) {
                    Color.white.opacity(0.08)
                        .aspectRatio(2 / 3, contentMode: .fit)
                        .overlay { PhoneArt(address: one.art, symbol: "film", fill: true) }
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    Text(model.lists.seeking == one.id ? "Looking for it" : model.lists.missing.contains(one.id) ? "Not on your server" : one.name)
                        .font(.caption).lineLimit(1)
                }
                .frame(width: 112)
            }
            .buttonStyle(PhonePress())
        }
    }
}

/// Which rows there are, and links to your own.
struct PhoneLists: View {
    @Environment(PhoneModel.self) private var model
    @State private var typed = ""
    @State private var trouble: String?
    @State private var busy = false

    var body: some View {
        let own = model.tracker.isOn(.trakt, model.profile.id)
        ThorList {
            if TrackService.trakt.client != nil {
                Section("From Trakt") {
                    ForEach(TraktList.allCases.filter { !$0.isOwn || own }, id: \.self) { row($0.name, $0.key) }
                    ForEach(model.lists.mine[model.profile.id] ?? [], id: \.key) { row($0.name, $0.key) }
                }
            }
            if model.tracker.isOn(.simkl, model.profile.id) {
                Section("From Simkl") { ForEach(ListStore.simklRows, id: \.key) { row($0.name, $0.key) } }
            }
            ForEach(model.lists.links(for: model.profile.id)) { link in
                Section(link.name) {
                    ForEach(Array(link.lists.enumerated()), id: \.offset) { row($0.element.title(among: link.lists), link.key($0.element)) }
                    Button("Remove These Lists", role: .destructive) { model.lists.remove(link, for: model.profile.id) }
                }
            }
            Section {
                TextField("Link to the lists", text: $typed).keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                Button(busy ? "Looking…" : "Add") {
                    busy = true
                    trouble = nil
                    Task {
                        trouble = await model.lists.add(typed, for: model.profile.id)
                        if trouble == nil { typed = "" }
                        busy = false
                    }
                }
                .disabled(busy || typed.isEmpty)
                if let trouble { Text(trouble).foregroundStyle(.secondary) }
            } header: { Text("Add lists with a link") } footer: {
                Text("The link your list service gives you, which ends in manifest.json. What plays always comes from your own playlist or server. Thor uses Trakt but is not endorsed or certified by Trakt.")
            }
        }
        .navigationTitle("Lists")
    }

    private func row(_ name: String, _ key: String) -> some View {
        Toggle(name, isOn: Binding(get: { !model.preferences.listsOff.contains(key) }, set: { on in
            if on { model.preferences.listsOff.removeAll { $0 == key } } else { model.preferences.listsOff.append(key) }
        }))
    }
}
