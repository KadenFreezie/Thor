import SwiftUI

/// "Who's watching?"
struct ProfilePicker: View {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var phase
    @FocusState private var focus: String?

    var body: some View {
        ZStack {
            Glow(left: Theme.glowCool, right: Theme.glowWarm)
            VStack(spacing: 76) {
                Text("Who's watching?").font(.system(size: 66, weight: .bold))
                HStack(alignment: .top, spacing: 54) {
                    ForEach(Array(model.household.profiles.enumerated()), id: \.element.id) { i, profile in
                        Button { model.choose(profile) } label: { FaceLabel(profile: profile) }
                            .buttonStyle(UnseenStyle())
                            .focused($focus, equals: profile.id)
                            .accessibilityLabel(profile.name)
                            .arrive(after: 0.1 + 0.07 * Double(i), rise: 40)
                    }
                }
                .focusSection()
                Button { model.withPin { model.settingUp = true } } label: { Label("Add or change profiles", systemImage: "iphone") }
                    .buttonStyle(PillStyle())
                    .focusSection()
            }
        }
        .onAppear { focus = model.household.activeID }
        // It can have come up while Thor was in the background or behind the launch animation, where nothing can be highlighted.
        .onChange(of: phase == .active && !model.opening) { _, seen in if seen { focus = model.household.activeID } }
        // Opened from the sidebar, Back returns to where you were.
        .onExitCommand(perform: model.launching ? nil : { model.choosingProfile = false })
    }
}

private struct FaceLabel: View {
    let profile: Profile
    @Environment(\.isFocused) private var focused
    @Environment(\.rainbow) private var rainbow

    var body: some View {
        let thick = Theme.filled(focused) && !rainbow
        VStack(spacing: 26) {
            Face(profile: profile, size: 210)
                .overlay(RoundedRectangle(cornerRadius: 105, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 1))
                .overlay { if thick { RoundedRectangle(cornerRadius: 105, style: .continuous).strokeBorder(Theme.accent, lineWidth: 6).briefly() } }
                .rainbow(focused, Circle())
                .scaleEffect(focused ? 1.1 : 1)
                .shadow(color: .black.opacity(focused ? 0.5 : 0), radius: 28, y: 18)
            Text(profile.name)
                .font(.system(size: 30, weight: .semibold))
                .foregroundStyle(focused ? Color.white : Theme.secondary)
                .lineLimit(1)
                .frame(width: 230)
        }
        .animation(Theme.lift, value: focused)
    }
}

/// The code on one side, and on the other the profiles as the phone changes them.
struct PhoneSetupScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(PhoneSetup.self) private var phone
    @State private var name = ""

    private let columns = Array(repeating: GridItem(.fixed(190), spacing: 30, alignment: .top), count: 3)

    var body: some View {
        ZStack {
            Glow(left: Theme.glowCool, right: Theme.glowWarm)
            HStack(spacing: 130) {
                VStack(spacing: 34) {
                    PhoneCode(size: 440)
                    Text("Point your phone's camera at the code").font(.system(size: 32, weight: .semibold))
                    Text(phone.note ?? "Your phone has to be on the same Wi-Fi.").font(.system(size: 25)).foregroundStyle(Theme.secondary)
                    if phone.failed { Button("Try again") { phone.restart() }.buttonStyle(PillStyle()) }
                }
                .frame(width: 640)
                VStack(alignment: .leading, spacing: 44) {
                    Text("Profiles").font(.system(size: 54, weight: .bold))
                    LazyVGrid(columns: columns, alignment: .leading, spacing: 34) {
                        ForEach(model.household.profiles) { profile in
                            VStack(spacing: 16) {
                                Face(profile: profile, size: 130)
                                Text(profile.name).font(.system(size: 25, weight: .semibold)).lineLimit(1)
                            }
                        }
                    }
                    .animation(Theme.spring, value: model.household)
                    if !model.household.isFull {
                        TextField("Or add a name here", text: $name)
                            .fieldBase("Or add a name here", name)
                            .onSubmit {
                                _ = model.saveProfile(nil, name: name, color: model.household.profiles.count, kids: false, groups: nil)
                                name = ""
                            }
                    }
                    Button("Done") { model.settingUp = false }.buttonStyle(PillStyle(primary: true))
                }
                .frame(width: 640, alignment: .leading)
                .focusSection()
            }
        }
        .onExitCommand { model.settingUp = false }
    }
}

/// Four digits from a row of ten.
struct PinPad: View {
    let ask: AppModel.PinAsk
    @Environment(AppModel.self) private var model
    @State private var digits = ""
    @State private var wrong = false
    @FocusState private var focus: Int?

    var body: some View {
        ZStack {
            Color.black.opacity(0.8).ignoresSafeArea()
            VStack(spacing: 50) {
                Text(wrong ? "That's not it. Try again." : "Enter the PIN").font(.system(size: 48, weight: .bold))
                HStack(spacing: 26) {
                    ForEach(0..<4, id: \.self) { i in
                        Circle().fill(Color.white.opacity(i < digits.count ? 1 : 0.2)).frame(width: 26, height: 26)
                    }
                }
                HStack(spacing: 16) {
                    ForEach([1, 2, 3, 4, 5, 6, 7, 8, 9, 0], id: \.self) { n in
                        Button { press(n) } label: { Text("\(n)").font(.system(size: 34, weight: .bold)) }
                            .buttonStyle(RoundStyle())
                            .focused($focus, equals: n)
                    }
                    Button { digits = String(digits.dropLast()) } label: { Image(systemName: "delete.left").font(.system(size: 30, weight: .semibold)) }
                        .buttonStyle(RoundStyle())
                        .accessibilityLabel("Delete")
                }
                .focusSection()
            }
            .padding(70)
            .glassPanel(radius: 56)
        }
        .onAppear { focus = 5 }
        .onExitCommand { model.pinAsk = nil }
    }

    private func press(_ n: Int) {
        guard digits.count < 4 else { return }
        wrong = false
        digits += "\(n)"
        guard digits.count == 4 else { return }
        Task {
            // Long enough to see the last dot fill.
            try? await Task.sleep(for: .milliseconds(250))
            if digits == model.household.pin {
                model.pinAsk = nil
                ask.then()
            } else {
                digits = ""
                wrong = true
            }
        }
    }
}
