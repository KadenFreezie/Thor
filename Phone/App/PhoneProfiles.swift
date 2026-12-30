import SwiftUI

/// "Who's watching?", as on the Apple TV: when Thor opens with more than one profile, and from the picture in Home's corner.
struct PhoneProfilePicker: View {
    let done: () -> Void
    @Environment(PhoneModel.self) private var model
    @State private var asking: Profile?
    @State private var digits = ""
    @State private var editing: ProfileDraft?

    /// A kids profile behind a PIN changes nobody.
    private var mayEdit: Bool { model.household.pin == nil || !model.profile.kids }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            VStack(spacing: 34) {
                Text("Who's watching?").font(.largeTitle.bold())
                ViewThatFits {
                    HStack(alignment: .top, spacing: 28) { faces }
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 110), spacing: 20)], spacing: 24) { faces }.padding(.horizontal)
                }
                if mayEdit, !model.household.isFull {
                    Button("Add a Profile", systemImage: "plus") { editing = ProfileDraft(id: nil, name: "", color: model.household.profiles.count % 8, kids: false) }
                        .buttonStyle(.glass)
                }
            }
        }
        .sheet(item: $editing) { PhoneProfileEditor(draft: $0).environment(model).presentationDetents([.medium, .large]) }
        .alert("Enter the PIN", isPresented: Binding(get: { asking != nil }, set: { if !$0 { asking = nil } })) {
            SecureField("PIN", text: $digits).keyboardType(.numberPad)
            Button("OK") { if let asking, digits == model.household.pin { enter(asking) } }
            Button("Cancel", role: .cancel) {}
        }
    }

    private var faces: some View {
        ForEach(model.household.profiles) { one in
            Button {
                // Out of a kids profile takes the PIN.
                if model.household.pin != nil, model.profile.kids, !one.kids { digits = ""; asking = one } else { enter(one) }
            } label: {
                VStack(spacing: 10) {
                    Face(profile: model.face(one), size: 96)
                        .overlay(Circle().strokeBorder(.white, lineWidth: one.id == model.household.activeID ? 3 : 0))
                    Text(one.name).font(.headline).lineLimit(1)
                }
                .frame(width: 110)
            }
            .buttonStyle(PhonePress())
            .foregroundStyle(.white)
            .contextMenu {
                if mayEdit { Button("Edit", systemImage: "pencil") { editing = ProfileDraft(id: one.id, name: one.name, color: one.color, kids: one.kids, groups: model.allowed(one.id)) } }
            }
        }
    }

    private func enter(_ one: Profile) {
        if one.id != model.household.activeID { model.choose(one) }
        done()
    }
}

/// Setting or removing the PIN. It stays on this device, as the Apple TV's stays on the Apple TV.
struct PinRow: View {
    @Environment(PhoneModel.self) private var model
    @State private var setting = false
    @State private var digits = ""

    var body: some View {
        Button(model.household.pin == nil ? "Set a PIN" : "Remove the PIN") {
            if model.household.pin == nil { digits = ""; setting = true } else { model.household.setPin(nil) }
        }
        .alert("Four digits", isPresented: $setting) {
            SecureField("PIN", text: $digits).keyboardType(.numberPad)
            Button("Save") { model.household.setPin(digits) }
            Button("Cancel", role: .cancel) {}
        } message: { Text("Asked for when leaving a kids profile.") }
    }
}

/// Favorite channels and titles, as the Apple TV's page.
struct PhoneFavorites: View {
    var body: some View {
        NavigationStack {
            PhoneFavoritesPage().navigationDestination(for: Title.self) { PhoneDetail(title: $0) }
        }
    }
}

struct PhoneFavoritesPage: View {
    @Environment(PhoneModel.self) private var model

    var body: some View {
            let all = model.favourites
            let channels = all.filter(\.isLive)
            List {
                ForEach(channels) { PhoneChannelRow(channel: $0, list: channels) }
                ForEach(all.filter { !$0.isLive }) { item in
                    // A film or a show has a page. A show can't be played as it is.
                    if let title = Title(item) {
                        NavigationLink(value: title) { row(item) }
                    } else {
                        Button { model.play(item) } label: { row(item) }.foregroundStyle(.white)
                    }
                }
            }
            .listStyle(.plain)
            .overlay { if all.isEmpty { ContentUnavailableView("No favorites yet", systemImage: "heart", description: Text("Tap the heart beside a channel.")) } }
            .navigationTitle("Favorites")
            .toolbar { NavigationLink { PhoneCalendar() } label: { Label("Calendar", systemImage: "calendar") } }
            .phoneWash()
    }

    private func row(_ item: Playable) -> some View {
        HStack(spacing: 12) {
            PhoneArt(address: item.art, fill: true).frame(width: 46, height: 66).clipShape(RoundedRectangle(cornerRadius: 8))
            Text(item.title).font(.headline)
        }
    }
}

/// A profile being added or changed. Sync takes it to the Apple TV.
struct ProfileDraft: Identifiable {
    /// Nil for a new one.
    let id: String?
    var name: String
    var color: Int
    var kids: Bool
    /// The channel groups a kids profile gets.
    var groups: Set<String> = []
}

struct PhoneProfileEditor: View {
    @State var draft: ProfileDraft
    @Environment(PhoneModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var removing = false

    var body: some View {
        NavigationStack {
            ThorList {
                TextField("Name", text: $draft.name)
                HStack {
                    ForEach(0..<Face.colors.count, id: \.self) { i in
                        Button { draft.color = i } label: {
                            Circle().fill(Face.colors[i]).frame(width: 28, height: 28)
                                .overlay(Circle().strokeBorder(.white, lineWidth: draft.color == i ? 2 : 0))
                        }
                        .buttonStyle(.plain)
                        .frame(maxWidth: .infinity)
                    }
                }
                Toggle("For kids", isOn: $draft.kids)
                if draft.kids {
                    Section {
                        ForEach(model.groups) { group in
                            Toggle(group.name, isOn: Binding(get: { draft.groups.contains(group.id) },
                                                             set: { if $0 { draft.groups.insert(group.id) } else { draft.groups.remove(group.id) } }))
                        }
                    } header: { Text("Channels they can watch") } footer: {
                        Text("Nothing else is shown, and no movies or TV shows.")
                    }
                }
                if let id = draft.id, model.household.profiles.count > 1 {
                    Button("Remove Profile", role: .destructive) { removing = true }
                        .confirmationDialog("Remove this profile and what it kept?", isPresented: $removing, titleVisibility: .visible) {
                            Button("Remove", role: .destructive) { model.removeProfile(id); dismiss() }
                        }
                }
            }
            .navigationTitle(draft.id == nil ? "New Profile" : "Edit Profile")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { model.save(draft); dismiss() }.disabled(draft.name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }
}
