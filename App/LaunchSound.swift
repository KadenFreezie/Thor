import AVFoundation

/// What is heard with the launch animation: Resources/launch.m4a, in 5.1. A soundbar or TV with fewer speakers gets it mixed down.
@MainActor
enum LaunchSound {
    private enum State { case idle, loading, ready, playing }
    private static var state = State.idle
    private static var player: AVPlayer?
    /// When the head opens. Whatever joins in after that has missed the hit, and too late is worse than not at all.
    private static let hit = 1.05

    /// Gets everything ready, and returns once it is or when `limit` seconds are over. It then goes on beside the picture.
    static func prepare(within limit: Double) async {
        guard state == .idle, let file = Bundle.main.url(forResource: "launch", withExtension: "m4a") else { return }
        state = .loading
        Task { await load(file) }
        let since = Date()
        while state == .loading, Date().timeIntervalSince(since) < limit, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(10)) }
    }

    private static func load(_ file: URL) async {
        // Waking the speakers can take a moment, which the picture shouldn't feel. Someone's music goes on undisturbed.
        let free = await Task.detached(priority: .userInitiated) {
            let session = AVAudioSession.sharedInstance()
            guard !session.secondaryAudioShouldBeSilencedHint else { return false }
            try? session.setCategory(.playback, mode: .moviePlayback)
            try? session.setSupportsMultichannelContent(true)
            return (try? session.setActive(true)) != nil
        }.value
        guard state == .loading, player == nil else { return }
        guard free else { state = .idle; return }
        let item = AVPlayerItem(url: file)
        let new = AVPlayer(playerItem: item)
        new.automaticallyWaitsToMinimizeStalling = false
        new.preventsDisplaySleepDuringVideoPlayback = false
        player = new
        for _ in 0..<300 where item.status == .unknown { try? await Task.sleep(for: .milliseconds(10)) }
        guard player === new else { return }
        if item.status == .readyToPlay { state = .ready } else { end() }
    }

    /// Joins in where the animation is by the time everything is ready. Nothing in the sound is loud before 0.7 seconds.
    static func play(along clock: FrameClock) async {
        while state == .loading, clock.time < hit { try? await Task.sleep(for: .milliseconds(10)) }
        guard state != .playing else { return }
        let lead = 0.08, place = clock.time + lead
        guard state == .ready, let new = player, place < hit else { end(); return }
        state = .playing
        let now = CMClockGetTime(CMClockGetHostTimeClock())
        new.setRate(1, time: CMTime(seconds: place, preferredTimescale: 48000), atHostTime: now + CMTime(seconds: lead, preferredTimescale: 48000))
        try? await Task.sleep(for: .seconds(4))
        if player === new { end() }
    }

    private static func end() {
        player = nil
        state = .idle
    }

    /// A channel is about to be heard: the end of the sound makes way for it.
    static func stop() {
        let old = player
        end()
        guard let old else { return }
        Task {
            for step in 1...6 {
                old.volume = 1 - Float(step) / 6
                try? await Task.sleep(for: .milliseconds(25))
            }
            old.pause()
        }
    }
}
