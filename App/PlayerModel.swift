import SwiftUI
import AVFoundation
import AVKit
import Network
import ThorEngine
#if os(tvOS)
import TVVLCKit
#else
import MobileVLCKit
#endif

struct Track: Identifiable, Hashable {
    let id: Int32
    let name: String
}

/// Drives VLC. Everything is read on a half-second tick rather than from VLC's callbacks,
/// so a stalled stream and a failed one are handled the same way.
@MainActor @Observable
final class PlayerModel {
    private(set) var surface: UIView { didSet { canvas = surface } }
    /// The same, for when this object goes away.
    @ObservationIgnored private var canvas: UIView

    private(set) var queue: [Playable]
    private(set) var index: Int
    private(set) var seconds = 0
    private(set) var duration = 0
    private(set) var buffering = true
    private(set) var paused = false
    /// The channel has shown its first picture.
    private(set) var hasPicture = Demo.isOn
    private(set) var failure: String?
    private(set) var finished = false
    private(set) var audioTracks: [Track] = []
    private(set) var subtitleTracks: [Track] = []
    private(set) var audioTrack: Int32 = -1
    private(set) var subtitleTrack: Int32 = -1
    private(set) var speed: Float = 1
    /// Where each chapter starts, in seconds. Empty when the file has none.
    private(set) var chapters: [Int] = []
    /// What the file calls them, by where they start.
    private var chapterNames: [Int: String] = [:]

    func chapterName(_ i: Int) -> String {
        let name = chapterNames[chapters[i]] ?? ""
        return name.isEmpty ? "Chapter \(i + 1)" : name
    }

    /// The intro, recap and credits, as far as they are known.
    var parts: [EpisodeMarks.Part] { item.isLive ? [] : fileMarks.adding(foundMarks).fitting(duration) }

    /// What of that begins with a chapter and can be jumped over.
    func skippable(at start: Int) -> EpisodeMarks.Kind? {
        guard item.kind == .episode, app.preferences.skipIntros != .off else { return nil }
        return parts.first { abs($0.start - start) < 3 && $0.end != nil }?.kind
    }

    /// What the movie or episode on screen is about, where the server or provider says.
    struct About {
        var plot: String?
        var cast: [CastMember] = []
        /// How long each episode of the show is, as the provider words it, by its number there.
        var lengths: [Int: String] = [:]
    }
    private(set) var about: About?

    func loadAbout() async {
        let item = self.item
        about = nil
        guard !item.isLive, item.past == nil, !item.isRecording else { return }
        let title: Title
        if item.kind == .episode {
            guard let id = item.series else { return }
            var series = Series(id: id, title: item.title, art: item.art, source: item.source)
            series.remote = item.show
            title = .series(series)
        } else {
            title = .movie(item)
        }
        guard let detail = try? await app.detail(title) else { return }
        let extra = await app.extra(title, detail)
        guard !Task.isCancelled, self.item.id == item.id else { return }
        var found = About(plot: detail.plot ?? extra?.plot)
        found.cast = extra.map(\.cast).flatMap { $0.isEmpty ? nil : $0 } ?? CastMember.list(detail.cast)
        let episodes = detail.seasons.flatMap(\.episodes)
        for one in episodes { found.lengths[one.id] = one.duration }
        if item.kind == .episode { found.plot = episodes.first { $0.id == item.streamID }?.plot ?? found.plot }
        if item.kind == .movie { found.lengths[item.streamID] = detail.duration }
        about = found
    }
    /// How much later the sound and the subtitles come, in milliseconds. Belongs to the stream, so it resets with it.
    private(set) var soundDelay = 0
    private(set) var textDelay = 0
    private(set) var sleep = Sleep.off
    private(set) var facts: [(name: String, value: String)] = []
    /// AetherEngine plays, rather than VLC.
    private(set) var onAether = false
    /// "HDR10", "HLG" or "Dolby Vision" while Apple's decoders are at work. Nil with VLC.
    private(set) var range: String?
    /// What Upscale does to this channel, in words for its row under Picture.
    private(set) var upscaleNote = ""
    /// The live channel is being kept, so it can be paused and gone back in.
    private(set) var rewindable = false
    /// Where the viewer is, where live is and the oldest there is, in seconds of recording.
    private(set) var position = 0.0
    private(set) var edge = 0.0
    private(set) var oldest = 0.0
    /// Where a swipe is heading.
    private(set) var aim: Double?
    /// Scores in the game on screen that the viewer has already seen.
    private(set) var plays: [BigPlay] = []
    /// The one a swipe is resting on.
    var aimedPlay: BigPlay? { aim.flatMap { aim in plays.first { $0.at == aim } } }
    /// Seconds behind the broadcast. Nil when live.
    var behind: Int? {
        guard rewindable else { return nil }
        let gap = min(edge - (aim ?? position), reach)
        return gap >= 4 ? Int(gap) : nil
    }
    /// How far back there is to go.
    var reach: Double { max(0, edge - oldest) }
    var showsFacts = false { didSet { facts = []; lastCount = nil } }

    enum Sleep: Hashable {
        case off, minutes(Int), end
        var name: String {
            switch self {
            case .off: return "Off"
            case .minutes(let n): return "\(n) min"
            case .end: return "End of show"
            }
        }
    }

    /// What the viewer can jump over right now, or go on to.
    private(set) var offer: EpisodeMarks.Offer?
    /// Seconds until the next episode starts by itself. Nil when it doesn't.
    private(set) var countdown: Int?
    var next: Playable? { hasNext ? queue[index + 1] : nil }

    /// Where a swipe through a movie or an episode is heading, in seconds. It plays on until a click goes there.
    private(set) var glide: Double?
    var canGlide: Bool { !item.isLive && duration > 0 && hasPicture && failure == nil }
    /// How long an aim waits for the click.
    static let glideWait = 6.0
    @ObservationIgnored private var gliding: Task<Void, Never>?

    static let speeds: [Float] = [0.75, 1, 1.25, 1.5, 2]

    @ObservationIgnored private var vlc: VLCMediaPlayer
    /// Takes over from VLC on HDR channels.
    @ObservationIgnored private var cast: BroadcastPlayer?
    @ObservationIgnored private var castShown = false
    /// Plays in place of VLC. Nil while it doesn't.
    @ObservationIgnored private var aether: EnginePlayer?
    #if os(iOS)
    @ObservationIgnored private var pipState: EnginePlayer.State?
    @ObservationIgnored private var awayLine = ""
    #endif
    /// The same one, kept for the next channel.
    @ObservationIgnored private var engine: EnginePlayer?
    /// AetherEngine reads subtitles and leaves drawing them to Thor.
    @ObservationIgnored private var captions: CaptionView?
    /// Whether the controls are up, for the subtitles to stay clear of them. They can be up before there are any subtitles.
    @ObservationIgnored var controlsUp = false { didSet { captions?.lifted = controlsUp } }
    /// The card over a paused movie or episode is up: its words go out of the way.
    @ObservationIgnored var cardUp = false { didSet { captions?.isHidden = cardUp } }
    /// What to blame if Thor closes by itself while AetherEngine plays.
    @ObservationIgnored private var risk: Trail.Risk?
    /// What tvOS says about the sound while the player is open.
    @ObservationIgnored private var soundWatch: [NSObjectProtocol] = []
    /// It couldn't play this channel, so VLC does.
    @ObservationIgnored private var skipsAether = false
    /// The player picked for what is on, over the one in Settings. It lasts as long as that is on.
    @ObservationIgnored private var pickedEngine: PlayEngine?
    /// It gave up on this channel before it had played it for a while. Counts once VLC turns out to play it.
    @ObservationIgnored private var aetherFailed = false
    @ObservationIgnored private var aetherWorked = false
    /// It was opened anew, and starts with the channel's first sound rather than the one the viewer picked.
    @ObservationIgnored private var soundIsNew = false
    /// The same for the subtitles.
    @ObservationIgnored private var textIsNew = false
    /// When the channel was asked for, and how long its picture took.
    @ObservationIgnored private var asked: Date?
    @ObservationIgnored private var took: Double?
    @ObservationIgnored private var recorder: LiveRecorder?
    @ObservationIgnored private var local: LocalStream?
    @ObservationIgnored private var waiting: Task<Void, Never>?
    /// For the test log, see watchFlow: when it last wrote, and how many frames were dropped by then.
    @ObservationIgnored private var flowAt = Date.distantPast
    @ObservationIgnored private var flowDropped = 0
    @ObservationIgnored private var aiming: Task<Void, Never>?
    @ObservationIgnored private var place = LivePlace()
    @ObservationIgnored private var log = BigPlays()
    /// Where a swipe would be if nothing caught it.
    @ObservationIgnored private var freeAim: Double?
    @ObservationIgnored private var chosenSound: Int32?
    @ObservationIgnored private var chosenText: Int32?
    /// The picture went on to the next screen.
    @ObservationIgnored private var handedOver = false
    @ObservationIgnored private let app: AppModel
    @ObservationIgnored private var ticker: Task<Void, Never>?
    @ObservationIgnored private var retry: Task<Void, Never>?
    @ObservationIgnored private var seeking: Task<Void, Never>?
    @ObservationIgnored private var seekTarget: Int?
    @ObservationIgnored private var attempt = 0
    @ObservationIgnored private var backups: Bool
    @ObservationIgnored private var sleepAt: Date?
    @ObservationIgnored private var touched = Date()
    /// Subtitles were switched on by themselves for this stream, or the viewer has decided.
    @ObservationIgnored private var captioned = false
    @ObservationIgnored private var choseText = false
    /// The widest sound was looked for in this stream.
    @ObservationIgnored private var widened = false
    @ObservationIgnored private var closed = false
    /// Where the episode's intro and credits are: from chapters in the file, and from TheIntroDB.
    @ObservationIgnored private var fileMarks = EpisodeMarks()
    @ObservationIgnored private var foundMarks = EpisodeMarks()
    @ObservationIgnored private var asksMarks: Task<Void, Never>?
    @ObservationIgnored private var askedMarks = false
    /// What the viewer sent away, and what was jumped over without asking. Neither comes a second time by itself.
    @ObservationIgnored private var declined: [EpisodeMarks.Offer] = []
    @ObservationIgnored private var skipped: [EpisodeMarks.Offer] = []
    /// Where the countdown to the next episode began, in seconds of this one.
    @ObservationIgnored private var countFrom: Int?
    /// VLC still tells the old place for a moment after a jump.
    @ObservationIgnored private var quietUntil = Date.distantPast
    /// The sound has been heard in this stream, and how often it was started again because it wasn't.
    @ObservationIgnored private var heard = false
    @ObservationIgnored private var rescues = 0
    @ObservationIgnored private var pictureAt: Date?
    /// Sounds of this stream that VLC can't play.
    @ObservationIgnored private var silentSounds: Set<Int32> = []
    /// The sound and the subtitles were compared with the languages in Settings.
    @ObservationIgnored private var spoke = false
    /// The equalizer VLC has now.
    @ObservationIgnored private var bands: [Float]?
    /// A film holds still while the TV changes its mode.
    @ObservationIgnored private var holding: Task<Void, Never>?
    @ObservationIgnored private var held = false
    @ObservationIgnored private var dressed = false
    /// How VLC was last told to put 1080i together.
    @ObservationIgnored private var motion: String?
    /// This Apple TV can't keep up with the finest way of doing that, so it gets the next best until Thor is closed.
    private static var plainMotion = false
    @ObservationIgnored private var paceAt: (at: Date, shown: Int32, lost: Int32)?
    @ObservationIgnored private var slips = 0
    /// Extra seconds collected before the picture goes on, for a channel that keeps stopping.
    @ObservationIgnored private var cushion = 0.0
    @ObservationIgnored private var stalls: [Date] = []
    @ObservationIgnored private var stops = 0
    @ObservationIgnored private var nudged = Date.distantPast
    /// Upscale as the engine last heard of it from Settings, and what the log last said about it.
    @ObservationIgnored private var upscaleAsked = PlayerSettings.Upscale.off
    @ObservationIgnored private var upscaleLine: String?
    @ObservationIgnored private var upscalePace = UpscalePace()
#if os(tvOS)
    /// Whether a 4K or 1080p channel really is.
    @ObservationIgnored private let detail = DetailWatch()
    /// The channel whose frames and data were last noted, so that it is done once.
    @ObservationIgnored private var flowNoted: String?
#endif
    /// The TV's own picture mode, and what was asked of it.
#if os(tvOS)
    @ObservationIgnored private var screen: AVDisplayManager?
#endif
    @ObservationIgnored private var screenRate: Float?
    @ObservationIgnored private var rateKnown = false
    @ObservationIgnored private var count: (at: Date, shown: Int32, lost: Int32)?
    @ObservationIgnored private var lastCount: (at: Date, bytes: Int32, pictures: Int32)?
    /// The Apple TV's own connection, and whether there is one.
    @ObservationIgnored private let line = NWPathMonitor()
    @ObservationIgnored private var connected = true
    /// What AetherEngine makes of the channel was noted in the test log.
    @ObservationIgnored private var described = false
    /// What is shown for a moment as a movie or episode starts.
    private(set) var arrived: [String] = []
    /// What looking into a channel's picture came to, until it has been on screen for a moment.
    var verdict: Verdict?
    /// The viewer asked about the picture of the channel with this id. No words while Thor is looking.
    private(set) var checked: (id: String, words: String?)?
    @ObservationIgnored private var checkingPicture: Task<Void, Never>?
    /// The less sharp version offered to a film that keeps stopping (`stalls`), once per title.
    @ObservationIgnored private var askedLighter = false
    @ObservationIgnored private var lighter: JellyfinSource?
    /// Where the viewer was before, for going back and forth between two channels.
    @ObservationIgnored private var previous: (queue: [Playable], index: Int, backups: Bool)?
    @ObservationIgnored private var tried: Set<String> = []
    /// What a Jellyfin server gave for this title, the question for it while that is on its way, and which of its versions is being tried.
    @ObservationIgnored private var stream: JellyfinHome.Stream?
    @ObservationIgnored private var asking: Task<Void, Never>?
    @ObservationIgnored private var version = 0
    /// The title whose source was picked by hand, when the player was opened from the list.
    @ObservationIgnored private var byHand: String?
    /// Since when the source that is opening has had its address, and whether a slow one was left for this title.
    @ObservationIgnored private var sourceSince = Date()
    @ObservationIgnored private var leftSlow = false
    /// Subtitles that come as files of their own. They are loaded one by one, as VLC doesn't tell which is which.
    @ObservationIgnored private var texts: [(name: String, url: URL)] = []
    @ObservationIgnored private var textNames: [Int32: String] = [:]
    @ObservationIgnored private var loadingText: (name: String, known: Set<Int32>, since: Date)?
    @ObservationIgnored private var lastTime: Int32 = -1
    /// Where in a past show the stream that is open began, in seconds.
    @ObservationIgnored private var base = 0
    @ObservationIgnored private var lastMove = Date()
    @ObservationIgnored private var openedAt = Date()
    @ObservationIgnored private var steadySince: Date?
    @ObservationIgnored private var lastSave = Date()

    var item: Playable { queue[index] }
    /// What the source from a Jellyfin server is called.
    var sourceName: String? { stream?.source.name }
    var hasNext: Bool { !item.isLive && queue.indices.contains(index + 1) }

    init(_ request: PlayRequest, app: AppModel) {
        queue = request.queue
        index = request.index
        backups = request.backups
        byHand = request.picked && request.queue.indices.contains(request.index) ? request.queue[request.index].id : nil
        self.app = app
        let live = request.queue.indices.contains(request.index) && request.queue[request.index].isLive
        // AetherEngine opens the channel itself.
        let own = live && app.preferences.engine.usesAether && !EngineMemory.needsVLC(request.queue[request.index].id)
            && !PlayerModel.betterOnVLC(request.queue[request.index], app.preferences.player)
        let found = live && !own ? app.collect(request.queue[request.index]) : nil
        if let picture = found?.vlc, let view = found?.surface {
            vlc = picture
            surface = view
            canvas = view
            let sound: VLCAudio? = picture.audio
            sound?.isMuted = false
        } else {
            let view = UIView()
            view.backgroundColor = .black
            vlc = VLCMediaPlayer()
            surface = view
            canvas = view
            vlc.drawable = view
        }
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        try? AVAudioSession.sharedInstance().setActive(true)
        UIApplication.shared.isIdleTimerDisabled = true
        app.player = self
        soundWatch = watchSound()
        begin(at: request.startAt, found)
        line.pathUpdateHandler = { [weak self] path in
            let there = path.status == .satisfied
            Task { @MainActor [weak self] in self?.connection(there) }
        }
        line.start(queue: .global(qos: .utility))
        ticker = Task { [weak self] in
            while !Task.isCancelled {
                // Looks more often while there is no picture yet, so the loading cover goes as soon as there is one.
                let waiting = self.map { !$0.hasPicture && $0.failure == nil } ?? false
                try? await Task.sleep(for: .milliseconds(waiting ? 100 : 500))
                guard let self else { return }
                self.tick()
            }
        }
    }

    deinit {
        line.cancel()
        waiting?.cancel()
        aiming?.cancel()
        cast?.stop()
        if let engine { Task { @MainActor in engine.stop() } }
        local?.stop()
        recorder?.letGo()
        VLCDisposal.free(vlc, drawingIn: canvas)
    }

    // MARK: Commands

    func switchTo(_ newIndex: Int) { change(to: newIndex, byViewer: true) }

    private func change(to newIndex: Int, byViewer: Bool) {
        guard queue.indices.contains(newIndex), newIndex != index else { return }
        if !backups { tried = [] }
        save()
        tell(.stopped)
        // Nobody wants to go back to a copy that didn't work.
        if item.isLive, byViewer { previous = (queue, index, backups) }
        index = newIndex
        begin(at: app.resumeSeconds(queue[newIndex]))
    }

    /// Moves to channels from outside the queue, such as those showing a game.
    func load(_ channels: [Playable], at newIndex: Int = 0, backups: Bool = false) {
        guard channels.indices.contains(newIndex) else { return }
        save()
        tell(.stopped)
        if item.isLive, item.id != channels[newIndex].id { previous = (queue, index, self.backups) }
        tried = []
        queue = channels
        index = newIndex
        self.backups = backups
        begin(at: nil)
    }

    func checkPicture() {
#if os(tvOS)
        let one = item
        guard let aether, one.isLive, checked == nil || checked?.words != nil else { return }
        checked = (one.id, nil)
        checkingPicture = Task { [weak self, detail, app] in
            let found = await detail.ask(aether, one, app)
            guard !Task.isCancelled, let self, self.item.id == one.id else { return }
            if let flow = Flow(aether.status) { self.app.saw(one, flow: flow) }
            self.verdict = found
            self.checked = (one.id, found?.title ?? "Not sure yet")
        }
#endif
    }

    /// Another copy of the same channel, in the same place in the list.
    func swap(to version: Playable) {
        guard version.id != item.id else { return }
        queue[index] = version
        begin(at: nil)
    }

    /// The channel watched before this one, today or another day.
    var lastChannel: Playable? {
        if let previous { return previous.queue[previous.index] }
        return item.isLive ? app.library.recentChannels.first { $0.id != item.id } : nil
    }

    func goBack() {
        if let previous { load(previous.queue, at: previous.index, backups: previous.backups) } else if let lastChannel { load([lastChannel]) }
    }

    func setSleep(_ next: Sleep, showEnds: Date?) {
        sleep = next
        switch next {
        case .off: sleepAt = nil
        case .minutes(let n): sleepAt = Date().addingTimeInterval(Double(n) * 60)
        case .end: sleepAt = showEnds
        }
    }

    func shiftSound(_ by: Int) {
        soundDelay = max(-3000, min(3000, soundDelay + by))
        cast?.shift(sound: soundDelay)
        aether?.shift(sound: Double(soundDelay) / 1000)
        vlc.currentAudioPlaybackDelay = soundDelay * 1000
    }

    func shiftText(_ by: Int) {
        textDelay = max(-10000, min(10000, textDelay + by))
        if let aether { aether.shift(text: Double(textDelay) / 1000) } else { vlc.currentVideoSubTitleDelay = textDelay * 1000 }
    }

    func togglePause() {
        touched = Date()
        // With the message up there is nothing to pause, and a channel must not start again behind it.
        guard failure == nil, !finished else { return }
        if rewindable {
            if paused { resume() } else { hold() }
            return
        }
        // Without a recording, picking up again means rejoining the broadcast.
        if paused {
            paused = false
            lastMove = Date()
            sourceSince = Date()
            // Still waiting for the server: it starts by itself.
            if item.isLive { open(at: nil) } else if asking == nil, retry == nil { if let aether { aether.play() } else { vlc.play() } }
        } else {
            paused = true
            if item.isLive { halt(); return }
            // Already standing still while the TV changes its mode. A second pause could start it again.
            if held { held = false } else if let aether { if asking == nil { aether.pause() } } else { vlc.pause() }
            save()
            tell(.paused)
        }
    }

    /// Lets go of the channel altogether.
    private func halt() {
        retry?.cancel()
        retry = nil
        asking?.cancel()
        asking = nil
        endRecording()
        vlc.stop()
        endCast()
        endAether()
    }

    // MARK: Recordings

    /// What is being kept of the channel, for a recording to write down as well. Nil where nothing is.
    func lend() -> LiveRecorder? { recorder.flatMap { $0.state == .recording && !closed ? $0 : nil } }

    /// Gives up the stream, which a recording needs. `goOn` then picks up what it fetches.
    func makeWay() {
        guard !closed else { return }
        halt()
        buffering = true
        lastMove = Date()
    }

    func goOn() {
        guard !closed else { return }
        attempt = 0
        paused = false
        open(at: nil)
    }

    // MARK: Going back in live TV

    private func hold() {
        dropAim()
        paused = true
        place.atLive = false
        if let aether { aether.pause() } else if let cast { cast.pause(true) } else { vlc.pause() }
    }

    private func resume() {
        if aim != nil { settle(); return }
        paused = false
        lastMove = Date()
        if let aether { aether.play(); return }
        // Away for so long that this moment is gone, or the player gave up meanwhile.
        if position < oldest || retry != nil || (cast == nil && [.stopped, .ended, .error].contains(vlc.state)) { play(from: max(position, oldest)); return }
        if edge - position < 3 { place.atLive = true }
        if let cast { cast.pause(false) } else { vlc.play() }
    }

    /// Moves the aim. Nothing plays from there until `settle`.
    func scrub(by seconds: Double) {
        guard rewindable else { return }
        aiming?.cancel()
        let free = min(edge, max(oldest, (freeAim ?? position) + seconds))
        freeAim = free
        // Scores catch the aim when it comes near.
        aim = plays.filter { abs($0.at - free) < 20 }.min { abs($0.at - free) < abs($1.at - free) }?.at ?? free
    }

    /// The latest on the game this channel is showing.
    func note(_ game: Game) {
        guard aether != nil || (recorder != nil && local != nil) else { return }
        log.take(game, now: edge)
    }

    /// Goes to where the aim is, at once or after a moment in which another swipe can follow.
    func settle(after wait: Double = 0) {
        aiming?.cancel()
        guard aim != nil else { return }
        aiming = Task { [weak self] in
            if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
            guard !Task.isCancelled, let self, let aim = self.aim else { return }
            // Already there: starting over would only interrupt the picture.
            let watchingLive = self.place.atLive && !self.paused
            self.paused = false
            if self.edge - aim >= 5 { self.play(from: aim) } else if !watchingLive { self.goLive() }
            self.aim = nil
            self.freeAim = nil
        }
    }

    func goLive() {
        if let aether { lastMove = Date(); aether.goLive(); return }
        guard let recorder else { return }
        // Enough to start with, and no more.
        play(from: recorder.buffer.status.end - Double(lead) / 1000 - 1, live: true)
    }

    /// Milliseconds to collect before a live picture starts.
    private var lead: Int { app.preferences.buffer.milliseconds + Int(cushion * 1000) }

    private func dropAim() {
        aiming?.cancel()
        aim = nil
        freeAim = nil
    }

    private func play(from time: Double, live: Bool = false) {
        if let aether { position = time; lastMove = Date(); aether.go(to: time); return }
        guard !closed, let recorder else { return }
        let mark = recorder.buffer.mark(at: time) ?? LiveBuffer.Mark(time: 0, offset: 0)
        guard let next = LocalStream(recorder.buffer, from: mark.offset) else { attempt = 2; open(at: nil); return }
        local?.stop()
        local = next
        retry?.cancel()
        retry = nil
        place.start(at: mark.time, live: live)
        position = mark.time
        buffering = true
        lastTime = -1
        lastMove = Date()
        openedAt = Date()
        steadySince = nil
        vlc.stop()
        endCast()
        // What was kept is already here, so little has to be collected before it starts.
        run(next.url, at: nil, cache: live ? lead : 600)
    }

    private func endRecording() {
        waiting?.cancel()
        waiting = nil
        dropAim()
        local?.stop()
        local = nil
        recorder?.letGo()
        recorder = nil
        rewindable = false
        position = 0
        edge = 0
        oldest = 0
        place = LivePlace()
        log = BigPlays()
        plays = []
    }

    /// Keeps track of where the viewer is.
    private func follow() {
        if let aether { if item.isLive { follow(aether) }; return }
        guard let recorder, local != nil else { return }
        let kept = recorder.buffer.status
        let clock = cast?.time ?? Double(vlc.time.intValue) / 1000
        place.follow(paused ? nil : clock, start: kept.start, end: kept.end)
        if !paused, clock.isFinite, clock > 0, hasPicture { note(\.rewindable, true) }
        note(\.position, place.position)
        note(\.edge, place.edge)
        note(\.oldest, place.oldest)
        if let aim, aim < oldest { self.aim = oldest; freeAim = oldest }
        let shown = app.preferences.bigPlays ? log.shown(watched: place.watched, oldest: oldest) : []
        if shown != plays { plays = shown }
    }

    /// Moves the aim along the timeline. The picture stays where it is.
    func glide(by way: Double) {
        guard canGlide else { return }
        touch()
        glide = min(max(0, (glide ?? Double(seekTarget ?? seconds)) + way), Double(max(0, duration - 5)))
        gliding?.cancel()
        gliding = Task { [weak self] in
            try? await Task.sleep(for: .seconds(Self.glideWait))
            guard !Task.isCancelled else { return }
            self?.dropGlide()
        }
    }

    /// The click: plays from where the aim is.
    func land() {
        guard let target = glide else { return }
        dropGlide()
        touch()
        quietUntil = Date().addingTimeInterval(2)
        seek(Int(target) - (seekTarget ?? seconds), after: 0)
        // Whoever picks a place wants to see it.
        if paused, item.past == nil { togglePause() }
    }

    func dropGlide() {
        gliding?.cancel()
        glide = nil
    }

    func seek(_ delta: Int, after wait: Double = 0.45) {
        guard !item.isLive, duration > 0 else { return }
        let target = min(max(0, (seekTarget ?? seconds) + delta), max(0, duration - 5))
        seekTarget = target
        seconds = target
        // Several presses in a row become one jump.
        seeking?.cancel()
        seeking = Task { [weak self] in
            if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
            guard !Task.isCancelled, let self else { return }
            if self.item.past != nil {
                // The provider sends it from any minute on, but can't be told to skip.
                self.seekTarget = nil
                self.paused = false
                self.open(at: target)
                return
            }
            if let aether = self.aether { aether.seek(to: Double(target)) } else { self.vlc.time = VLCTime(int: Int32(target * 1000)) }
            self.lastMove = Date()
            // The wait for the picture that follows isn't a stop.
            self.steadySince = nil
            self.seekTarget = nil
        }
    }

    // MARK: Kept for a show

    /// What an episode's show or a movie is filed under. Nothing for live TV.
    private var showKey: String? {
        guard !item.isRecording, item.past == nil else { return nil }
        if item.kind == .movie { return "\(item.source ?? "")|movie|\(item.streamID)" }
        guard item.kind == .episode, let series = item.series else { return nil }
        return "\(item.source ?? "")|\(series)"
    }
    private var kept: TrackMemory? { showKey.flatMap { app.preferences.showTracks[$0] } }

    var canKeepTracks: Bool { showKey != nil }
    var keepsTracks: Bool { kept != nil }

    func toggleKeepTracks() {
        guard let key = showKey else { return }
        var now: TrackMemory?
        if !keepsTracks {
            let sound = audioTracks.first { $0.id == audioTrack }?.name
            let text = subtitleTracks.first { $0.id == subtitleTrack && $0.id >= 0 }?.name
            now = TrackMemory(sound: sound, text: subtitleTrack == -1 ? "" : text)
        }
        app.setPreferences { $0.showTracks[key] = now }
    }

    private func keep(_ edit: (inout TrackMemory) -> Void) {
        guard let key = showKey, var memory = kept else { return }
        edit(&memory)
        app.setPreferences { $0.showTracks[key] = memory }
    }

    /// What was kept for the show counts like a pick of the viewer's, once the tracks are there.
    private func recallSound() {
        guard chosenSound == nil, let name = kept?.sound, let id = TrackChoice.again(name, audioTracks.map { (id: $0.id, name: $0.name) }) else { return }
        chosenSound = id
    }

    private func recallText() {
        guard !choseText, let name = kept?.text, subtitleTracks.contains(where: { $0.id >= 0 }),
              let id = TrackChoice.again(name, subtitleTracks.map { (id: $0.id, name: $0.name) }) else { return }
        choseText = true
        chosenText = id
    }

    func choose(audio track: Track) {
        keep { $0.sound = track.name }
        audioTrack = track.id
        chosenSound = track.id
        if let aether { aether.choose(sound: Int(track.id)) } else if let cast { cast.choose(sound: Int(track.id)) } else { vlc.currentAudioTrackIndex = track.id }
    }
    /// Somebody is there.
    func touch() { touched = Date() }

    func choose(subtitle track: Track) {
        keep { $0.text = track.id < 0 ? "" : track.name }
        choseText = true
        chosenText = track.id
        put(text: track.id)
    }

    /// Below 0 is none.
    private func put(text id: Int32) {
        if let aether {
            aether.choose(text: id < 0 ? nil : Int(id))
        } else { vlc.currentVideoSubTitleIndex = id }
        subtitleTrack = id
    }

    func choose(speed value: Float) {
        guard !item.isLive else { return }
        if let aether { aether.setRate(value) } else { vlc.rate = value }
        speed = value
    }

    func tryAgain() {
        attempt = 0
        tried = []
        begin(at: item.isLive ? nil : seconds)
    }

    /// The network is back after it was gone for so long that the player gave up: nobody should have to press anything for that.
    private func connection(_ there: Bool) {
        let back = there && !connected
        connected = there
        guard back, !closed else { return }
        testLog("Player: the network is back\(failure == nil ? "" : ", trying again")")
        guard failure != nil else { return }
        Task { [weak self] in
            // A router that has just started needs a moment.
            try? await Task.sleep(for: .seconds(3))
            guard let self, !self.closed, self.failure != nil else { return }
            self.tryAgain()
        }
    }

    func suspend() {
        // Nothing can be fetched in the background.
        if item.isLive {
            guard !paused || recorder != nil || aether != nil else { return }
            paused = true
            halt()
        } else {
            if !paused { togglePause() }
            // Nobody knows whether they come back, so whatever was seen to the end counts now.
            tell(.stopped)
        }
    }

    func close() {
        guard !closed else { return }
        closed = true
        checkingPicture?.cancel()
        if app.player === self { app.player = nil }
        if app.playing == nil { Trail.mark(.leaving); Trail.mark(.browsing, after: 5) }
        save()
        tell(.stopped)
        noteSoundAtEnd()
        for one in soundWatch { NotificationCenter.default.removeObserver(one) }
        soundWatch = []
        ticker?.cancel()
        retry?.cancel()
        seeking?.cancel()
        holding?.cancel()
        gliding?.cancel()
        asksMarks?.cancel()
        asking?.cancel()
        endRecording()
        vlc.stop()
        endCast()
        StereoSound.use(false)
        endAether()
        // Another player takes over the screen with its own rate; several pictures at once have none.
#if os(tvOS)
        if app.playing == nil || app.playing?.multi == true || app.playing?.choosing == true { screen?.preferredDisplayCriteria = nil }
#endif
        // Multiview may already have taken over.
        guard app.playing == nil else { return }
        UIApplication.shared.isIdleTimerDisabled = app.recordings.isBusy
        // The guide is playing on, sound and all.
        guard !handedOver, !LaunchSound.busy else { return }
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    /// Sound that dies on the way raises no error. Someone then leaves, so this is the moment to write down how it stood.
    private func noteSoundAtEnd() {
        guard let aether, hasPicture, Date().timeIntervalSince(openedAt) > 5 else { return }
        let status = aether.status
        let sound = status.sounds.first { $0.id == status.sound }
        testLog("Player: \(item.title), left with sound \(sound.map { "\($0.codec) \($0.channels)" } ?? "none")\(status.soundWay.map { " by \($0)" } ?? ""), \(soundOutput())")
        for one in aether.notes.suffix(12) { testLog("  \(one)") }
    }

    // MARK: Engine

    /// For what is read again on every tick: the controls redraw for a change, not for the same value once more.
    private func note<T: Equatable>(_ path: ReferenceWritableKeyPath<PlayerModel, T>, _ value: T) {
        if self[keyPath: path] != value { self[keyPath: path] = value }
    }

    /// The first picture of a channel is there.
    private func pictured() {
        guard !hasPicture else { return }
        hasPicture = true
        // Previous source goes on to mean the one that did play.
        if leftSlow, app.preferences.previousSource, app.jelly.remembers(item), let stream { app.jelly.pick(stream.source, of: item) }
        took = asked.map { Date().timeIntervalSince($0) }
        testLog("Player: \(item.title), first picture with \(aether != nil ? "AetherEngine" : cast != nil ? "the HDR player" : "VLC")\(took.map { String(format: " after %.1f s", $0) } ?? ""), \(memoryLeft) MB of memory left")
    }

    private func begin(at start: Int?, _ handed: Carried? = nil) {
        retry?.cancel()
        retry = nil
        asking?.cancel()
        asking = nil
        stream = nil
        version = 0
        leftSlow = false
        seeking?.cancel()
        dropGlide()
        seekTarget = nil
        attempt = 0
        seconds = start ?? 0
        duration = item.past.map { Int(min($0.end, Date()).timeIntervalSince($0.start)) } ?? 0
        base = 0
        paused = false
        hasPicture = Demo.isOn
        failure = nil
        audioTracks = []
        subtitleTracks = []
        chapters = []
        chapterNames = [:]
        speed = 1
        // The last channel's "HDR10" says nothing about this one.
        range = nil
        soundDelay = app.preferences.player.soundDelay
        textDelay = 0
        choseText = false
        chosenSound = nil
        chosenText = nil
        facts = []
        lastCount = nil
        rateKnown = false
        count = nil
        paceAt = nil
        cushion = 0
        stalls = []
        stops = 0
        skipsAether = false
        pickedEngine = nil
        aetherFailed = false
        aetherWorked = false
        described = false
        syncing?.cancel()
        syncing = nil
        syncNote = ""
        arrived = []
        verdict = nil
        checkingPicture?.cancel()
        checked = nil
        askedLighter = false
        fileMarks = EpisodeMarks()
        foundMarks = EpisodeMarks()
        asksMarks?.cancel()
        askedMarks = false
        declined = []
        skipped = []
        countFrom = nil
        offer = nil
        countdown = nil
        holding?.cancel()
        held = false
        asked = Date()
        took = nil
        if item.isLive { app.watched(item) }
        if item.isLive, wantsAether {
            // The guide's picture goes on as it is, unless the TV is to change its mode for the channel: that
            // takes opening it again.
            if !canMatch, let next = app.carried, next.engine != nil, next.matches(item), let found = app.collect(item) {
                adopt(found)
                return
            }
            // What the guide was playing ends here, because a plan may allow one stream only.
            if app.carries(item) { app.dropCarried() }
            open(at: nil)
            return
        }
        if let found = handed ?? (item.isLive ? app.collect(item) : nil) { goOn(with: found) } else { open(at: start) }
    }

    /// Picks up a channel the guide was already playing, or one that was left a moment ago.
    private func goOn(with found: Carried) {
        if found.item.id != item.id { queue[index] = found.item }
        let running = found.vlc === vlc
        if !running { vlc.stop(); found.dropPicture() }
        endCast()
        endAether()
        endRecording()
        recorder = found.recorder
        log = found.log
        place = found.place
        position = place.position
        buffering = true
        lastTime = -1
        lastMove = Date()
        openedAt = Date()
        steadySince = nil
        Trail.mark(.opening)
        guard running, !wantsHDR else {
            if running { vlc.stop(); found.local?.stop() }
            if let recorder { listen(to: recorder) } else { open(at: nil) }
            return
        }
        // Nothing stops: the same picture, on a bigger screen.
        local = found.local
        asked = nil
        hasPicture = vlc.hasVideoOut
        buffering = !hasPicture
        dressed = false
        captioned = false
        widened = false
        heard = false
        rescues = 0
        pictureAt = nil
        silentSounds = []
        spoke = false
    }

    /// Picks up the guide's AetherEngine with the channel running, without connecting again.
    private func adopt(_ found: Carried) {
        guard let player = found.engine else { open(at: nil); return }
        found.engine = nil
        if found.item.id != item.id { queue[index] = found.item }
        vlc.stop()
        endCast()
        endRecording()
        endAether()
        engine?.stop()
        engine = player
        buffering = true
        lastTime = -1
        lastMove = Date()
        openedAt = Date()
        steadySince = nil
        nudged = .distantPast
        Trail.mark(.opening)
        mount(player, Self.channelRisk(item, app.preferences.player))
        // The guide left it off, for its small picture.
        player.upscale(Self.level(item.upscale(app.preferences.player.upscale)))
        player.shift(sound: Double(soundDelay) / 1000)
        let status = player.status
        hasPicture = status.hasPicture
        buffering = !hasPicture
        if hasPicture { asked = nil }
    }

    /// Gives the running channel to the guide, so that leaving doesn't end it.
    func handOver() {
        guard !closed, !handedOver, item.isLive, failure == nil, !finished, !app.dozing, hasPicture, !Demo.isOn, retry == nil else { return }
        // Without the small picture in the guide nothing plays, or holds on to a stream, once the player is closed.
        guard app.preferences.preview else { return }
        #if os(tvOS)
        // AetherEngine goes over whole. Not where the TV may have changed its mode for it, which the guide shouldn't be left in.
        // A paused channel that can't be gone back in was let go of, and has nothing to hand over.
        if let aether, !canMatch, !paused || rewindable, app.leavesToGuide || app.page == .live {
            dropAim()
            if paused { paused = false; aether.play() }
            aether.choose(text: nil)
            aether.volume = 1
            let next = Carried(item, engine: aether)
            captions?.removeFromSuperview()
            captions = nil
            syncing?.cancel()
            if let risk { Trail.release(risk) }
            risk = nil
            self.aether = nil
            engine = nil
            onAether = false
            handedOver = true
            ticker?.cancel()
            waiting?.cancel()
            app.carry(next)
            return
        }
        #endif
        // Only the guide has a place for the picture. On any other page it would just be heard for a moment.
        let running = cast == nil && aether == nil && (app.leavesToGuide || app.page == .live)
        guard running || recorder != nil else { return }
        dropAim()
        if paused, rewindable { paused = false; if running { vlc.play() } }
        guard !paused else { return }
        let next = Carried(item, recorder: recorder, local: local, place: place, log: log, picture: running ? (vlc, surface) : nil)
        if running {
            vlc = VLCMediaPlayer()
            bands = nil
            surface = UIView()
            surface.backgroundColor = .black
        }
        handedOver = true
        ticker?.cancel()
        waiting?.cancel()
        recorder = nil
        local = nil
        app.carry(next)
    }

    /// True HDR is Apple's player's job, for the channels that have it.
    private var wantsHDR: Bool { pickedEngine == nil && app.preferences.hdr && attempt < 2 && HDRMemory.isHDR(item) ?? HDRMemory.hints(item) }

    private func open(at start: Int?) {
        guard !closed, !handedOver else { return }
        retry?.cancel()
        retry = nil
        buffering = true
        lastTime = -1
        lastMove = Date()
        openedAt = Date()
        steadySince = nil
        Trail.mark(.opening)
        if Demo.isOn {
            buffering = false
            if !item.isLive {
                seconds = 6491
                duration = 9807
                chapters = [0, 740, 1410, 2210, 2560, 2940, 3490, 3830, 4530, 5100, 5770, 6640, 7290, 7720, 8200, 8870]
            }
            return
        }
        if item.remote != nil { askServer(at: start); return }
        guard let url = app.streamURL(item, attempt: attempt, from: start ?? 0) else {
            halt()
            buffering = false
            failure = item.isRecording ? "This recording is gone. The Apple TV deletes files when it runs out of space." : "This stream's address isn't valid."
            return
        }
        vlc.stop() // Frees the provider's connection slot before asking for another.
        endCast()
        endRecording()
        if item.isStream { app.makeRoom(for: item) }
        // A recording may have the plan's only stream. Its own channel is then watched from what it writes down.
        if item.isLive, app.streamsLeft(item) < 1, let shared = app.recordings.feed(of: item) {
            endAether()
            shared.join()
            recorder = shared
            listen(to: shared)
            return
        }
        if let recording = app.recordingInTheWay(of: item) {
            endAether()
            buffering = false
            failure = "\(recording.title) is being recorded on \(recording.channel.title), and your plan has no stream to spare. You can stop it in Settings > TV Guide > Recordings."
            return
        }
        // A past show's address already begins at the minute that is asked for.
        if item.past != nil { base = (start ?? 0) / 60 * 60 }
        if wantsAether, beginAether(url, at: item.past == nil ? start : nil) { return }
        endAether()
        // After two failures the channel is played the plain way.
        if attempt < 2, app.canKeep(item, url), let recorder = LiveRecorder(url) {
            Trail.risk(.rewind, for: 20)
            self.recorder = recorder
            listen(to: recorder)
            return
        }
        run(url, at: item.past == nil ? start : nil)
    }

    /// A Jellyfin server says what there is to play. The best version first, then the next ones, and at last one it converts itself.
    private func askServer(at start: Int?) {
        vlc.stop()
        endCast()
        endRecording()
        // Going on to the next episode shouldn't have the TV change its mode twice.
        if wantsAether, let aether { aether.rest(); captions?.clear() } else { endAether() }
        asking?.cancel()
        let wanted = item, number = version, jelly = app.jelly, language = textLanguage
        asking = Task { [weak self] in
            let answer: Result<JellyfinHome.Stream?, Error>
            do { answer = .success(try await jelly.stream(wanted, version: number, language: language)) } catch { answer = .failure(error) }
            guard !Task.isCancelled, let self, !self.closed, self.item.id == wanted.id else { return }
            self.asking = nil
            self.openedAt = Date()
            self.lastMove = Date()
            switch answer {
            case .success(let found?):
                self.stream = found
                self.sourceSince = Date()
                testLog("Player: source \(number + 1) from the Jellyfin server\(found.converted ? ", converted" : "")")
                if self.wantsAether, self.beginAether(found.url, at: start) { return }
                self.endAether()
                self.run(found.url, at: start)
            case .success(nil):
                self.endAether()
                self.buffering = false
                self.failure = number == 0 ? "Your Jellyfin server has nothing to play for this title." : "None of the sources that Thor tried would play."
            case .failure(let error):
                if let known = error as? JellyfinError, known == .unreachable, self.attempt < 2 { self.reconnect(); return }
                self.endAether()
                self.buffering = false
                self.failure = error is CancellationError ? JellyfinError.unreachable.localizedDescription : error.localizedDescription
            }
        }
    }

    /// Loads the next subtitle file once the one before it has shown up in the list, which is how it gets its name.
    private func loadTexts() {
        guard !texts.isEmpty || loadingText != nil, dressed, let steadySince, Date().timeIntervalSince(steadySince) > 1 else { return }
        let ids = Set(subtitleTracks.map(\.id))
        if let wait = loadingText {
            if let new = ids.subtracting(wait.known).max() { textNames[new] = wait.name } else if Date().timeIntervalSince(wait.since) < 5 { return }
            loadingText = nil
        }
        guard !texts.isEmpty else { return }
        let one = texts.removeFirst()
        loadingText = (one.name, ids, Date())
        vlc.addPlaybackSlave(one.url, type: .subtitle, enforce: false)
    }

    /// Plays from a recording as soon as there is something in it.
    private func listen(to recorder: LiveRecorder) {
        waiting = Task { [weak self] in
            while recorder.state == .opening {
                try? await Task.sleep(for: .milliseconds(40))
                if Task.isCancelled { return }
            }
            guard let self, self.recorder === recorder else { return }
            switch recorder.state {
            case .unsuited:
                self.app.unkept.insert(self.item.id)
                self.open(at: nil)
            case .failed:
                self.endRecording()
                self.reconnect()
            default:
                if self.place.watched == 0 { self.play(from: 0, live: true) } else if self.place.atLive { self.goLive() } else { self.play(from: self.position) }
            }
        }
    }

    /// Starts one of the two players on an address, which may be the recording's.
    private func run(_ url: URL, at start: Int?, cache: Int? = nil) {
        if item.isLive, !url.isPieces, wantsHDR {
            beginCast(url, lead: cache)
            return
        }
        if castShown {
            // Back from HDR to what the TV does by itself.
            castShown = false
#if os(tvOS)
            screen?.preferredDisplayCriteria = nil
#endif
            screenRate = nil
        }
        let media = VLCMedia(url: url)
        media.addOption(":network-caching=\(cache ?? max(app.preferences.buffer.milliseconds, item.isLive ? 0 : 1500))")
        if local == nil { media.addOption(":http-reconnect") }
        if let start, start > 0 { media.addOption(":start-time=\(start)") }
        media.follow(app.preferences)
        // Before VLC opens the speakers.
        StereoSound.use(!item.isLive)
        if item.remote != nil {
            if let agent = stream?.source.headers["user-agent"] { media.addOption(":http-user-agent=\(agent)") }
            if let from = stream?.source.headers["referer"] { media.addOption(":http-referrer=\(from)") }
        }
        texts = item.remote != nil ? stream?.texts ?? [] : []
        textNames = [:]
        loadingText = nil
        vlc.media = media
        setMotion()
        // Before the first sound: each of these starts the sound anew when it changes, which was heard as a gap at the beginning.
        dressSound()
        heard = false
        rescues = 0
        pictureAt = nil
        silentSounds = []
        spoke = false
        vlc.play()
        paceAt = nil
        dressed = false
        captioned = false
        widened = false
    }

    // MARK: AetherEngine

    private var wantsAether: Bool {
        guard !skipsAether, !Demo.isOn else { return false }
        // What the server converts is the last resort, and made for any player.
        if !item.isLive, stream?.converted == true { return false }
        if let pickedEngine { return pickedEngine.usesAether }
        guard !EngineMemory.needsVLC(memory) else { return false }
        if Self.betterOnVLC(item, app.preferences.player, badges: item.remote != nil ? stream?.source.badges ?? [] : []) { return false }
        return (item.isLive ? app.preferences.engine : app.preferences.filmEngine).usesAether
    }

    /// A picture look is VLC's to do. HDR and Dolby Vision are worth more than that, and stay.
    private static func betterOnVLC(_ item: Playable, _ settings: PlayerSettings, badges: [String] = []) -> Bool {
        guard settings.wantsVLC, !(HDRMemory.isHDR(item) ?? HDRMemory.hints(item)) else { return false }
        return !badges.contains { $0.hasPrefix("HDR") || $0 == "HLG" || $0 == "Dolby Vision" }
    }

    /// What the server converts plays with VLC alone.
    var canSwitchEngine: Bool { !Demo.isOn && stream?.converted != true }

    /// To the other player, from the same place.
    func switchEngine() {
        guard canSwitchEngine else { return }
        let place = item.isLive ? nil : seekTarget ?? seconds
        if place != nil { save() }
        pickedEngine = onAether ? .vlc : .aether
        testLog("Player: \(onAether ? "VLC" : "AetherEngine") picked by hand")
        skipsAether = false
        retry?.cancel()
        retry = nil
        seeking?.cancel()
        dropGlide()
        seekTarget = nil
        paused = false
        attempt = 0
        hasPicture = false
        failure = nil
        // The two number sounds and subtitles differently.
        chosenSound = nil
        if let text = chosenText, text >= 0 { chosenText = nil; choseText = false }
        audioTracks = []
        subtitleTracks = []
        asked = Date()
        open(at: place)
    }

    /// What is playing, for EngineMemory.
    private var memory: String { stream.map { "\(item.id)|\($0.source.id)" } ?? item.id }

    /// False if the engine can't be had at all.
    private func beginAether(_ url: URL, at start: Int?) -> Bool {
        guard let player = engine ?? EnginePlayer() else { skipsAether = true; return false }
        let now = item.isLive ? Self.channelRisk(item, app.preferences.player) : Self.titleRisk(app.preferences.player)
        mount(player, now)
        player.volume = 1
        let settings = app.preferences.player
        var plan = Self.plan(item, app, matching: canMatch, soundDelay: soundDelay)
        if !item.isLive {
            plan.live = false
            plan.fullLayer = settings.fullLayer
            plan.lossless = settings.lossless
            plan.speakers = settings.speakers == .off ? nil : settings.speakers.rawValue
            // A receiver that gets the sound as it is can't turn it down for a voice.
            plan.passthrough = settings.passthrough && !settings.readAloud
            plan.start = start.flatMap { $0 > 0 ? Double($0) : nil }
            // How many streams there may be at once is about the provider's plan.
            if item.remote != nil { plan.alone = false }
            plan.headers = stream?.source.headers ?? [:]
            plan.texts = stream?.texts ?? []
        }
        player.open(url, plan)
        if speed != 1 { player.setRate(speed) }
        if textDelay != 0 { player.shift(text: Double(textDelay) / 1000) }
        return true
    }

    private func blame(_ now: Trail.Risk) {
        if let risk, risk != now { Trail.release(risk) }
        risk = now
        Trail.hold(now)
    }

    /// Puts the engine's picture and subtitles on the screen.
    private func mount(_ player: EnginePlayer, _ now: Trail.Risk) {
        blame(now)
        // Or it would hear that the TV has two channels.
        StereoSound.use(false)
        engine = player
        if aether == nil {
            aether = player
            #if os(iOS)
            player.pipAutomatic = UserDefaults.standard.object(forKey: "phonePip") as? Bool ?? true
            #endif
            player.view.frame = surface.bounds
            player.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            surface.addSubview(player.view)
            let words = CaptionView(player)
            words.frame = surface.bounds
            words.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            surface.addSubview(words)
            captions = words
        }
        captions?.lifted = controlsUp
        captions?.clear()
        captions?.readable = !item.isLive
        note(\.onAether, true)
        // From here on the engine tells the TV what is coming.
        castShown = false
        screenRate = nil
        upscaleAsked = item.upscale(app.preferences.player.upscale)
        upscaleLine = nil
        upscalePace = UpscalePace()
        dress()
        soundIsNew = true
        textIsNew = true
        captioned = false
    }

    /// How a channel is played, in the player and in the guide's small picture.
    static func plan(_ item: Playable, _ app: AppModel, matching: Bool, soundDelay: Int) -> EnginePlayer.Plan {
        let settings = app.preferences.player
        let codes = settings.language.codes?.split(separator: ",").map(String.init) ?? []
        var plan = EnginePlayer.Plan(rewind: app.preferences.rewind ? 3600 : nil, steady: app.preferences.buffer == .long,
                                     alone: !app.hasRoom(item), matching: matching, languages: codes, soundDelay: Double(soundDelay) / 1000)
        plan.agent = Agent.current
        plan.mix = mix(settings)
        plan.upscale = level(item.upscale(settings.upscale))
        plan.smooth = settings.smoothing != .off
        plan.lines = settings.pieces.height
        return plan
    }

    /// Whether AetherEngine is the one for this channel.
    static func usesAether(_ item: Playable, _ app: AppModel) -> Bool {
        app.preferences.engine.usesAether && !EngineMemory.needsVLC(item.id) && !betterOnVLC(item, app.preferences.player)
    }

    private static func level(_ one: PlayerSettings.Upscale) -> EnginePlayer.Upscale { EnginePlayer.Upscale(rawValue: one.step) ?? .off }

    /// What is blamed for a crash in a channel. With Upscale off, a crash that stays is AetherEngine's.
    static func channelRisk(_ item: Playable, _ s: PlayerSettings) -> Trail.Risk { item.upscale(s.upscale) == .off ? .aether : .upscale }

    /// What is blamed for a crash in a movie. The extras come first: with them off, a crash that stays is AetherEngine's.
    private static func titleRisk(_ s: PlayerSettings) -> Trail.Risk {
        if s.readAloud { return .readAloud }
        if s.passthrough { return .passthrough }
        if s.speakers != .off { return .speakers }
        return s.fullLayer ? .fullLayer : .aetherTitles
    }

    private static func mix(_ s: PlayerSettings) -> EnginePlayer.Mix {
        EnginePlayer.Mix(voices: s.voices.decibels, target: s.leveling.target, night: s.leveling == .night,
                         gain: s.loudness.decibels, bands: s.tone.bands?.map { Double($0) } ?? [])
    }

    /// Whether the Apple TV may switch the TV to what a channel is made in.
    private var canMatch: Bool {
#if os(tvOS)
        let window = surface.window ?? UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first
        guard let window, window.responds(to: Selector(("avDisplayManager"))) else { return false }
        return window.avDisplayManager.isDisplayCriteriaMatchingEnabled
#else
        return false
#endif
    }

    #if os(iOS)
    var pipActive: Bool { aether?.pipActive ?? false }
    var pipPossible: Bool { aether?.pipPossible ?? false }
    func togglePip() { aether?.togglePip() }

    /// The little window has a pause button of its own: what is pressed there counts as pressed here.
    private func followPip() {
        guard let aether, aether.pipActive else { pipState = nil; return }
        let state = aether.status.state
        defer { pipState = state }
        // Only from playing straight to paused or back: after a wait for the stream nobody pressed anything.
        if pipState == .playing, state == .paused, !paused { togglePause() }
        if pipState == .paused, state == .playing, paused { togglePause() }
    }

    /// For the test log: what the little window and the engine did while Thor was away.
    func logAway() {
        let now = "Away: window \(pipActive ? "open" : "closed"), \(aether.map { "\($0.status.state)" } ?? "VLC"), paused \(paused)"
        guard now != awayLine else { return }
        awayLine = now
        testLog(now)
        for one in aether?.notes.suffix(6) ?? [] { testLog("  \(one)") }
    }
    #endif

    private func endAether() {
        guard let aether else { return }
        self.aether = nil
        syncing?.cancel()
        syncing = nil
        syncNote = ""
        range = nil
        rewindable = false
        onAether = false
        aether.stop()
        aether.view.removeFromSuperview()
        // Whatever is being read aloud stops with it.
        captions?.clear()
        captions?.removeFromSuperview()
        captions = nil
        if let risk { Trail.release(risk) }
        risk = nil
    }

    private func follow(_ aether: EnginePlayer) {
        let status = aether.status
        guard status.hasPicture else { return }
        place.put(status.position, oldest: status.oldest, edge: status.edge, atLive: status.atEdge && !paused)
        note(\.rewindable, status.canRewind && app.preferences.rewind)
        note(\.position, place.position)
        note(\.edge, place.edge)
        note(\.oldest, place.oldest)
        if let aim, aim < oldest { self.aim = oldest; freeAim = oldest }
        let shown = app.preferences.bigPlays && rewindable ? log.shown(watched: place.watched, oldest: oldest) : []
        if shown != plays { plays = shown }
    }

    private func tick(_ aether: EnginePlayer) {
        let status = aether.status
        switch status.state {
        case .failed(let reason):
            lostAether(hung: false, reason)
        case .playing:
            lastMove = Date()
            note(\.buffering, false)
            if steadySince == nil { steadySince = Date(); Trail.mark(.watching) }
            if let steadySince, Date().timeIntervalSince(steadySince) > 15 { attempt = 0 }
            if !described, let steadySince, Date().timeIntervalSince(steadySince) > 5 { described = true; describe(status) }
            if let steadySince, Date().timeIntervalSince(steadySince) > 60, !aetherWorked { aetherWorked = true; EngineMemory.worked(memory) }
            pictured()
            note(\.range, status.range)
            captions?.hdr = status.range != nil
            followUpscale(aether, status)
            watchFlow(status)
            if status.height > 0 { app.saw(item, lines: status.height) }
#if os(tvOS)
            // Not in the first seconds, when a channel may still be settling.
            if item.isLive, item.past == nil, status.height >= 1000, let steadySince, Date().timeIntervalSince(steadySince) > 6 {
                let id = item.id
                detail.decided = { [weak self] in if let self, self.item.id == id { self.verdict = $0 } }
                detail.tick(aether, item, app)
            }
            // Measured over what was played, so it takes a while to mean something.
            if item.isLive, item.past == nil, status.height >= 700, flowNoted != item.id, let steadySince, Date().timeIntervalSince(steadySince) > 20,
               let flow = Flow(status) {
                flowNoted = item.id
                app.saw(item, flow: flow)
            }
#endif
            note(\.audioTracks, status.sounds.enumerated().map { i, sound in
                Track(id: Int32(sound.id), name: sound.language.flatMap { Locale.current.localizedString(forLanguageCode: $0) } ?? "Track \(i + 1)")
            })
            note(\.audioTrack, status.sound.map(Int32.init) ?? -1)
            pickSound(aether, status)
            readTexts(status)
            readFacts(status)
        case .paused:
            // Not by the viewer.
            aether.play()
            waitForAether()
        case .opening, .waiting, .ended:
            waitForAether()
        }
    }

    /// For the test log, live channels only: the buffer running dry or frames dropping, which is where a cut in the sound or a stutter begins.
    /// Not more than every 5 seconds, so that a bad minute doesn't fill the log.
    private func watchFlow(_ status: EnginePlayer.Status) {
        guard item.isLive, item.past == nil, Date().timeIntervalSince(flowAt) > 5 else { return }
        let dropped = status.dropped ?? 0
        if dropped < flowDropped { flowDropped = 0 }
        let low = (status.ahead ?? 1) < 0.4, many = dropped - flowDropped >= 10
        guard low || many else { return }
        flowAt = Date()
        flowDropped = dropped
        let ready = String(format: "%.1f", max(0, status.ahead ?? 0)), rate = String(format: "%.1f", status.rate ?? 0)
        testLog("Player: \(item.title), \(low ? "the buffer ran low" : "frames were dropped"), \(ready) s ready, \(dropped) dropped, \(rate) Mbit/s, \(memoryLeft) MB of memory left")
    }

    /// Once after opening: what the viewer had picked, or else the widest, where Settings says so.
    private func pickSound(_ aether: EnginePlayer, _ status: EnginePlayer.Status) {
        guard soundIsNew, !audioTracks.isEmpty else { return }
        soundIsNew = false
        recallSound()
        if let chosenSound, chosenSound != audioTrack, audioTracks.contains(where: { $0.id == chosenSound }) { aether.choose(sound: Int(chosenSound)) }
        if chosenSound == nil, app.preferences.player.surround,
           let wide = Surround.better(than: status.sound, in: status.sounds.filter { !$0.isCommentary }.map { Surround.Track(id: $0.id, language: $0.language, channels: $0.channels) }) {
            aether.choose(sound: wide)
        }
    }

    private func readTexts(_ status: EnginePlayer.Status) {
        func names(_ locale: Locale) -> [(id: Int32, name: String)] {
            status.texts.enumerated().map { i, one in
                let extras = [one.isForced ? "Forced" : nil, one.isForDeaf ? "SDH" : nil, one.isCommentary ? "Commentary" : nil].compactMap { $0 }
                return (id: Int32(one.id), name: TrackChoice.label(one.name, language: one.language, extras: extras, number: i + 1, locale: locale))
            }
        }
        // Which language to read them in.
        let heard = status.texts.first { $0.id == status.text }?.language
        captions?.tongue = heard.flatMap { code in
            PlayerSettings.Language.allCases.compactMap(\.codes).map { $0.split(separator: ",").map(String.init) }.first { $0.contains(code) }?.last
        } ?? heard
        let list = names(.current).map { Track(id: $0.id, name: $0.name) }
        note(\.subtitleTracks, list.isEmpty ? [] : [Track(id: -1, name: "Off")] + list)
        note(\.subtitleTrack, status.text.map(Int32.init) ?? -1)
        // Some channels only show later that they have any.
        guard !status.texts.isEmpty else { return }
        if textIsNew {
            textIsNew = false
            recallText()
            if let chosenText, chosenText != subtitleTrack, subtitleTracks.contains(where: { $0.id == chosenText }) { put(text: chosenText) }
        }
        guard !captioned, !choseText else { return }
        guard app.preferences.captions else {
            captioned = true
            let sound = status.sounds.first { $0.id == status.sound }?.language
            if let few = TrackChoice.forced(status.texts.map { TrackChoice.Text(id: Int32($0.id), language: $0.language, isForced: $0.isForced, isDefault: $0.isDefault) }, sound: sound) { put(text: few) }
            return
        }
        guard let best = TrackChoice.subtitles(names(Locale(identifier: "en_US")), textLanguage) else { return }
        captioned = true
        put(text: best)
    }

    // MARK: Movies and episodes with AetherEngine

    private func tick(film aether: EnginePlayer) {
        let status = aether.status
        // The engine needs to be able to jump, and VLC copes better with a source that can't.
        // A past show is never jumped in: it is asked for again from the new place, and its length is the guide's.
        let past = item.past != nil, place = (past ? Double(base) : 0) + status.position
        if status.canSeek == false, !past { lostFilm("the source can only be read from its beginning", forGood: true); return }
        switch status.state {
        case .failed(let reason):
            lostFilm(reason)
            return
        case .ended:
            filmEnded()
            return
        case .playing:
            lastMove = Date()
            note(\.buffering, false)
            if steadySince == nil { steadySince = Date(); Trail.mark(.watching) }
            let steady = Date().timeIntervalSince(steadySince ?? Date())
            if steady > 15 { attempt = 0 }
            if !described, steady > 5 {
                described = true
                describe(status)
                if app.preferences.player.showBadges { announce(status) }
            }
            offerLighter()
            if steady > 60, !aetherWorked { aetherWorked = true; EngineMemory.worked(memory) }
            if seekTarget == nil, status.position > 0 { note(\.seconds, Int(place)) }
            if status.duration > 0, !past { note(\.duration, Int(status.duration)) }
            if skipNotice() { return }
            pictured()
            tell(.playing)
            note(\.range, status.range)
            captions?.hdr = status.range != nil
            // So that it stays on AetherEngine next time, whatever is set for the picture.
            if status.range != nil { HDRMemory.note(item, true) }
            note(\.audioTracks, status.sounds.enumerated().map { i, sound in
                let kind = "\(StreamFacts.codec(named: sound.codec)) \(sound.isAtmos ? "Atmos" : StreamFacts.channels(sound.channels))"
                return Track(id: Int32(sound.id), name: TrackChoice.label(sound.name, language: sound.language, extras: [kind] + (sound.isCommentary ? ["Commentary"] : []), number: i + 1))
            })
            note(\.audioTrack, status.sound.map(Int32.init) ?? -1)
            pickSound(aether, status)
            readTexts(status)
            if chapters.isEmpty, status.chapters.count > 1 {
                let found = status.chapters.map { (name: $0.name, start: Int($0.start)) }
                chapters = found.map(\.start).sorted()
                chapterNames = Dictionary(found.map { ($0.start, $0.name) }) { a, _ in a }
                fileMarks = EpisodeMarks.chapters(found)
            }
            // Some servers have to go looking for the next episode first.
            if let next, next.remote != nil, duration > 0, duration - seconds < 150 { app.jelly.prepare(next) }
            let current = item.id
            lookAhead()
            // It went on to the next episode.
            guard item.id == current else { return }
            readFacts(status)
        case .paused:
            // Not by the viewer. At the very end, playing on would start it from the beginning.
            if duration > 0, place > Double(duration) - 1.5 { filmEnded(); return }
            aether.play()
            waitForFilm()
        case .opening, .waiting:
            waitForFilm()
        }
        if Date().timeIntervalSince(lastSave) > 15 { save() }
    }

    private func filmEnded() {
        guard !finished else { return }
        if duration > 0, Double(seconds) > Double(duration) * 0.95 { advance() } else { lostFilm("it ended after \(seconds) of \(duration) s") }
    }

    private func waitForFilm() {
        let still = Date().timeIntervalSince(lastMove)
        if still > 1.5 {
            note(\.buffering, true)
            if steadySince != nil, hasPicture { stops += 1; stalls.append(Date()) }
            steadySince = nil
        }
        if still > max(30, patience) { lostFilm("nothing came for \(Int(still)) s") }
    }

    /// One more try for a film that was playing. After that VLC goes on from the same place, and only if that fails too comes the next source.
    private func lostFilm(_ reason: String, forGood: Bool = false) {
        let again = !forGood && attempt == 0 && hasPicture, place = seekTarget ?? seconds
        testLog("Player: AetherEngine stopped at \(place) s: \(reason). \(again ? "Once more" : "VLC takes over")")
        for one in aether?.notes.suffix(12) ?? [] { testLog("  \(one)") }
        if again {
            attempt = 1
            open(at: place)
            return
        }
        skipsAether = true
        aetherFailed = !aetherWorked
        // The two number sounds and subtitles differently.
        chosenSound = nil
        if let picked = chosenText, picked >= 0 { chosenText = nil; choseText = false }
        audioTracks = []
        subtitleTracks = []
        attempt = 0
        let isFresh = !hasPicture
        // So that a source VLC can't play either gives way to the next one.
        hasPicture = false
        // The address was only just given.
        guard isFresh, item.remote != nil, let stream else { open(at: place); return }
        endAether()
        buffering = true
        lastTime = -1
        lastMove = Date()
        openedAt = Date()
        steadySince = nil
        run(stream.url, at: place)
    }

    private func waitForAether() {
        let still = Date().timeIntervalSince(lastMove)
        if still > 1.5 {
            note(\.buffering, true)
            if steadySince != nil, hasPicture { stops += 1; testLog("Player: \(item.title), the picture stood still") }
            steadySince = nil
        }
        // The provider stopped sending without hanging up. By itself the engine would wait 20 seconds for more.
        if still > 2, hasPicture, let aether, Date().timeIntervalSince(nudged) > 6, aether.renew(ifSilentFor: 4) {
            nudged = Date()
            testLog("Player: \(item.title) went silent, asking for it again")
        }
        // Opening takes it a little longer than VLC, and a TV that changes its mode adds to that.
        if still > (hasPicture ? patience : 15) { lostAether(hung: true, "nothing came for \(Int(still)) s") }
    }

    /// One more try for a channel that refused, or that was playing until now. After that it is VLC's turn.
    private func lostAether(hung: Bool, _ reason: String) {
        let again = attempt == 0 && (hasPicture || !hung)
        testLog("Player: \(item.title), AetherEngine stopped: \(reason). \(again ? "Once more" : "VLC takes over")")
        for one in aether?.notes.suffix(12) ?? [] { testLog("  \(one)") }
        if again { reconnect(); return }
        skipsAether = true
        aetherFailed = !aetherWorked
        // The two number a channel's sounds differently.
        chosenSound = nil
        attempt = 0
        dropAim()
        open(at: nil)
    }

    private func describe(_ status: EnginePlayer.Status) {
        var words = [status.native ? "Apple's decoders" : "the engine's decoders"]
        words.append("\(status.width)x\(status.height)\(status.interlaced ? "i" : "") \(status.codec ?? "?") \(status.range ?? "SDR")")
        words.append("\(Int((status.frames ?? 0).rounded())) pictures a second")
        if let sound = status.sounds.first(where: { $0.id == status.sound }) {
            words.append("sound \(sound.codec) \(sound.channels)\(sound.isAtmos ? " Atmos" : "")")
        } else { words.append("no sound") }
        if let way = status.soundWay { words.append("by \(way)") }
        let session = AVAudioSession.sharedInstance()
        words.append("\(session.outputNumberOfChannels) of \(session.maximumOutputNumberOfChannels) channels to the TV")
        words.append(item.isLive ? "rewind \(status.canRewind ? "yes" : "no")" : "\(status.texts.count) subtitles, \(status.chapters.count) chapters")
        words.append("\(status.dropped ?? 0) dropped")
        testLog("Player: " + words.joined(separator: ", "))
    }

    private func readFacts(_ status: EnginePlayer.Status) {
        guard showsFacts else { return }
        if let lastCount, Date().timeIntervalSince(lastCount.at) < 2 { return }
        var found: [(name: String, value: String)] = [("Engine", status.native ? "AetherEngine, Apple" : "AetherEngine")]
        if let took { found.append(("Start", String(format: "%.1f s", took))) }
        if status.height > 0 { found.append(("Picture", "\(status.width) × \(status.height)\(status.interlaced ? "i" : "")")) }
        if let runs = status.upscale { found.append(("Upscale", runs == .off ? "Only scaled up" : PlayerSettings.Upscale(step: runs.rawValue).name)) }
        if let codec = status.codec { found.append(("Video", [StreamFacts.codec(named: codec), status.range].compactMap { $0 }.joined(separator: ", "))) }
        if let sound = status.sounds.first(where: { $0.id == status.sound }) {
            found.append(("Sound", "\(StreamFacts.codec(named: sound.codec)), \(sound.isAtmos ? "Atmos" : StreamFacts.channels(sound.channels))"))
        }
        if let frames = status.frames, frames > 0 { found.append(("Frames", "\(Int(frames.rounded())) per second")) }
        if let rate = status.rate, rate > 0 { found.append(("Speed", String(format: "%.1f Mbps", rate))) }
        if let stream, item.remote != nil { found.append(("Version", String(stream.source.name.prefix(60)))) }
        if let ahead = status.ahead { found.append(("Buffer", String(format: "%.1f s", max(0, ahead)))) }
        found.append(("Stalls", "\(stops)"))
        if let dropped = status.dropped { found.append(("Dropped", "\(dropped) frames")) }
        facts = found
        lastCount = (Date(), 0, 0)
    }

    // MARK: HDR

    private func beginCast(_ url: URL, lead: Int?) {
        Trail.risk(.hdr, for: 30)
        Trail.mark(.hdr)
        let codes = app.preferences.player.language.codes?.split(separator: ",").map(String.init) ?? []
        let player = BroadcastPlayer(lead: max(1, Double(lead ?? app.preferences.buffer.milliseconds) / 1000), languages: codes, surround: app.preferences.player.surround)
        player.view.frame = surface.bounds
        player.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        surface.addSubview(player.view)
        cast = player
        dress()
        if soundDelay != 0 { player.shift(sound: soundDelay) }
        player.open(url)
    }

    private func endCast() {
        guard let cast else { return }
        self.cast = nil
        range = nil
        cast.stop()
        cast.view.removeFromSuperview()
    }

    private func tick(_ cast: BroadcastPlayer) {
        let status = cast.status
        switch status.state {
        case .unsuited:
            HDRMemory.note(item, false)
            if recorder != nil { play(from: position, live: place.atLive) } else { open(at: nil) }
            return
        case .failed:
            endCast()
            reconnect()
            return
        case .playing:
            lastMove = Date()
            note(\.buffering, false)
            if steadySince == nil { steadySince = Date(); HDRMemory.note(item, true) }
            if let steadySince, Date().timeIntervalSince(steadySince) > 15 { attempt = 0 }
            pictured()
            note(\.range, status.range)
            captions?.hdr = status.range != nil
            if let format = status.format { app.saw(item, lines: Int(CMVideoFormatDescriptionGetDimensions(format).height)) }
            note(\.audioTracks, status.sounds.enumerated().map { i, track in
                Track(id: Int32(track.pid), name: track.language.flatMap { Locale.current.localizedString(forLanguageCode: $0) } ?? "Track \(i + 1)")
            })
            note(\.subtitleTracks, [])
            note(\.audioTrack, status.sound.map(Int32.init) ?? -1)
            if let chosenSound, chosenSound != audioTrack, audioTracks.contains(where: { $0.id == chosenSound }) { cast.choose(sound: Int(chosenSound)) }
            if !castShown, let format = status.format, let frames = status.frames { castShown = true; show(format, frames) }
            readFacts(status)
        case .opening, .stalled:
            let still = Date().timeIntervalSince(lastMove)
            if still > 1.5 { note(\.buffering, true); steadySince = nil }
            nudge(still)
            if still > patience { endCast(); reconnect(hung: true) }
        }
    }

    /// Tells the TV what is coming, which is when it says "HDR" or "Dolby Vision".
    private func show(_ format: CMFormatDescription, _ frames: Double) {
#if os(tvOS)
        guard let window = surface.window, window.responds(to: Selector(("avDisplayManager"))) else { return }
        let screen = window.avDisplayManager
        guard screen.isDisplayCriteriaMatchingEnabled else { return }
        let rate = ScreenRate.fitting(frames) ?? 59.94
        screen.preferredDisplayCriteria = AVDisplayCriteria(refreshRate: rate, formatDescription: format)
        self.screen = screen
        screenRate = rate
#endif
    }

    /// Some channels are HDR without saying so in their name: ten bits per colour give it away.
    private func looksHDR() -> Bool {
        guard item.isLive, app.preferences.hdr, HDRMemory.isHDR(item) == nil, let media = vlc.media else { return false }
        return media.tracksInformation.compactMap { $0 as? [String: Any] }.contains { track in
            (track[VLCMediaTracksInformationCodec] as? NSNumber).map { StreamFacts.codec($0.uint32Value) } == "HEVC"
                && (track[VLCMediaTracksInformationCodecProfile] as? NSNumber)?.intValue == 2
        }
    }

    private func readFacts(_ status: BroadcastPlayer.Status) {
        guard showsFacts else { return }
        if let lastCount, Date().timeIntervalSince(lastCount.at) < 2 { return }
        var found: [(name: String, value: String)] = []
        if let format = status.format {
            let size = CMVideoFormatDescriptionGetDimensions(format)
            found.append(("Picture", "\(size.width) × \(size.height)"))
        }
        found.append(("Video", "HEVC, \(status.range ?? "HDR")"))
        if let sound = status.soundFormat {
            let name = sound.codec == .aac ? "AAC" : sound.codec == .ac3 ? "Dolby Digital" : "Dolby Digital Plus"
            found.append(("Sound", "\(name), \(StreamFacts.channels(sound.channels))"))
        }
        if let frames = status.frames { found.append(("Frames", "\(Int(frames.rounded())) per second")) }
        let bytes = Int32(truncatingIfNeeded: status.bytes)
        if let last = lastCount, let rate = StreamFacts.rate(bytes: Int(bytes &- last.bytes), over: Date().timeIntervalSince(last.at)) { found.append(("Speed", rate)) }
        if let screenRate { found.append(("Screen", "\(String(format: "%g", Double(screenRate))) Hz")) }
        found.append(("Dropped", "\(status.damaged) frames"))
        facts = found
        lastCount = (Date(), bytes, 0)
    }

    // MARK: Frame rate

    /// Asks the TV for the stream's own rate, so movement stays even. Does nothing unless Match Content is on for the Apple TV.
    private func matchScreen() {
#if os(tvOS)
        guard !rateKnown, app.preferences.matchRate, vlc.hasVideoOut, let media = vlc.media else { return }
        let video = media.tracksInformation.compactMap { $0 as? [String: Any] }
            .first { $0[VLCMediaTracksInformationType] as? String == VLCMediaTracksInformationTypeVideo }
        let top = (video?[VLCMediaTracksInformationFrameRate] as? NSNumber)?.doubleValue ?? 0
        let bottom = (video?[VLCMediaTracksInformationFrameRateDenominator] as? NSNumber)?.doubleValue ?? 0
        if bottom > 0, let rate = ScreenRate.fitting(top / bottom) {
            rateKnown = true
            show(at: rate)
            return
        }
        // Some streams don't say. Count for a while, starting over whenever pictures were dropped.
        let stats = media.statistics, now = Date()
        guard let count, stats.lostPictures == count.lost, !buffering else { self.count = (now, stats.displayedPictures, stats.lostPictures); return }
        let gone = now.timeIntervalSince(count.at)
        guard gone > 10 else { return }
        rateKnown = true
        guard let rate = ScreenRate.counted(Double(stats.displayedPictures - count.shown) / gone) else { return }
        // A guess isn't worth a black moment when the TV is already there.
        if screenRate == nil, let window = surface.window, window.screen.maximumFramesPerSecond == Int(rate.rounded()) { return }
        show(at: rate)
#endif
    }

    private func show(at rate: Float) {
#if os(tvOS)
        guard rate != screenRate, let window = surface.window else { return }
        // Noted before anything is asked of the TV, so a crash here is blamed on the right thing.
        Trail.risk(.frameRate, for: 10)
        // Only there when AVKit is loaded.
        guard window.responds(to: Selector(("avDisplayManager"))) else { return }
        let screen = window.avDisplayManager
        guard screen.isDisplayCriteriaMatchingEnabled else { return }
        // VLC draws in the ordinary color range, so that is what the TV is told.
        let colors: [CFString: Any] = [
            kCMFormatDescriptionExtension_ColorPrimaries: kCMFormatDescriptionColorPrimaries_ITU_R_709_2,
            kCMFormatDescriptionExtension_TransferFunction: kCMFormatDescriptionTransferFunction_ITU_R_709_2,
            kCMFormatDescriptionExtension_YCbCrMatrix: kCMFormatDescriptionYCbCrMatrix_ITU_R_709_2,
        ]
        var format: CMVideoFormatDescription?
        CMVideoFormatDescriptionCreate(allocator: kCFAllocatorDefault, codecType: kCMVideoCodecType_H264, width: 1920, height: 1080,
                                       extensions: colors as CFDictionary, formatDescriptionOut: &format)
        guard let format else { return }
        Trail.mark(.frameRate)
        Trail.mark(.watching, after: 10)
        screen.preferredDisplayCriteria = AVDisplayCriteria(refreshRate: rate, formatDescription: format)
        self.screen = screen
        screenRate = rate
        if !item.isLive { hold(for: screen) }
#endif
    }

#if os(tvOS)
    /// The TV is black and silent while it changes its mode. A film waits for that, rather than starting unseen and unheard.
    private func hold(for screen: AVDisplayManager) {
        holding?.cancel()
        held = false
        holding = Task { [weak self] in
            // It takes a moment until it says so.
            for _ in 0..<12 where !screen.isDisplayModeSwitchInProgress { try? await Task.sleep(for: .milliseconds(30)) }
            guard screen.isDisplayModeSwitchInProgress, !Task.isCancelled, let self, !self.closed, !self.paused, self.vlc.isPlaying else { return }
            self.held = true
            self.vlc.pause()
            for _ in 0..<60 where screen.isDisplayModeSwitchInProgress { try? await Task.sleep(for: .milliseconds(100)) }
            // Speakers are back a little later than the picture.
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled, !self.closed, self.held else { return }
            self.held = false
            self.lastMove = Date()
            self.vlc.play()
        }
    }
#endif

    // MARK: Picture and sound

    /// Tone and volume. Left alone where nothing has changed.
    private func dressSound() {
        let s = app.preferences.player
        if s.bands != bands {
            bands = s.bands
            if let wanted = s.bands {
                let equalizer = VLCAudioEqualizer()
                equalizer.preAmplification = 12 // What VLC itself uses for an unchanged volume.
                for (band, gain) in zip(equalizer.bands, wanted) { band.amplification = gain }
                vlc.equalizer = equalizer
            } else { vlc.equalizer = nil }
        }
        let audio: VLCAudio? = vlc.audio
        if let audio, audio.volume != s.loudness.volume { audio.volume = s.loudness.volume }
    }

    /// The picture runs, and VLC hasn't played any sound: picking the track again starts it. Also notes when it was first heard,
    /// because nobody can look over the viewer's shoulder.
    private func listenForSound() {
        guard !heard, hasPicture, !audioTracks.isEmpty, let stats = vlc.media?.statistics, stats.displayedPictures > 0 else { return }
        let since = pictureAt ?? Date()
        pictureAt = since
        let silent = Date().timeIntervalSince(since)
        if stats.playedAudioBuffers > 0 {
            heard = true
            testLog(String(format: "Player: first sound %.1f s after the picture, started again %d times", silent, rescues))
            noteSound()
            return
        }
        // Starting it again didn't help, so it is the sound itself.
        if rescues > 0, silent > 3, leaveSound("nothing was heard") { return }
        if rescues == 2, silent > 5 {
            rescues = 3
            testLog("Player: still no sound")
            silentSounds.insert(vlc.currentAudioTrackIndex)
            noteSound()
        }
        guard rescues < 2, silent > 1.2 * Double(rescues + 1), (chosenSound ?? 0) >= 0, let first = audioTracks.first(where: { $0.id >= 0 }) else { return }
        rescues += 1
        testLog("Player: no sound yet, starting it again")
        try? AVAudioSession.sharedInstance().setActive(true)
        let now = vlc.currentAudioTrackIndex, wanted = now >= 0 ? now : first.id
        vlc.currentAudioTrackIndex = -1
        vlc.currentAudioTrackIndex = wanted
    }

    private func sounds() -> [TrackChoice.Sound] {
        (vlc.media?.tracksInformation ?? []).compactMap { $0 as? [String: Any] }.compactMap { track in
            guard track[VLCMediaTracksInformationType] as? String == VLCMediaTracksInformationTypeAudio, let id = (track[VLCMediaTracksInformationId] as? NSNumber)?.int32Value else { return nil }
            return TrackChoice.Sound(id: id, name: audioTracks.first { $0.id == id }?.name ?? "", language: track[VLCMediaTracksInformationLanguage] as? String,
                                     codec: StreamFacts.codec((track[VLCMediaTracksInformationCodec] as? NSNumber)?.uint32Value ?? 0))
        }
    }

    /// Goes from a sound that can't be heard to one that can. False if there is none in the same language.
    private func leaveSound(_ reason: String) -> Bool {
        let now = vlc.currentAudioTrackIndex, all = sounds()
        guard let next = TrackChoice.audible(insteadOf: now, in: all, silent: silentSounds) else { return false }
        silentSounds.insert(now)
        let codec = { (id: Int32) in all.first { $0.id == id }?.codec ?? "?" }
        testLog("Player: left sound \(now), \(codec(now)): \(reason). Now \(next), \(codec(next))")
        vlc.currentAudioTrackIndex = next
        audioTrack = next
        if chosenSound != nil { chosenSound = next }
        heard = false
        rescues = 0
        pictureAt = nil
        return true
    }

    /// Without waiting for the silence, also when the viewer picks such a sound by hand.
    private func avoidSilence() {
        guard audioTracks.count > 1, let now = sounds().first(where: { $0.id == vlc.currentAudioTrackIndex }), TrackChoice.isMute(now.codec) else { return }
        _ = leaveSound("VLC can't play it")
    }

    /// Buffers that were played can still be silent, so the log says what they were and where they went.
    private func noteSound() {
        let session = AVAudioSession.sharedInstance()
        let all = (vlc.media?.tracksInformation ?? []).compactMap { $0 as? [String: Any] }
        let track = all.first { ($0[VLCMediaTracksInformationId] as? NSNumber)?.int32Value == vlc.currentAudioTrackIndex }
        let codec = StreamFacts.codec((track?[VLCMediaTracksInformationCodec] as? NSNumber)?.uint32Value ?? 0)
        let channels = (track?[VLCMediaTracksInformationAudioChannelsNumber] as? NSNumber)?.intValue ?? 0
        let audio: VLCAudio? = vlc.audio
        testLog("Player: sound \(codec), \(channels) channels in the file, \(session.outputNumberOfChannels) of \(session.maximumOutputNumberOfChannels) to the TV, volume \(audio?.volume ?? -1), muted \(audio?.isMuted ?? false), track \(vlc.currentAudioTrackIndex) of \(audioTracks.count)")
    }

    /// Puts the player's settings to work. Some only take hold once there is a picture, so this runs then too.
    func dress() {
        guard !Demo.isOn else { return }
        let s = app.preferences.player
        if let aether {
            aether.shape(s.shape == .fill ? .resizeAspectFill : s.shape == .stretch ? .resize : .resizeAspect)
            aether.mix(Self.mix(s))
            captions?.dress(s)
            if item.upscale(s.upscale) != upscaleAsked { changeUpscale(aether, item.upscale(s.upscale)) }
            return
        }
        if let cast {
            cast.shape(s.shape == .fill ? .resizeAspectFill : s.shape == .stretch ? .resize : .resizeAspect)
            return
        }
        Self.with(s.shape.crop) { vlc.videoCropGeometry = $0 }
        Self.with(s.shape.aspect) { vlc.videoAspectRatio = $0 }

        let filter = vlc.adjustFilter
        if s.isTuned || filter.isEnabled {
            let v = s.tuning
            filter.contrast.value = NSNumber(value: v.contrast)
            filter.brightness.value = NSNumber(value: v.brightness)
            filter.saturation.value = NSNumber(value: v.saturation)
            filter.gamma.value = NSNumber(value: v.gamma)
            filter.isEnabled = s.isTuned
        }
        setMotion()

        dressSound()

        // Not in VLCKit's public header; VLC's own iPhone app sets it the same way.
        let size = Selector(("setTextRendererFontSize:"))
        if vlc.responds(to: size) { vlc.perform(size, with: NSNumber(value: s.textSize.lines)) }
        let color = Selector(("setTextRendererFontColor:")), bold = Selector(("setTextRendererFontForceBold:"))
        if vlc.responds(to: color) { vlc.perform(color, with: NSNumber(value: s.textStyle.color)) }
        if vlc.responds(to: bold) { vlc.perform(bold, with: NSNumber(value: s.textStyle.isBold)) }
    }

    /// Another level was picked. Between levels, and back to off, it changes from one picture to the next, so that they can be compared.
    /// A channel that was opened without it has to be opened again once: that decides who decodes it.
    private func changeUpscale(_ aether: EnginePlayer, _ next: PlayerSettings.Upscale) {
        upscaleAsked = next
        upscalePace = UpscalePace()
        let status = aether.status
        guard next != .off, !aether.canUpscale, retry == nil, failure == nil,
              refusal(status) == nil else {
            // The guide may have opened it before Upscale was on.
            blame(Self.channelRisk(item, app.preferences.player))
            aether.upscale(Self.level(next), again: true)
            return
        }
        testLog("Player: opening \(item.title) again, for upscale \(next.name)")
        dropAim()
        paused = false
        hasPicture = false
        asked = Date()
        open(at: nil)
    }

    /// Why this channel is left as it is, if it is.
    private func refusal(_ status: EnginePlayer.Status) -> String? {
        // Apple's decoders alone play Dolby Atmos, and only while nothing is done to the sound.
        let atmos = status.native && Self.mix(app.preferences.player) == EnginePlayer.Mix()
            && status.sounds.first { $0.id == status.sound }?.isAtmos == true
        return PlayerSettings.Upscale.refusal(onAether: true, range: status.range, width: status.width, lines: status.height, atmos: atmos)
    }

    /// Read on every tick while it plays: says what Upscale comes to here, and does with less where the picture can't keep up.
    private func followUpscale(_ aether: EnginePlayer, _ status: EnginePlayer.Status) {
        typealias Upscale = PlayerSettings.Upscale
        let steady = steadySince.map { Date().timeIntervalSince($0) } ?? 0, runs = status.upscale?.rawValue
        let why = refusal(status)
        note(\.upscaleNote, Upscale.words(asked: upscaleAsked, running: runs, refusal: why, settled: steady > 8, restarts: !aether.canUpscale))
        for one in aether.upscaleNews() { testLog("Player: \(one)") }
        let now = runs.map { $0 == 0 ? "only scaled up" : Upscale(step: $0).name } ?? why ?? "not running"
        let line = "Player: upscale \(now), set to \(upscaleAsked.name), \(status.width)x\(status.height)\(status.interlaced ? "i" : "")"
        // Nothing for those who don't use it, and nothing while it is still starting.
        if line != upscaleLine, runs != nil || steady > 8, upscaleAsked != .off || upscaleLine != nil {
            upscaleLine = line
            testLog(line)
        }
        guard let runs, steady > 5 else { upscalePace = UpscalePace(); return }
        guard upscalePace.falls(at: Date().timeIntervalSinceReferenceDate, dropped: status.dropped, frames: status.frames) else { return }
        // Only for this channel. The next one starts at what is set.
        let lower = Upscale(step: runs).lower
        testLog("Player: pictures are being left out, upscale goes down to \(lower.name)")
        aether.upscale(Self.level(lower))
    }

    /// Left alone, VLC makes one picture out of the two halves that 1080i sends, which halves the movement: 30 pictures a second
    /// where the broadcast has 60. Fast sports show it most. Both filters here make a whole picture of every half. The first one
    /// looks at the pictures around it and stays sharp, the second is far less work.
    private func setMotion() {
        let filter = Self.plainMotion || ProcessInfo.processInfo.activeProcessorCount < 5 ? "linear" : "yadif2x"
        let smoothing = app.preferences.player.smoothing, wanted = "\(smoothing.rawValue) \(filter)"
        // Telling it again would start the filter anew.
        guard motion != wanted else { return }
        motion = wanted
        switch smoothing {
        case .automatic: vlc.setDeinterlace(.auto, withFilter: filter)
        case .on: vlc.setDeinterlace(.on, withFilter: filter)
        case .off: vlc.setDeinterlaceFilter(nil)
        }
    }

    /// Steps down to the lighter filter when pictures are being left out, three times five seconds in a row.
    private func keepPace() {
        guard !Self.plainMotion, app.preferences.player.smoothing != .off, let stats = vlc.media?.statistics else { return }
        let now = Date()
        guard let before = paceAt, !buffering else { paceAt = (now, stats.displayedPictures, stats.lostPictures); slips = 0; return }
        guard now.timeIntervalSince(before.at) >= 5 else { return }
        let shown = Double(stats.displayedPictures - before.shown), lost = Double(stats.lostPictures - before.lost)
        paceAt = (now, stats.displayedPictures, stats.lostPictures)
        slips = shown >= 0 && lost > max(10, (shown + lost) * 0.06) ? slips + 1 : 0
        guard slips >= 3 else { return }
        Self.plainMotion = true
        setMotion()
    }

    private static func with(_ text: String?, _ use: (UnsafeMutablePointer<CChar>?) -> Void) {
        guard let text else { use(nil); return }
        text.withCString { use(UnsafeMutablePointer(mutating: $0)) }
    }

    private func readFacts() {
        guard showsFacts, let media = vlc.media else { return }
        if let lastCount, Date().timeIntervalSince(lastCount.at) < 2 { return }
        var found: [(name: String, value: String)] = [("Engine", "VLC")]
        if let took { found.append(("Start", String(format: "%.1f s", took))) }
        let tracks = media.tracksInformation.compactMap { $0 as? [String: Any] }
        func number(_ track: [String: Any], _ key: String) -> Int { (track[key] as? NSNumber)?.intValue ?? 0 }
        func codec(_ track: [String: Any]) -> String { StreamFacts.codec((track[VLCMediaTracksInformationCodec] as? NSNumber)?.uint32Value ?? 0) }
        let stats = media.statistics, now = Date()

        let size = vlc.videoSize
        if size.height > 0 { found.append(("Picture", "\(Int(size.width)) × \(Int(size.height))")) }
        if let video = tracks.first(where: { $0[VLCMediaTracksInformationType] as? String == VLCMediaTracksInformationTypeVideo }) {
            found.append(("Video", codec(video)))
        }
        if let audio = tracks.first(where: { $0[VLCMediaTracksInformationType] as? String == VLCMediaTracksInformationTypeAudio
            && number($0, VLCMediaTracksInformationId) == Int(vlc.currentAudioTrackIndex) }) {
            found.append(("Sound", "\(codec(audio)), \(StreamFacts.channels(number(audio, VLCMediaTracksInformationAudioChannelsNumber)))"))
        }
        if let last = lastCount {
            let gone = now.timeIntervalSince(last.at)
            if gone > 0, stats.displayedPictures > last.pictures {
                found.append(("Frames", "\(Int((Double(stats.displayedPictures - last.pictures) / gone).rounded())) per second"))
            }
            if let rate = StreamFacts.rate(bytes: Int(stats.readBytes &- last.bytes), over: gone) { found.append(("Speed", rate)) }
        }
        if let screenRate { found.append(("Screen", "\(String(format: "%g", Double(screenRate))) Hz")) }
        if let recorder, local != nil, place.atLive { found.append(("Buffer", String(format: "%.1f s", max(0, recorder.buffer.status.end - place.position)))) }
        if item.isLive { found.append(("Stalls", "\(stops)")) }
        if let stream, item.remote != nil { found.append(("Version", stream.converted ? "Converted by the server" : String(stream.source.name.prefix(60)))) }
        found.append(("Dropped", "\(stats.lostPictures) frames"))
        facts = found
        lastCount = (now, stats.readBytes, stats.displayedPictures)
    }

    private func tick() {
        // One more tick can come after closing. It must not bring the stream back.
        guard !closed, !finished else { return }
        if let sleepAt, Date() > sleepAt { app.doze(); finished = true; return }
        let idle = app.preferences.idleHours
        if idle > 0, !paused, Date().timeIntervalSince(touched) > Double(idle) * 3600 { app.doze(); finished = true; return }
        guard !Demo.isOn, failure == nil else { return }
        follow()
        // A pause that came before there was anything to pause.
        if paused, rewindable || !item.isLive, cast == nil, vlc.isPlaying { vlc.pause() }
        #if os(iOS)
        followPip()
        #endif
        if paused, !item.isLive, asking == nil, let aether, aether.status.state == .playing { aether.pause() }
        guard !paused, retry == nil, asking == nil else { return }
        if tooSlow { nextSource(); return }
        if let aether { if item.isLive { tick(aether) } else { tick(film: aether) }; return }
        if recorder != nil, local == nil {
            // Still waiting for the channel to answer.
            if Date().timeIntervalSince(openedAt) > patience { reconnect(hung: true) }
            return
        }
        if let cast { tick(cast); return }
        // Standing still on purpose, until the TV has changed its mode.
        if held { lastMove = Date(); return }
        // VLC can still report the previous stream's ending just after a new one is opened.
        let settled = Date().timeIntervalSince(openedAt) > 1.5
        switch vlc.state {
        case .ended where settled:
            let nearEnd = duration > 0 && Double(seconds) > Double(duration) * 0.95
            if item.isLive || !nearEnd { reconnect() } else { advance() }
            return
        case .error where settled:
            testLog("Player: VLC reports an error, live \(item.isLive)")
            reconnect()
            return
        default:
            break
        }

        let time = vlc.time.intValue
        if time != lastTime, vlc.isPlaying {
            lastTime = time
            lastMove = Date()
            note(\.buffering, false)
            if steadySince == nil { steadySince = Date() }
            if let steadySince, Date().timeIntervalSince(steadySince) > 15 { attempt = 0 }
            if seekTarget == nil, time > 0 { note(\.seconds, base + Int(time / 1000)) }
            if item.past == nil, let length = vlc.media?.length.intValue, length > 0 { note(\.duration, Int(length / 1000)) }
            if skipNotice() { return }
            tell(.playing)
            // Radio never has a picture.
            if !hasPicture, vlc.hasVideoOut || Date().timeIntervalSince(steadySince ?? Date()) > 3 { pictured() }
            // VLC plays what AetherEngine couldn't, so the channel wasn't simply down.
            if aetherFailed, let steadySince, Date().timeIntervalSince(steadySince) > 5 { aetherFailed = false; EngineMemory.failed(memory) }
            readTracks()
            if !item.isLive, !described, let steadySince, Date().timeIntervalSince(steadySince) > 5 {
                described = true
                if app.preferences.player.showBadges { announce() }
            }
            if !item.isLive { offerLighter() }
            if !dressed, vlc.hasVideoOut { dressed = true; dress(); if soundDelay != 0 { vlc.currentAudioPlaybackDelay = soundDelay * 1000 }; choiceAgain(); Trail.mark(.watching) }
            if let steadySince, Date().timeIntervalSince(steadySince) > 2, looksHDR() {
                HDRMemory.note(item, true)
                if recorder != nil { play(from: position, live: place.atLive) } else { open(at: nil) }
                return
            }
            if item.isLive, let steadySince, Date().timeIntervalSince(steadySince) > 3 { app.saw(item, lines: Int(vlc.videoSize.height)) }
            listenForSound()
            loadTexts()
            // Some servers have to go looking for the next episode first.
            if let next, next.remote != nil, duration > 0, duration - seconds < 150 { app.jelly.prepare(next) }
            let current = item.id
            lookAhead()
            // It went on to the next episode.
            guard item.id == current else { return }
            matchScreen()
            keepPace()
            readFacts()
            if vlc.rate != speed { vlc.rate = speed }
        } else {
            let still = Date().timeIntervalSince(lastMove)
            if still > 1.5 {
                let playing = steadySince.map { lastMove.timeIntervalSince($0) > 3 } ?? false
                note(\.buffering, true)
                steadySince = nil
                if playing { testLog("Player: \(item.title), the picture stood still") }
                if playing, !item.isLive { stalls.append(Date()) }
                if playing, stalled() { return }
            }
            nudge(still)
            if still > (item.isLive ? patience : max(30, patience)) { reconnect(hung: true) }
        }
        if Date().timeIntervalSince(lastSave) > 15 { save() }
    }

    /// A source that Thor took by itself, first or previous, gets 15 seconds to show a picture while there is another to try.
    private var tooSlow: Bool {
        !hasPicture && stream?.another == true && byHand != item.id && app.jellyfin?.catalogs == true && Date().timeIntervalSince(sourceSince) > 15
    }

    private func nextSource() {
        testLog("Player: source \(version + 1) showed nothing in 15 s, trying the next one")
        version += 1
        leftSlow = true
        stream = nil
        // The next one can be another kind of file.
        skipsAether = false
        aetherFailed = false
        attempt = 0
        endAether()
        buffering = true
        open(at: seconds)
    }

    /// Seconds without a picture before something is done about it. A channel that never came up is given less when a copy is waiting.
    /// What is set in Settings is for one that was playing: opening takes some of them longer than that.
    private var patience: Double {
        let chosen = Double(app.preferences.patience)
        return !hasPicture && hasSpare ? 8 : hasPicture && chosen > 0 ? chosen + cushion : 12 + cushion
    }

    private var hasSpare: Bool {
        guard item.isLive else { return false }
        return (backups ? queue : app.versions(of: item)).contains { $0.id != item.id && !tried.contains($0.id) }
    }

    /// The provider stopped sending without hanging up. Calling again takes a second, waiting for it to notice can take fifteen.
    private func nudge(_ still: Double) {
        guard still > 3, let recorder, local != nil, recorder.silence > 4, Date().timeIntervalSince(nudged) > 8 else { return }
        nudged = Date()
        recorder.refresh()
    }

    /// The picture ran out of broadcast while watching along. Once can happen. From the second time in three minutes on, more is
    /// collected before it goes on: one longer wait in place of many short ones. Returns whether the picture was started over.
    private func stalled() -> Bool {
        guard item.isLive, hasPicture else { return false }
        stops += 1
        let now = Date()
        stalls = stalls.filter { now.timeIntervalSince($0) < 180 } + [now]
        guard recorder != nil, local != nil, place.atLive, stalls.count > 1, cushion < 8 else { return false }
        cushion += cushion == 0 ? 2 : 3
        play(from: position, live: true)
        return true
    }

    private func reconnect(hung: Bool = false) {
        attempt += 1
        buffering = true
        let refused = item.remote != nil && !hasPicture
        if refused, stream != nil {
            version += 1
            // The next one can be another kind of file.
            skipsAether = false
            aetherFailed = false
        }
        // There is more to play, so only the player has to start again.
        if let recorder, local != nil, attempt < 4, recorder.buffer.status.end - position > 5 { play(from: position, live: place.atLive); return }
        // One that never answers won't the third time either. One that refuses may only be waiting for the last channel to end,
        // where a plan allows a single stream.
        let chances = hung && !hasPicture ? 1 : 2
        if backups, attempt > chances {
            tried.insert(item.id)
            if let next = queue.firstIndex(where: { !tried.contains($0.id) }) { leaveOut(); change(to: next, byViewer: false); return }
        }
        if !backups, item.isLive, attempt > chances {
            // This copy is down. The next one may not be.
            tried.insert(item.id)
            if let next = app.versions(of: item).first(where: { !tried.contains($0.id) }) { leaveOut(); swap(to: next); return }
        }
        guard attempt <= Reconnect.maxAttempts else {
            halt()
            buffering = false
            failure = item.remote != nil ? "Your Jellyfin server stopped sending this title." : item.past != nil ? "Your provider didn't send this show. It may no longer have it."
                : "The stream isn't responding. It may be offline, or another device may be using your connection."
            return
        }
        retry = Task { [weak self, attempt] in
            // Another version needn't wait for the first one to recover.
            try? await Task.sleep(for: .seconds(refused ? 0.4 : Reconnect.delay(attempt: attempt)))
            // Paused meanwhile: the try waits for the viewer rather than being given up.
            while self?.paused == true, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(300)) }
            guard !Task.isCancelled, let self else { return }
            self.retry = nil
            // From where the viewer is now, who may have jumped meanwhile.
            self.open(at: self.item.isLive ? nil : self.seconds)
        }
    }

    /// A channel that never came up doesn't belong among the recent ones.
    private func leaveOut() { if !hasPicture { app.unwatched(item) } }

    private func advance() {
        if notice {
            testLog("Player: the server played a notice of \(duration) s instead of the film")
            // Back to the list of sources at the same place, to pick another one.
            if app.jellyfin?.catalogs == true { app.chooseSource(queue, at: index) } else { finished = true }
            return
        }
        tell(.stopped, at: duration)
        app.finish(item, next: nextEpisode)
        if hasNext && app.preferences.autoplayNext { switchTo(index + 1) } else { finished = true }
    }

    // MARK: Intros and the next episode

    /// What there is to jump over or go on to at this moment.
    private func lookAhead() {
        if case .lighter? = offer { return }
        guard item.kind == .episode, item.past == nil, duration > 0, seekTarget == nil, glide == nil, Date() > quietUntil else { return }
        findMarks()
        let wish = app.preferences.skipIntros
        var now = fileMarks.adding(foundMarks).offer(at: seconds, duration: duration, hasNext: hasNext)
        if case .skip(let kind, let end)? = now, let found = now, kind != .credits {
            if wish == .off { now = nil } else if wish == .automatic, !skipped.contains(found) {
                skipped.append(found)
                testLog("Player: jumped over the \(kind.rawValue)")
                jump(to: end)
                return
            }
        }
        if let found = now, declined.contains(found) { now = nil }
        note(\.offer, now)
        guard case .next(let early)? = now, app.preferences.autoplayNext else { countFrom = nil; note(\.countdown, nil); return }
        // Where the credits aren't known, the episode plays to its very end, and the end itself goes on to the next one.
        guard early else { note(\.countdown, max(0, duration - seconds)); return }
        let from = countFrom ?? seconds
        countFrom = from
        let left = EpisodeMarks.wait - (seconds - from)
        note(\.countdown, max(0, left))
        if left <= 0 { goToNext() }
    }

    // MARK: What is playing, and a slow connection

    private func announce(_ status: EnginePlayer.Status) {
        var list: [String] = []
        if status.width >= 3000 { list.append("4K") } else if status.width >= 1800 { list.append("1080p") } else if status.width >= 1200 { list.append("720p") }
        if let range = status.range { list.append(range) }
        if let sound = status.sounds.first(where: { $0.id == status.sound }) { list.append(sound.isAtmos ? "Atmos" : StreamFacts.channels(sound.channels)) }
        show(badges: list)
    }

    /// For VLC, which says less: what the server knows about the version, or else the size of the picture.
    private func announce() {
        let known = stream?.source.badges ?? [], size = vlc.videoSize
        show(badges: known.isEmpty ? FileBadges.of(width: Int(size.width), height: Int(size.height), transfer: nil, channels: nil) : known)
    }

    private func show(badges: [String]) {
        let id = item.id
        arrived = badges
        Task {
            try? await Task.sleep(for: .seconds(6))
            if item.id == id { arrived = [] }
        }
    }

    // MARK: Lining subtitles up

    /// What became of it, in the words shown beside the row.
    private(set) var syncNote = ""
    @ObservationIgnored private var syncing: Task<Void, Never>?

    var canSync: Bool { aether != nil && !item.isLive && subtitleTrack != -1 }

    /// Listens for a minute or so, then moves the subtitles to where the speech is.
    func lineUp() {
        guard canSync, syncing == nil, let aether else { return }
        syncNote = "Listening, about a minute"
        let wanted = item.id
        syncing = Task {
            let heard = await aether.listen(step: SubtitleSync.step, enough: 700, patience: 120)
            guard !Task.isCancelled, item.id == wanted else { return }
            syncing = nil
            guard let later = SubtitleSync.delay(loudness: heard, lines: aether.textTimes) else {
                syncNote = "Couldn't tell"
                return
            }
            shiftText(Int((later * 1000).rounded()) - textDelay)
            syncNote = later == 0 ? "Already in step" : String(format: "Moved %.1f s %@", abs(later), later > 0 ? "later" : "earlier")
        }
    }

    private static func rank(_ source: JellyfinSource) -> Int { ["720p": 1, "1080p": 2, "4K": 3][source.sharpness ?? ""] ?? 0 }

    /// Three stops in three minutes, and a server with a less sharp version of the same: the viewer is asked.
    private func offerLighter() {
        guard !askedLighter, offer == nil, let playing = stream?.source, item.remote != nil,
              stalls.filter({ Date().timeIntervalSince($0) < 180 }).count >= 3 else { return }
        askedLighter = true
        let wanted = item
        Task {
            guard let all = try? await app.jelly.versions(of: wanted).sources, item.id == wanted.id, offer == nil else { return }
            let lower = all.filter { Self.rank($0) > 0 && Self.rank($0) < Self.rank(playing) }
            guard let best = lower.max(by: { Self.rank($0) < Self.rank($1) }) else { return }
            lighter = best
            offer = .lighter(best.sharpness ?? "another version")
        }
    }

    func take(_ offer: EpisodeMarks.Offer) {
        touch()
        switch offer {
        case .skip(_, let end): jump(to: end)
        case .next: goToNext()
        case .lighter:
            guard let lighter else { return }
            app.jelly.pick(lighter, of: item)
            self.offer = nil
            begin(at: seconds)
        }
    }

    /// Back was pressed: it stays away for the rest of the episode.
    func decline() {
        touch()
        if let offer { declined.append(offer) }
        offer = nil
        countdown = nil
        countFrom = nil
    }

    private func jump(to place: Int) {
        offer = nil
        quietUntil = Date().addingTimeInterval(2)
        seek(place - seconds)
    }

    /// During the credits counts as the end.
    private func goToNext() {
        guard hasNext else { return }
        seconds = duration
        switchTo(index + 1)
    }

    /// Asked for once, when the length is known: it tells one cut of an episode from another.
    private func findMarks() {
        guard !askedMarks else { return }
        askedMarks = true
        guard app.preferences.skipIntros != .off || app.preferences.autoplayNext else { return }
        var address: URL?
        if let thing = Watched(item), let show = thing.tmdb, case .episode(let season, let number) = thing.kind {
            address = EpisodeMarks.address(tmdb: show, season: season, number: number, seconds: duration)
        }
        let client = app.jelly.client, remote = item.remote, url = address
        asksMarks = Task { [weak self] in
            if let remote, let client {
                let own = await client.marks(of: remote)
                guard !Task.isCancelled else { return }
                testLog("Player: skip times from the server, \(own.parts.count) found")
                // It goes by the very file that is playing.
                if !own.parts.isEmpty { self?.foundMarks = own; return }
            }
            guard let url else { return }
            let answer = try? await URLSession.shared.data(for: URLRequest(url: url, timeoutInterval: 10))
            guard !Task.isCancelled, let self, let answer else { return }
            let status = (answer.1 as? HTTPURLResponse)?.statusCode ?? 0
            if status == 200 { self.foundMarks = EpisodeMarks.read(answer.0) }
            testLog("Player: skip times, answer \(status), \(self.foundMarks.parts.count) found")
        }
    }

    /// A server that couldn't find or finish the source plays a short notice in the film's place, half a minute or so, such as "Stuck in your debrid list".
    /// It must never count as watched, move the place in the film, or go on to the next episode.
    private var notice: Bool { item.remote != nil && !item.isLive && duration > 0 && duration <= 90 }

    /// As soon as a notice is seen, not when it ends: on to the next source at the place that was kept, or the list when there is none left.
    /// Gives true when it has moved on.
    private func skipNotice() -> Bool {
        guard notice, Date().timeIntervalSince(openedAt) > 1.5 else { return false }
        testLog("Player: the server played a notice of \(duration) s instead of the film, \(stream?.another == true ? "trying the next source" : "back to the list")")
        guard stream?.another == true else { advance(); return true }
        seconds = app.resumeSeconds(item) ?? 0
        duration = 0
        hasPicture = false
        nextSource()
        return true
    }

    private func save() {
        lastSave = Date()
        guard item.past == nil, !notice else { return }
        // Leaving during the credits counts as the end. A Jellyfin server says so from 90 percent, and an anime's credits start about there.
        let end = item.remote != nil ? 0.9 : 0.95
        if duration > 0, !item.isLive, Double(seconds) >= Double(duration) * end { app.finish(item, next: nextEpisode) } else { app.progress(item, seconds: seconds, duration: duration) }
    }

    private var nextEpisode: Playable? { hasNext && item.kind == .episode ? queue[index + 1] : nil }

    /// For Trakt and Simkl, which only hear about films and episodes.
    private func tell(_ state: TrackSession.State, at place: Int? = nil) {
        guard !item.isLive, !item.isRecording, item.past == nil, !Demo.isOn, !notice else { return }
        if item.remote != nil { app.jelly.report(item, state, seconds: place ?? seconds, duration: duration, stream) }
        app.tracker.report(item, state, seconds: place ?? seconds, duration: duration, app)
    }

    /// Going back or connecting again starts the stream anew, which would forget what the viewer picked.
    private func choiceAgain() {
        if let chosenSound, vlc.currentAudioTrackIndex != chosenSound { vlc.currentAudioTrackIndex = chosenSound }
        // One found online has a number of AetherEngine's that VLC doesn't know.
        if let chosenText, chosenText >= -1 { vlc.currentVideoSubTitleIndex = chosenText }
        if soundDelay != 0 { vlc.currentAudioPlaybackDelay = soundDelay * 1000 }
        if textDelay != 0 { vlc.currentVideoSubTitleDelay = textDelay * 1000 }
    }

    private func readTracks() {
        note(\.audioTracks, tracks(vlc.audioTrackIndexes, vlc.audioTrackNames).filter { $0.id >= 0 }.map { silentSounds.contains($0.id) ? Track(id: $0.id, name: $0.name + " · no sound in Thor yet") : $0 })
        note(\.subtitleTracks, tracks(vlc.videoSubTitlesIndexes, vlc.videoSubTitlesNames).map { track in textNames[track.id].map { Track(id: track.id, name: $0) } ?? track })
        note(\.audioTrack, vlc.currentAudioTrackIndex)
        note(\.subtitleTrack, vlc.currentVideoSubTitleIndex)
        speak()
        avoidSilence()
        widen()
        readChapters()
    }

    /// The one for subtitles. Automatic is the one for the sound.
    private var textLanguage: PlayerSettings.Language {
        let player = app.preferences.player
        return player.textLanguage == .automatic ? player.language : player.textLanguage
    }

    /// The languages in Settings, unless the viewer has picked something. VLC goes by them too, but only where a file is marked properly.
    private func speak() {
        let player = app.preferences.player
        if chosenSound == nil, audioTrack >= 0 {
            recallSound()
            if let chosenSound { vlc.currentAudioTrackIndex = chosenSound; audioTrack = chosenSound }
        }
        if !choseText {
            recallText()
            if choseText, let chosenText { vlc.currentVideoSubTitleIndex = chosenText; subtitleTrack = chosenText }
        }
        if !spoke, chosenSound == nil, audioTrack >= 0, !audioTracks.isEmpty {
            spoke = true
            if let better = TrackChoice.sound(audioTracks.map { (id: $0.id, name: $0.name) }, now: audioTrack, player.language) {
                vlc.currentAudioTrackIndex = better
                audioTrack = better
            }
        }
        // Some channels only show later that they have any.
        guard !captioned, !choseText, subtitleTracks.contains(where: { $0.id >= 0 }) else { return }
        guard app.preferences.captions else {
            // Files can switch on subtitles by themselves. Those for a few foreign words may stay.
            guard let on = subtitleTracks.first(where: { $0.id == subtitleTrack && $0.id >= 0 }) else { return }
            captioned = true
            if !TrackChoice.isForced(on.name) { vlc.currentVideoSubTitleIndex = -1; subtitleTrack = -1 }
            return
        }
        guard let best = TrackChoice.subtitles(subtitleTracks.map { (id: $0.id, name: $0.name) }, textLanguage) else { return }
        captioned = true
        if subtitleTrack != best { vlc.currentVideoSubTitleIndex = best; subtitleTrack = best }
    }

    /// Goes to the surround sound, if Settings says so and the viewer hasn't picked one.
    private func widen() {
        guard !widened, app.preferences.player.surround, chosenSound == nil, audioTracks.count > 1, let media = vlc.media else { return }
        let tracks = media.tracksInformation.compactMap { $0 as? [String: Any] }
            .filter { $0[VLCMediaTracksInformationType] as? String == VLCMediaTracksInformationTypeAudio }
            // The widest is often the one that VLC can't play.
            .filter { track in
                let id = (track[VLCMediaTracksInformationId] as? NSNumber)?.int32Value ?? -1
                return !silentSounds.contains(id) && (id == audioTrack || !TrackChoice.isMute(StreamFacts.codec((track[VLCMediaTracksInformationCodec] as? NSNumber)?.uint32Value ?? 0)))
            }
            .map { track in
                Surround.Track(id: (track[VLCMediaTracksInformationId] as? NSNumber)?.intValue ?? -1, language: track[VLCMediaTracksInformationLanguage] as? String,
                               channels: (track[VLCMediaTracksInformationAudioChannelsNumber] as? NSNumber)?.intValue ?? 0)
            }
        // How many channels there are only shows once the sound has been running.
        guard tracks.count > 1, tracks.allSatisfy({ $0.channels > 0 }) else { return }
        widened = true
        if let wide = Surround.better(than: Int(audioTrack), in: tracks) { vlc.currentAudioTrackIndex = Int32(wide); audioTrack = Int32(wide) }
    }

    private func readChapters() {
        guard !item.isLive, chapters.isEmpty, duration > 0 else { return }
        let found = vlc.chapterDescriptions(ofTitle: vlc.currentTitleIndex).compactMap { entry -> (name: String, start: Int)? in
            guard let one = entry as? [AnyHashable: Any], let offset = one[VLCChapterDescriptionTimeOffset] as? NSNumber else { return nil }
            return (name: one[VLCChapterDescriptionName] as? String ?? "", start: offset.intValue / 1000)
        }
        guard found.count > 1 else { return }
        chapters = found.map(\.start).sorted()
        chapterNames = Dictionary(found.map { ($0.start, $0.name) }) { a, _ in a }
        fileMarks = EpisodeMarks.chapters(found)
    }

    private func tracks(_ ids: [Any], _ names: [Any]) -> [Track] {
        zip(ids, names).compactMap { id, name in
            guard let id = (id as? NSNumber)?.int32Value else { return nil }
            return Track(id: id, name: id < 0 ? "Off" : "\(name)")
        }
    }
}

/// Where the sound goes, for the test log.
private func soundOutput() -> String {
    let session = AVAudioSession.sharedInstance()
    let ways = session.currentRoute.outputs.map { $0.portType.rawValue }.joined(separator: " + ")
    return "to \(ways.isEmpty ? "nothing" : ways), \(session.outputNumberOfChannels) channels, volume \(session.outputVolume), other audio \(session.isOtherAudioPlaying)"
}

/// Writes down what tvOS does to the sound. Outside the class, because these can arrive on any thread.
private func watchSound() -> [NSObjectProtocol] {
    let center = NotificationCenter.default
    return [
        center.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: nil) { note in
            let why = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt ?? 0
            testLog("Sound: output changed, reason \(why), \(soundOutput())")
        },
        center.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: nil) { note in
            let kind = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            testLog("Sound: interruption \(kind == AVAudioSession.InterruptionType.began.rawValue ? "began" : "ended"), \(soundOutput())")
        },
        center.addObserver(forName: AVAudioSession.mediaServicesWereResetNotification, object: nil, queue: nil) { _ in
            testLog("Sound: tvOS restarted its media services, \(soundOutput())")
        },
    ]
}
