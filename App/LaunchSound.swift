import AVFoundation

/// What is heard with the launch animation. Each has its own, in 5.1: Resources/launch-behind.m4a and launch-letter.m4a.
/// A soundbar or TV with fewer speakers gets it mixed down.
@MainActor
enum LaunchSound {
    private enum State { case idle, loading, ready, playing }
    private struct Loaded: @unchecked Sendable { var player: AVAudioPlayer?; var problem: String? }

    private static var state = State.idle
    private static var player: AVAudioPlayer?
    /// Tells one opening's sound from the next one's.
    private static var round = 0
    /// Up to here it still joins in, late: it goes on for a while after the shield has landed.
    private static let latest = 1.9

    /// How the last one went, for Settings. There is no Mac to look at logs with.
    static var report: String {
        get { UserDefaults.standard.string(forKey: "launchSound") ?? "Not played yet" }
        set { testLog("Sound: \(newValue)"); UserDefaults.standard.set(newValue, forKey: "launchSound") }
    }

    static var busy: Bool { state != .idle }

    /// Gets everything ready, and returns once it is or when `limit` seconds are over. It then goes on beside the picture.
    static func prepare(_ look: LaunchLook, within limit: Double) async {
        guard state == .idle else { return }
        guard let file = Bundle.main.url(forResource: "launch-\(look.rawValue)", withExtension: "m4a") else { report = "The sound file is missing"; return }
        testLog("Sound: getting ready")
        state = .loading
        round += 1
        let mine = round
        Task { await load(file, mine) }
        let since = Date()
        while state == .loading, Date().timeIntervalSince(since) < limit, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(10)) }
    }

    private static func load(_ file: URL, _ mine: Int) async {
        // Waking the speakers can take a moment, which the picture shouldn't feel.
        let loaded = await Task.detached(priority: .userInitiated) {
            let session = AVAudioSession.sharedInstance()
            var problem: String?
            do {
                // Someone's music goes on, with this over it.
                if session.isOtherAudioPlaying { try session.setCategory(.ambient) } else { try session.setCategory(.playback, mode: .moviePlayback) }
                try? session.setSupportsMultichannelContent(true)
                try session.setActive(true)
            } catch { problem = "The speakers weren't free: \(error.localizedDescription)" }
            testLog("Sound: speakers \(session.currentRoute.outputs.map(\.portType.rawValue).joined(separator: "+")), up to \(session.maximumOutputNumberOfChannels) channels, volume \(session.outputVolume), other audio \(session.isOtherAudioPlaying), silence hint \(session.secondaryAudioShouldBeSilencedHint)\(problem.map { ", " + $0 } ?? "")")
            // Tried all the same: playing wakes them once more.
            do {
                let player = try AVAudioPlayer(contentsOf: file)
                player.prepareToPlay()
                return Loaded(player: player, problem: problem)
            } catch { return Loaded(player: nil, problem: "The sound couldn't be opened: \(error.localizedDescription)") }
        }.value
        guard mine == round, state == .loading else { return }
        if let problem = loaded.problem { report = problem }
        guard let new = loaded.player else { state = .idle; return }
        player = new
        state = .ready
        testLog("Sound: ready, \(new.numberOfChannels) channels, \(new.duration) s")
    }

    /// Joins in where the animation is by the time everything is ready.
    static func play(along clock: FrameClock) async {
        let mine = round
        while state == .loading, mine == round, clock.time < latest { try? await Task.sleep(for: .milliseconds(10)) }
        guard mine == round, state != .playing else { return }
        guard state == .ready, let new = player else {
            if state == .loading { report = "The speakers took too long to wake up" }
            end()
            return
        }
        state = .playing
        let place = clock.time
        new.currentTime = place
        guard new.play() else { report = "tvOS wouldn't play it"; end(); return }
        report = place > 0.3 ? "Played, \(String(format: "%.1f", place)) seconds late" : "Played"
        try? await Task.sleep(for: .seconds(0.5))
        if player === new { testLog("Sound: half a second on, playing \(new.isPlaying), at \(String(format: "%.2f", new.currentTime)) s") }
        try? await Task.sleep(for: .seconds(max(0, new.duration - place - 0.3)))
        if player === new { end() }
    }

    private static func end() {
        round += 1
        player = nil
        state = .idle
    }

    /// A channel is about to be heard: the end of the sound makes way for it.
    static func stop() {
        let old = player
        if busy { testLog("Sound: stopped while \(state)") }
        end()
        guard let old, old.isPlaying else { return }
        old.setVolume(0, fadeDuration: 0.15)
        Task {
            try? await Task.sleep(for: .milliseconds(170))
            old.stop()
        }
    }
}
