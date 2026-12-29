import AVFoundation
import Combine
import UIKit
// Internal, so that Thor itself never has to know the engine or the libraries behind it.
internal import AetherEngine

/// Plays live channels with AetherEngine: Apple's own player for what it can take, the engine's decoders for the rest.
///
/// This lives in a framework of its own. VLC and AetherEngine each bring their own FFmpeg, and linked into the app
/// side by side one would end up calling the other's.
@MainActor
public final class EnginePlayer {
    @frozen public enum State: Equatable, Sendable {
        case opening, playing, waiting, paused
        /// It stopped, or never came. The text is for the log, not for the viewer.
        case failed(String)
    }

    /// How to play a channel.
    public struct Plan: Sendable {
        /// Seconds that can be gone back in. Nil keeps nothing.
        public var rewind: Double?
        /// Collect more before starting, for a slow connection.
        public var steady: Bool
        /// The plan allows a single stream at a time.
        public var alone: Bool
        /// The TV may be switched to the channel's own frame rate and range.
        public var matching: Bool
        public var languages: [String]
        /// Seconds. More is later.
        public var soundDelay: Double
        /// What the provider is told Thor is.
        public var agent = "Thor/1.0"
        public var mix = Mix()
        /// Makes standard and 720p pictures sharper on a larger TV.
        public var upscale = false
        /// 1080i as 60 pictures a second. Otherwise as 30.
        public var smooth = true
        /// The most lines to ask for where a channel comes in several sizes. 0 is no limit.
        public var lines = 0

        public init(rewind: Double?, steady: Bool, alone: Bool, matching: Bool, languages: [String], soundDelay: Double) {
            self.rewind = rewind
            self.steady = steady
            self.alone = alone
            self.matching = matching
            self.languages = languages
            self.soundDelay = soundDelay
        }
    }

    /// What is done to the sound. Anything at all means that Dolby Atmos is played as ordinary surround.
    public struct Mix: Equatable, Sendable {
        /// How much louder voices are, in decibels.
        public var voices: Double
        /// How loud a quiet channel is made, in LUFS. Nil leaves it.
        public var target: Double?
        /// Loud moments softer, quiet ones louder.
        public var night: Bool

        public init(voices: Double = 0, target: Double? = nil, night: Bool = false) {
            self.voices = voices
            self.target = target
            self.night = night
        }
    }

    public struct Sound: Equatable, Sendable {
        public let id: Int
        public let language: String?
        public let codec: String
        public let channels: Int
        public let isAtmos: Bool
    }

    public struct Status: Sendable {
        public var state = State.opening
        public var hasPicture = false
        /// All on the same clock, in seconds. It only means something compared with itself.
        public var position = 0.0
        public var edge = 0.0
        public var oldest = 0.0
        public var atEdge = true
        public var canRewind = false
        /// "HDR10", "HLG" or "Dolby Vision". Nil for an ordinary picture.
        public var range: String?
        public var width = 0
        public var height = 0
        public var codec: String?
        public var interlaced = false
        public var frames: Double?
        public var sounds: [Sound] = []
        public var sound: Int?
        public var dropped: Int?
        /// Megabits per second.
        public var rate: Double?
        /// Seconds of broadcast that are ready.
        public var ahead: Double?
        /// Apple's player is showing it, rather than the engine's own decoders.
        public var native = false
    }

    private let core: Core

    /// Nil if the engine can't be set up on this Apple TV.
    public init?() {
        guard let core = try? Core() else { return nil }
        self.core = core
    }

    public static var version: String { AetherEngine.version }

    public var view: UIView { core.view }

    /// Also moves on from another channel, without the TV changing its mode in between.
    public func open(_ url: URL, _ plan: Plan) { core.open(url, plan) }
    /// Has to be called: until then the engine holds on to the connection.
    public func stop() { core.stop() }
    public func play() { core.play() }
    public func pause() { core.pause() }
    public func go(to seconds: Double) { core.go(to: seconds) }
    public func goLive() { core.go(to: nil) }
    public func choose(sound id: Int) { core.engine.selectAudioTrack(index: id) }
    /// Replaces the connection if the channel has sent nothing for so long. The channel goes on where it is.
    public func renew(ifSilentFor seconds: Double) -> Bool { core.engine.renewSilentLiveSource(after: seconds) }
    public func shift(sound seconds: Double) { core.engine.setAudioDelay(seconds) }
    /// Takes a moment, in which the picture stands still. Does nothing if it is the same as before.
    public func mix(_ mix: Mix) { core.engine.setAudioShaping(Core.shaping(mix)) }
    public func shape(_ gravity: AVLayerVideoGravity) { core.engine.videoGravity = gravity }
    public var status: Status { core.status }
    /// The last things the engine said about itself, for finding out why a channel didn't play. Without addresses and logins.
    public var notes: [String] { Notes.shared.last }
}

/// Listens to the engine's own log and keeps the end of it.
private final class Notes: @unchecked Sendable {
    static let shared = Notes()
    private let lock = NSLock()
    private var lines: [String] = []

    private init() { EngineLog.handler = { [weak self] in self?.add($0) } }

    var last: [String] { lock.withLock { lines } }
    func clear() { lock.withLock { lines = [] } }

    private func add(_ line: String) {
        lock.withLock {
            lines.append(String(line.prefix(240)))
            if lines.count > 60 { lines.removeFirst(lines.count - 40) }
        }
    }

    /// The login is part of a channel's address. The engine leaves out what it is told to.
    func hide(_ url: URL) {
        for part in url.deletingLastPathComponent().pathComponents where part.count > 3 && part != "live" { EngineLog.registerSecret(part) }
    }
}

@MainActor
private final class Core {
    let engine: AetherEngine
    let view = AetherPlayerView(frame: .zero)
    private var listening: Set<AnyCancellable> = []
    private var loading: Task<Void, Never>?
    private var going: Task<Void, Never>?
    private var failure: String?
    /// A channel was asked for and the engine hasn't begun with it, so everything it says is still about the last one.
    private var asked = false
    /// The viewer paused.
    private var held = false
    private var lines = 0

    static func shaping(_ mix: EnginePlayer.Mix) -> AudioShaping {
        AudioShaping(dialogueGainDB: mix.voices, compressor: mix.night ? AudioShaping.Compressor.night : nil, loudnessTargetLUFS: mix.target)
    }

    init() throws {
        engine = try AetherEngine()
        engine.logTag = "thor"
        // Without Apple's player screen nobody else does this, and only the engine knows when the TV is done switching.
        engine.nativeAudioSessionActivationEnabled = true
        engine.bind(view: view)
        // The engine gave up on the connection and asks for a new one.
        engine.liveSourceReset
            // Taken in at once: a moment later it could be held against the next channel.
            .sink { [weak self] in
                guard Thread.isMainThread else { return }
                MainActor.assumeIsolated { if let self, !self.asked { self.failure = "The channel's connection ended" } }
            }
            .store(in: &listening)
    }

    func open(_ url: URL, _ plan: EnginePlayer.Plan) {
        loading?.cancel()
        going?.cancel()
        failure = nil
        asked = true
        held = false
        Notes.shared.clear()
        Notes.shared.hide(url)
        lines = plan.lines
        var wanted = LoadOptions(
            httpHeaders: ["User-Agent": plan.agent],
            matchContentEnabled: plan.matching,
            isLive: true,
            dvrWindowSeconds: plan.rewind,
            liveJoinProfile: plan.steady ? .standard : .fastZap,
            maxConcurrentSourceRequests: plan.alone ? 1 : nil,
            preferredAudioLanguages: plan.languages,
            audioDelaySeconds: plan.soundDelay
        )
        wanted.audioShaping = Self.shaping(plan.mix)
        wanted.upscalesLowResolutionVideo = plan.upscale
        wanted.deinterlaceFieldRate = plan.smooth ? .field : .frame
        let options = wanted
        loading = Task { [weak self, engine] in
            guard !Task.isCancelled else { return }
            // From here to the engine letting go of the last channel nothing else gets a turn.
            self?.asked = false
            do {
                _ = try await engine.load(url: url, options: options)
            } catch is CancellationError {
                // Another channel took over, which is no failure.
            } catch {
                guard !Task.isCancelled else { return }
                self?.failure = error.localizedDescription
            }
        }
    }

    func stop() {
        loading?.cancel()
        going?.cancel()
        engine.stop()
        failure = nil
        asked = false
        held = false
    }

    func play() {
        held = false
        engine.play()
    }

    func pause() {
        held = true
        engine.pause()
    }

    /// Nil is live.
    func go(to seconds: Double?) {
        going?.cancel()
        held = false
        going = Task { [weak self, engine] in
            if let seconds { await engine.seek(to: seconds) } else { await engine.seekToLiveEdge() }
            guard !Task.isCancelled, let self else { return }
            // Getting there takes a moment, in which the viewer may have paused.
            if self.held { engine.pause() } else { engine.play() }
        }
    }

    private var state: EnginePlayer.State {
        if let failure { return .failed(failure) }
        // It would go on in silence.
        if engine.audioDelivery == .droppedNoPipeline { return .failed("The engine can't play this channel's sound") }
        switch engine.playbackPhase {
        case .error(let message): return .failed(message)
        // A broadcast doesn't end. If it does, the connection did.
        case .ended: return .failed("The channel's stream ended")
        case .idle, .loading: return .opening
        case .paused: return .paused
        case .seeking, .rebuffering, .stalled: return .waiting
        case .playing: return hasPicture ? .playing : .opening
        }
    }

    /// Radio never has a picture.
    private var hasPicture: Bool { engine.hasFirstFrameReadyForDisplay || engine.videoRoute == .audio }

    var status: EnginePlayer.Status {
        var now = EnginePlayer.Status()
        guard !asked else { return now }
        // A channel in several sizes is Apple's player's to choose from.
        if lines > 0, let item = engine.currentAVPlayerItem, Int(item.preferredMaximumResolution.height) != lines {
            item.preferredMaximumResolution = CGSize(width: lines * 16 / 9, height: lines)
        }
        now.state = state
        now.hasPicture = hasPicture
        let clock = engine.clock
        now.position = clock.currentTime
        now.atEdge = clock.isAtLiveEdge
        now.edge = clock.isAtLiveEdge ? clock.currentTime : max(clock.currentTime, clock.liveEdgeTime)
        now.oldest = min(clock.seekableLiveRange?.lowerBound ?? clock.currentTime, clock.currentTime)
        now.canRewind = clock.seekableLiveRange != nil
        switch engine.videoFormat {
        case .sdr: now.range = nil
        case .hdr10: now.range = "HDR10"
        case .hdr10Plus: now.range = "HDR10+"
        case .dolbyVision: now.range = "Dolby Vision"
        case .hlg: now.range = "HLG"
        }
        now.width = Int(engine.sourceVideoWidth)
        now.height = Int(engine.sourceVideoHeight)
        now.codec = engine.sourceVideoCodecName
        now.interlaced = engine.sourceVideoScan.isInterlaced
        now.sounds = engine.audioTracks.map {
            EnginePlayer.Sound(id: $0.id, language: $0.language, codec: $0.codec, channels: $0.channels, isAtmos: $0.isAtmos)
        }
        now.sound = engine.activeAudioTrackIndex
        now.native = engine.videoRoute == .loopback || engine.videoRoute == .remoteBypass
        let facts = engine.diagnostics.liveTelemetry
        now.frames = facts?.observedFps ?? engine.sourceVideoFrameRate
        now.dropped = facts?.droppedFrameCount
        now.rate = facts?.averageBitrateMbps ?? facts?.instantBitrateMbps
        now.ahead = facts?.forwardBufferSeconds
        return now
    }
}
