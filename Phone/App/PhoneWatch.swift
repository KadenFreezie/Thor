import SwiftUI
import AVFoundation
import ThorEngine

/// A channel on the whole screen. Only AetherEngine so far: VLC comes with the full player.
struct PhoneWatch: View {
    let account: Account
    let channel: Playable
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    /// Made once the screen is up: a default value here would set up an engine at every redraw.
    @State private var player: EnginePlayer?
    /// Thor is in the background.
    @State private var resting = false
    @State private var status: EnginePlayer.Status?
    @State private var attempt = 0
    @State private var controls = true
    @State private var problem: String?

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if let player { PhoneSurface(view: player.view).ignoresSafeArea() }
            if let problem {
                VStack(spacing: 12) {
                    Text("This channel didn't play").font(.headline)
                    ScrollView { Text(problem).font(.caption).foregroundStyle(.secondary) }.frame(maxHeight: 220)
                    Button("Try Again") { attempt = 0; open() }.buttonStyle(.glass)
                }
                .padding(24)
            } else if status?.hasPicture != true {
                ProgressView().controlSize(.large)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { controls.toggle() }
        .overlay(alignment: .top) {
            if controls {
                HStack(spacing: 12) {
                    Button { dismiss() } label: { Image(systemName: "xmark").frame(width: 24, height: 24) }.buttonStyle(.glass)
                    VStack(alignment: .leading) {
                        Text(channel.title).font(.headline).lineLimit(1)
                        Text(facts).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                }
                .padding()
            }
        }
        .statusBarHidden(!controls)
        .task { await watch() }
        .onDisappear {
            player?.stop()
            UIApplication.shared.isIdleTimerDisabled = false
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
        // Coming back from another app, a channel is opened anew: its connection is long gone.
        .onChange(of: phase) { _, now in
            if now == .background { resting = true; player?.stop() } else if now == .active, resting { resting = false; attempt = 0; open() }
        }
    }

    /// Size and format, for finding out what plays.
    private var facts: String {
        guard let status, status.height > 0 else { return "" }
        return ["\(status.width)×\(status.height)", status.codec, status.range].compactMap { $0 }.joined(separator: " · ")
    }

    private func open() {
        problem = nil
        status = nil
        guard let player else { problem = "The player can't be set up on this device."; return }
        guard let url = account.provider.streamURL(channel, attempt: attempt, format: .automatic) else {
            problem = "This channel has no address."
            return
        }
        // Or the silent switch mutes it.
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        try? AVAudioSession.sharedInstance().setActive(true)
        var plan = EnginePlayer.Plan(rewind: nil, steady: false, alone: true, matching: false, languages: [], soundDelay: 0)
        plan.agent = Agent.current
        player.open(url, plan)
    }

    private func watch() async {
        UIApplication.shared.isIdleTimerDisabled = true
        player = EnginePlayer()
        open()
        while !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(500))
            guard let player, problem == nil, !resting else { continue }
            let now = player.status
            status = now
            guard case .failed(let why) = now.state else { continue }
            // The second try asks for the other stream format.
            if attempt == 0 { attempt = 1; open() } else { problem = ([why] + player.notes.suffix(12)).joined(separator: "\n") }
        }
    }
}

private struct PhoneSurface: UIViewRepresentable {
    let view: UIView

    func makeUIView(context: Context) -> UIView {
        let surface = UIView()
        // Or it takes the taps that bring up the buttons.
        surface.isUserInteractionEnabled = false
        view.frame = surface.bounds
        view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        surface.addSubview(view)
        return surface
    }

    func updateUIView(_ uiView: UIView, context: Context) {}
}
