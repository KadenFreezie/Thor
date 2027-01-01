import SwiftUI

/// One of those rows.
struct ListRail: View {
    let row: ListStore.Row

    var body: some View {
        Rail(title: row.name) {
            ForEach(row.entries) { ListCard(entry: $0) }
        }
    }
}

/// One poster in such a row.
struct ListCard: View {
    let entry: ListStore.Entry
    @Environment(AppModel.self) private var model

    var body: some View {
        switch entry {
        case .title(let title): PosterLink(title: title)
        case .listed(let one):
            Button { Task { await model.lists.open(one, model) } } label: {
                PosterCard(title: name(one), art: one.art, width: 232)
                    .modifier(Lights(title: nil, poster: one.art))
            }
            .buttonStyle(CardStyle())
            .passing()
        }
    }

    private func name(_ one: ListedTitle) -> String {
        if model.lists.seeking == one.id { return "Looking for it" }
        return model.lists.missing.contains(one.id) ? "Not on your server" : one.name
    }
}

/// Settings > Movies and TV > Lists.
struct ListRows: View {
    @Environment(AppModel.self) private var model
    @State private var typed = ""
    @State private var trouble: String?
    @State private var busy = false

    var body: some View {
        let own = model.tracker.isOn(.trakt, model.profile.id), links = model.lists.links(for: model.profile.id)
        if TrackService.trakt.client != nil {
            PanelHeading(text: "From Trakt")
            ForEach(TraktList.allCases.filter { $0.isOwn ? own : model.jellyfin?.catalogs != true }, id: \.self) { row($0.name, $0.key) }
            if own { ForEach(model.lists.mine[model.profile.id] ?? [], id: \.key) { row($0.name, $0.key) } }
            words("They update by themselves\(own ? "" : ". Connect Trakt in Settings > Connections to see your watchlist and your own lists too"). Thor uses Trakt but is not endorsed or certified by Trakt.")
        }
        if model.tracker.isOn(.simkl, model.profile.id) {
            PanelHeading(text: "From Simkl")
            ForEach(ListStore.simklRows, id: \.key) { row($0.name, $0.key) }
        }
        ForEach(links) { link in
            PanelHeading(text: link.name)
            ForEach(link.lists, id: \.idInLink) { list in row(list.title(among: link.lists), link.key(list)) }
            PanelRow(title: "Remove these lists", icon: "trash") { model.rearrange(); model.lists.remove(link, for: model.profile.id) }
        }
        PanelHeading(text: "Add lists with a link")
        HStack(spacing: 34) {
            PhoneCode(size: 210, page: "lists")
            Text("Scan this to paste the link from your phone. Use the same Wi-Fi.")
                .font(.system(size: 24)).foregroundStyle(Theme.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 14)
        TextField("Link to the lists", text: $typed)
            .keyboardType(.URL)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .fieldBase("Link to the lists", typed)
            .onSubmit(add)
        PanelRow(title: "Add", note: "The link your list service gives you, which ends in manifest.json", value: busy ? "Looking" : nil, icon: "plus", action: add)
        if let trouble { words(trouble) }
        words("Thor reads only the lists there. What plays always comes from your own playlist or server, so titles you don't have are left out.")
    }

    private func row(_ name: String, _ key: String) -> some View {
        let off = model.preferences.listsOff.contains(key)
        return PanelRow(title: name, value: off ? "Off" : "On") {
            model.setPreferences { if off { $0.listsOff.removeAll { $0 == key } } else { $0.listsOff.append(key) } }
        }
    }

    private func words(_ text: String) -> some View {
        Text(text).font(.system(size: 24)).foregroundStyle(Theme.faint).fixedSize(horizontal: false, vertical: true).padding(.horizontal, 34).padding(.top, 10)
    }

    private func add() {
        guard !busy, !typed.isEmpty else { return }
        busy = true
        trouble = nil
        Task {
            trouble = await model.lists.add(typed, for: model.profile.id)
            if trouble == nil { typed = "" }
            busy = false
        }
    }
}

private extension ListHead {
    var idInLink: String { type + "|" + id }
}
