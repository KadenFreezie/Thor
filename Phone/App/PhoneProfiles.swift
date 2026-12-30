import SwiftUI

/// "Who's watching?", as on the Apple TV: when Thor opens with more than one profile, and from the picture in Home's corner.
struct PhoneProfilePicker: View {
    let done: () -> Void
    @Environment(PhoneModel.self) private var model
    @State private var asking: Profile?
    @State private var digits = ""

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            VStack(spacing: 34) {
                Text("Who's watching?").font(.largeTitle.bold())
                ViewThatFits {
                    HStack(alignment: .top, spacing: 28) { faces }
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 110), spacing: 20)], spacing: 24) { faces }.padding(.horizontal)
                }
            }
        }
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
    @Environment(PhoneModel.self) private var model

    var body: some View {
        NavigationStack {
            let all = model.favourites
            let channels = all.filter(\.isLive)
            List {
                ForEach(channels) { PhoneChannelRow(channel: $0, list: channels) }
                ForEach(all.filter { !$0.isLive }) { item in
                    Button { model.play(item) } label: {
                        HStack(spacing: 12) {
                            PhoneArt(address: item.art, fill: true).frame(width: 46, height: 66).clipShape(RoundedRectangle(cornerRadius: 8))
                            Text(item.title).font(.headline)
                        }
                    }
                    .foregroundStyle(.white)
                }
            }
            .listStyle(.plain)
            .overlay { if all.isEmpty { ContentUnavailableView("No favorites yet", systemImage: "heart", description: Text("Tap the heart beside a channel.")) } }
            .navigationTitle("Favorites")
            .navigationDestination(for: Title.self) { PhoneDetail(title: $0) }
            .toolbar { NavigationLink { PhoneCalendar() } label: { Label("Calendar", systemImage: "calendar") } }
        }
    }
}
