import SwiftUI
import AVFoundation

/// Two to four channels at once. Tapping a picture gives it the sound; tapping it again fills the screen with it.
struct PhoneMulti: View {
    let watching: PhoneWatching
    @Environment(PhoneModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @State private var tiles: [MultiTile] = []
    @State private var big = false
    @State private var adding = false
    @State private var words = ""

    /// As many as there are streams for, four at most.
    private var most: Int { min(4, max(1, model.streamsLeft(watching.item))) }

    var body: some View {
        ZStack(alignment: .top) {
            Color.black.ignoresSafeArea()
            GeometryReader { space in
                // The Apple TV's layout, which is drawn for 1920 by 1080.
                let scale = min(space.size.width / 1920, space.size.height / 1080)
                let order = big ? tiles.filter(\.sound) + tiles.filter { !$0.sound } : tiles
                let boxes = zip(order, MultiLayout.boxes(order.count, big: big)).map { (tile: $0, box: $1) }
                ZStack(alignment: .topLeading) {
                    ForEach(tiles) { tile in
                        if let box = boxes.first(where: { $0.tile.id == tile.id })?.box {
                            picture(tile)
                                .frame(width: box.width * scale, height: box.height * scale)
                                .offset(x: box.x * scale, y: box.y * scale)
                        }
                    }
                }
                .frame(width: 1920 * scale, height: 1080 * scale, alignment: .topLeading)
                .position(x: space.size.width / 2, y: space.size.height / 2)
                .animation(.snappy, value: big)
                .animation(.snappy, value: tiles.count)
            }
            HStack {
                Button("Close", systemImage: "xmark") { dismiss() }.labelStyle(.iconOnly).buttonStyle(.glass)
                Spacer()
                if tiles.count > 1 {
                    Button("Layout", systemImage: big ? "square.grid.2x2" : "rectangle.inset.filled") { big.toggle() }.buttonStyle(.glass)
                }
                if tiles.count < most {
                    Button("Add", systemImage: "plus") { adding = true }.buttonStyle(.glass)
                }
            }
            .padding()
        }
        .statusBarHidden()
        .sheet(isPresented: $adding) { picker }
        .onAppear {
            UIApplication.shared.isIdleTimerDisabled = true
            turn(.landscape)
            try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
            try? AVAudioSession.sharedInstance().setActive(true)
            if tiles.isEmpty { tiles = [MultiTile(watching.item, sound: true, app: model)]; adding = most > 1 }
        }
        .onDisappear {
            tiles.forEach { $0.close() }
            turn(.allButUpsideDown)
            UIApplication.shared.isIdleTimerDisabled = model.recordings.isBusy
        }
        // Nothing can be fetched in the background.
        .onChange(of: phase) { _, now in
            if now == .background { tiles.forEach { $0.close() }; dismiss() }
        }
    }

    private func turn(_ to: UIInterfaceOrientationMask) {
        guard UIDevice.current.userInterfaceIdiom == .phone,
              let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene else { return }
        scene.requestGeometryUpdate(.iOS(interfaceOrientations: to))
    }

    private func picture(_ tile: MultiTile) -> some View {
        ZStack(alignment: .bottomLeading) {
            VideoSurface(view: tile.surface).allowsHitTesting(false)
            if tile.failed {
                Button("Try Again", systemImage: "arrow.clockwise") { tile.tryAgain() }.buttonStyle(.glass).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if tile.waiting {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            Label(tile.item.title, systemImage: tile.sound ? "speaker.wave.2.fill" : "speaker.slash")
                .font(.caption).lineLimit(1).padding(6).background(.black.opacity(0.6), in: PhoneShape.card).padding(6)
        }
        .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(.white.opacity(tile.sound ? 0.9 : 0.1), lineWidth: 2) }
        .contentShape(Rectangle())
        .onTapGesture {
            if tile.sound { fill(tile.item) } else { tiles.forEach { $0.sound = $0.id == tile.id } }
        }
        .contextMenu {
            Button("Full Screen", systemImage: "arrow.up.left.and.arrow.down.right") { fill(tile.item) }
            if tiles.count > 1 { Button("Remove", systemImage: "trash", role: .destructive) { remove(tile) } }
        }
    }

    private var picker: some View {
        let list = words.isEmpty ? watching.list : model.allShown
        // Only as many as are shown are looked for.
        let shown = Array(list.lazy.filter { $0.isLive && (words.isEmpty || $0.title.localizedStandardContains(words)) }.prefix(200))
        return NavigationStack {
            List(shown) { channel in
                Button(channel.title) {
                    adding = false
                    tiles.append(MultiTile(channel, sound: false, app: model))
                }
                .foregroundStyle(.white)
            }
            .listStyle(.plain)
            .safeAreaInset(edge: .top) { ThorSearchField(prompt: "Find a channel", text: $words) }
            .navigationTitle("Add a channel")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { adding = false } }
        }
    }

    private func remove(_ tile: MultiTile) {
        tile.close()
        tiles.removeAll { $0.id == tile.id }
        if !tiles.contains(where: \.sound) { tiles.first?.sound = true }
    }

    private func fill(_ item: Playable) {
        let list = watching.list
        tiles.forEach { $0.close() }
        dismiss()
        // The multiview has to be gone before the player can open, and the provider has to notice the streams ended.
        Task {
            try? await Task.sleep(for: .seconds(1))
            model.play(item, in: list)
        }
    }
}
