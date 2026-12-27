import AVFoundation

/// What is heard with the launch animation: Resources/launch.m4a, in 5.1. A soundbar or TV with fewer speakers gets it mixed down.
@MainActor
enum LaunchSound {
    private static var player: AVPlayer?

    /// `start` is when the animation began. The sound gets ready beside it, never in its way, and joins in at the right place:
    /// nothing in it is loud before 0.7 seconds.
    static func play(from start: Date) async {
        guard player == nil, let file = Bundle.main.url(forResource: "launch", withExtension: "m4a") else { return }
        // Waking the speakers can take a moment, which the picture shouldn't feel. Someone's music goes on undisturbed.
        let free = await Task.detached(priority: .userInitiated) {
            let session = AVAudioSession.sharedInstance()
            guard !session.isOtherAudioPlaying else { return false }
            try? session.setCategory(.playback, mode: .moviePlayback)
            try? session.setSupportsMultichannelContent(true)
            return (try? session.setActive(true)) != nil
        }.value
        guard free, player == nil else { return }
        let item = AVPlayerItem(url: file)
        let new = AVPlayer(playerItem: item)
        new.automaticallyWaitsToMinimizeStalling = false
        new.preventsDisplaySleepDuringVideoPlayback = false
        player = new
        while item.status == .unknown, Date().timeIntervalSince(start) < 1 { try? await Task.sleep(for: .milliseconds(10)) }
        // Too late is worse than not at all: the hit belongs to the moment the head opens.
        let lead = 0.08
        let place = Date().timeIntervalSince(start) + lead
        guard player === new, item.status == .readyToPlay, place < 1.05 else { if player === new { player = nil }; return }
        let now = CMClockGetTime(CMClockGetHostTimeClock())
        new.setRate(1, time: CMTime(seconds: place, preferredTimescale: 48000), atHostTime: now + CMTime(seconds: lead, preferredTimescale: 48000))
        try? await Task.sleep(for: .seconds(4))
        if player === new { player = nil }
    }

    /// A channel is about to be heard: the end of the sound makes way for it.
    static func stop() {
        guard let old = player else { return }
        player = nil
        Task {
            for step in 1...6 {
                old.volume = 1 - Float(step) / 6
                try? await Task.sleep(for: .milliseconds(25))
            }
            old.pause()
        }
    }
}
