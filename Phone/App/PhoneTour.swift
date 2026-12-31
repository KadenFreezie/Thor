import SwiftUI

/// The guided tour: what can't be seen by looking. After the first sign-in, and from Settings > About.
struct PhoneTour: View {
    let done: () -> Void
    @Environment(PhoneModel.self) private var model
    @State private var step = 0

    private static let steps: [(icon: String, title: String, text: String)] = [
        ("square.stack", "Copies are one channel", "HD and FHD of a channel are one entry. In the player, the stack button picks another."),
        ("hand.tap", "Hold for more", "Hold a channel to see its schedule, pick its guide, rename it, hide it or watch several at once."),
        ("play.tv", "In the player", "Tap for the buttons. Tap twice on a side to jump 15 seconds. LIVE goes back to now."),
        ("pip.enter", "Keep watching", "Leave Thor and the picture follows you in a small window."),
        ("trophy.fill", "Sports", "Pick your teams and leagues. A game shows which of your channels has it."),
        ("magnifyingglass", "Search", "Channels, shows in the guide, movies and TV shows, all in one place."),
    ]

    var body: some View {
        VStack(spacing: 16) {
            HStack {
                Spacer()
                Button("Skip", action: done).buttonStyle(.glass)
            }
            TabView(selection: $step) {
                ForEach(Self.steps.indices, id: \.self) { index in
                    let one = Self.steps[index]
                    VStack(spacing: 18) {
                        Image(systemName: one.icon).font(.system(size: 44, weight: .semibold)).foregroundStyle(model.tint)
                        Text(one.title).font(.title2.bold())
                        Text(one.text).font(.body).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    }
                    .padding(28)
                    .frame(maxWidth: 420)
                    .background(Color(white: 0.086))
                    .phoneCard(PhoneShape.tile)
                    .padding(.bottom, 40)
                    .tag(index)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .always))
            Button {
                if step + 1 < Self.steps.count { withAnimation(.snappy) { step += 1 } } else { done() }
            } label: {
                Text(step + 1 < Self.steps.count ? "Next" : "Start watching").font(.headline).frame(maxWidth: 420)
            }
            .buttonStyle(.glassProminent).tint(model.tint).foregroundStyle(model.onTint).controlSize(.large)
        }
        .padding()
        .phoneWash()
        .background(.black)
    }
}
