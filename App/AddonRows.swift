import SwiftUI

/// Settings > Connections > Add-ons.
struct AddonRows: View {
    /// Opens the page with the code.
    let add: () -> Void
    /// Puts a row's choices over the page.
    let ask: (Asking) -> Void
    let row: FocusState<String?>.Binding
    @Environment(AppModel.self) private var model

    var body: some View {
        let profile = model.profile.id
        let all = model.addons.list(for: profile)
        if model.profile.kids {
            words("Kids profiles have no add-ons.")
        } else {
            PanelRow(title: "Add an add-on", note: "Scan a code with your phone, or type its link.", icon: "plus", action: add)
                .focused(row, equals: "Add an add-on")
            if !all.isEmpty {
                PanelHeading(text: "Yours, asked in this order")
                ForEach(Array(zip(Self.names(all), all)), id: \.1.id) { name, one in
                    PanelRow(title: name, note: one.manifest.map { Self.offers($0) }, value: one.on ? "On" : "Off", icon: "chevron.up.chevron.down") {
                        choose(name, one, all, profile)
                    }
                    .focused(row, equals: name)
                }
            }
            words("You can add them now. What they offer shows up in Thor with the next updates.")
        }
    }

    private func choose(_ name: String, _ one: InstalledAddon, _ all: [InstalledAddon], _ profile: String) {
        var choices = [Asking.Choice(name: one.on ? "Switch off" : "Switch on", on: false) { model.addons.toggle(one.id, for: profile) }]
        if one.manifest?.configurable == true {
            choices.append(Asking.Choice(name: "Set up on your phone", note: "Its setup page gives a new link to add.", on: false, take: add))
        }
        if one.id != all.first?.id { choices.append(Asking.Choice(name: "Move up", on: false) { model.addons.move(one.id, by: -1, for: profile) }) }
        if one.id != all.last?.id { choices.append(Asking.Choice(name: "Move down", on: false) { model.addons.move(one.id, by: 1, for: profile) }) }
        choices.append(Asking.Choice(name: "Remove", note: "Thor forgets its link.", on: false) {
            model.addons.remove(one.id, for: profile)
            // Its row is gone, so the highlight goes to the first.
            Task {
                try? await Task.sleep(for: .milliseconds(250))
                row.wrappedValue = "Add an add-on"
            }
        })
        model.rearrange()
        ask(Asking(title: name, choices: choices))
    }

    /// The same add-on set up in two ways gets a number, as rows are told apart by their names.
    static func names(_ all: [InstalledAddon]) -> [String] {
        var seen: [String: Int] = [:]
        return all.map { one in
            let name = one.manifest?.name ?? "Add-on"
            seen[name, default: 0] += 1
            return seen[name] == 1 ? name : "\(name) \(seen[name] ?? 2)"
        }
    }

    static func offers(_ manifest: AddonManifest) -> String {
        let all = manifest.offers.joined(separator: ", ")
        return all.prefix(1).uppercased() + all.dropFirst()
    }

    private func words(_ text: String) -> some View {
        Text(text).font(.system(size: 24)).foregroundStyle(Theme.faint).padding(.horizontal, 34).padding(.top, 10)
    }
}

/// The code and what to do with it, on the left of the page that adds one.
struct AddonCode: View {
    @Environment(PhoneSetup.self) private var phone

    var body: some View {
        VStack(alignment: .leading, spacing: 30) {
            Text("Add an add-on").font(.system(size: 48, weight: .heavy))
            Text(phone.note ?? "Scan with your phone, on the same Wi-Fi").font(.system(size: 26)).foregroundStyle(Theme.secondary)
            PhoneCode(size: 330, page: "addons")
            ForEach(Array(["Open the add-on's setup page on your phone", "Copy the link it gives you", "Paste it and press Add"].enumerated()), id: \.offset) { i, step in
                HStack(spacing: 22) {
                    Text("\(i + 1)").font(.system(size: 28, weight: .heavy)).frame(width: 60, height: 60).background(Theme.subtle, in: Theme.chip)
                    Text(step).font(.system(size: 27))
                }
            }
        }
    }
}

/// On the right of it: typing the link instead, and what is there already, so that the TV answers the phone.
struct AddonAddRows: View {
    @Environment(AppModel.self) private var model
    @State private var link = ""
    @State private var problem: String?
    @State private var looking = false

    var body: some View {
        if model.profile.kids {
            words("Kids profiles have no add-ons.")
        } else {
            PanelHeading(text: "Or type the link")
            TextField("Add-on link", text: $link)
                .keyboardType(.URL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .fieldBase("Add-on link", link)
            PanelRow(title: "Add", value: looking ? "Looking" : nil, icon: "plus") { add() }
            if let problem { words(problem) }
            let all = model.addons.list(for: model.profile.id)
            if !all.isEmpty {
                PanelHeading(text: "On your TV")
                ForEach(Array(zip(AddonRows.names(all), all)), id: \.1.id) { name, one in
                    HStack {
                        Text(name).font(.system(size: 28, weight: .semibold)).lineLimit(1)
                        Spacer()
                        Text(one.manifest.map { AddonRows.offers($0) } ?? "").font(.system(size: 22)).foregroundStyle(Theme.faint).lineLimit(1)
                    }
                    .padding(.horizontal, 34)
                    .padding(.vertical, 8)
                }
            }
        }
    }

    private func add() {
        guard !looking else { return }
        guard !link.trimmingCharacters(in: .whitespaces).isEmpty else { problem = "Type a link first."; return }
        looking = true
        problem = nil
        let typed = link, profile = model.profile.id
        Task {
            problem = await model.addons.add(typed, for: profile)
            looking = false
            if problem == nil { link = "" }
        }
    }

    private func words(_ text: String) -> some View {
        Text(text).font(.system(size: 24)).foregroundStyle(Theme.faint).padding(.horizontal, 34).padding(.top, 10)
    }
}
