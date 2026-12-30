import AVFoundation
import UIKit

/// Plays live HDR channels with Apple's own decoders. VLC turns HDR into an ordinary picture; this hands the
/// broadcast to the TV as it is, in HDR10, HLG or Dolby Vision. Anything that isn't HDR is left to VLC.
///
/// All work happens on one queue. `status` can be read from anywhere.
final class BroadcastPlayer: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    enum State: Equatable {
        case opening, playing, stalled
        /// The stream stopped or can't be played right now. Worth another try.
        case failed
        /// Not HDR, or in a format Apple's decoders don't take. VLC's job.
        case unsuited
    }

    struct Status {
        var state = State.opening
        var range: String?
        var format: CMFormatDescription?
        /// Pictures per second.
        var frames: Double?
        var bytes = 0
        var sounds: [TransportStream.Track] = []
        var sound: Int?
        var soundFormat: TransportStream.SoundFormat?
        var damaged = 0
    }

    let view: UIView
    private let layer: AVSampleBufferDisplayLayer
    private let video: AVSampleBufferVideoRenderer
    private let audio = AVSampleBufferAudioRenderer()
    private let clock = AVSampleBufferRenderSynchronizer()
    private let queue = DispatchQueue(label: "thor.broadcast", qos: .userInitiated)
    private let lock = NSLock()
    private var shared = Status()
    var status: Status { lock.withLock { shared } }

    // Everything below belongs to the queue.
    private let stream = TransportStream()
    private var session: URLSession?
    private var task: URLSessionDataTask?
    private var timer: DispatchSourceTimer?
    private var languages: [String]
    private let surround: Bool
    private let lead: Double
    private var dolby: Data?
    private var settings: [Data] = []
    private var format: CMFormatDescription?
    private var soundFormat: (kind: TransportStream.SoundFormat, format: CMFormatDescription)?
    private var pictures: [CMSampleBuffer] = []
    private var sounds: [CMSampleBuffer] = []
    private var asksVideo = false
    private var asksAudio = false
    private var firstShown: Int64?
    private var lastPicture: Int64?
    private var steps: [Int64] = []
    private var running = false
    private var held = false
    private var paused = false
    private var needsKey = true
    private var delay: Int64 = 0
    private var falls = 0
    private var done = false

    /// `lead` is how many seconds to collect before the picture starts.
    @MainActor init(lead: Double, languages: [String], surround: Bool) {
        let host = Host()
        view = host
        // The view is made of nothing but this layer.
        layer = host.layer as! AVSampleBufferDisplayLayer
        layer.videoGravity = .resizeAspect
        video = layer.sampleBufferRenderer
        self.lead = lead
        self.languages = languages
        self.surround = surround
        super.init()
        clock.addRenderer(video)
        clock.addRenderer(audio)
        audio.allowedAudioSpatializationFormats = .monoStereoAndMultichannel
        NotificationCenter.default.addObserver(self, selector: #selector(soundLost), name: .AVSampleBufferAudioRendererWasFlushedAutomatically, object: audio)
    }

    private final class Host: UIView {
        override class var layerClass: AnyClass { AVSampleBufferDisplayLayer.self }
    }

    // MARK: Commands

    func open(_ url: URL) {
        queue.async { [self] in
            guard !done, session == nil else { return }
            let work = OperationQueue()
            work.underlyingQueue = queue
            work.maxConcurrentOperationCount = 1
            let config = URLSessionConfiguration.ephemeral
            config.timeoutIntervalForRequest = 15
            config.requestCachePolicy = .reloadIgnoringLocalCacheData
            let session = URLSession(configuration: config, delegate: self, delegateQueue: work)
            var request = URLRequest(url: url)
            request.setValue(Agent.current, forHTTPHeaderField: "User-Agent")
            let task = session.dataTask(with: request)
            self.session = session
            self.task = task
            task.resume()
            let timer = DispatchSource.makeTimerSource(queue: queue)
            timer.schedule(deadline: .now() + 0.2, repeating: 0.2)
            timer.setEventHandler { [weak self] in self?.look() }
            timer.resume()
            self.timer = timer
        }
    }

    /// Has to be called: until then the connection keeps this alive.
    func stop() {
        queue.async { [self] in
            guard !done else { return }
            done = true
            timer?.cancel()
            // Ends the connection and lets go of this object.
            session?.invalidateAndCancel()
            clear()
        }
    }

    func choose(sound pid: Int) {
        queue.async { [self] in
            guard !done, status.sound != pid else { return }
            update { $0.sound = pid }
            if asksAudio { audio.stopRequestingMediaData(); asksAudio = false }
            audio.flush()
            sounds = []
            soundFormat = nil
        }
    }

    /// Stops the picture where it is, and goes on from there.
    func pause(_ on: Bool) {
        queue.async { [self] in
            guard !done, paused != on else { return }
            paused = on
            if running { clock.rate = on ? 0 : 1 }
        }
    }

    /// The broadcast's own time, in seconds. Only means something compared with itself.
    var time: Double { clock.currentTime().seconds }

    /// Later is more, in milliseconds.
    func shift(sound milliseconds: Int) { queue.async { [self] in delay = Int64(milliseconds) * 90 } }

    @MainActor func shape(_ gravity: AVLayerVideoGravity) { layer.videoGravity = gravity }

    private func update(_ change: (inout Status) -> Void) { lock.withLock { change(&shared) } }

    private func give(up state: State) {
        update { $0.state = state }
        timer?.cancel()
        session?.invalidateAndCancel()
        done = true
        clear()
    }

    // MARK: Connection

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
                    completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        let code = (response as? HTTPURLResponse)?.statusCode ?? 200
        completionHandler((200..<300).contains(code) ? .allow : .cancel)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        guard !done else { return }
        for event in stream.feed(data) {
            switch event {
            case .tracks(let tracks): choose(tracks)
            case .picture(let picture): take(picture)
            case .sound(let sound): take(sound)
            }
            if done { return }
        }
        update { $0.bytes += data.count; $0.damaged = stream.damaged }
        // Megabytes without a single picture: not a broadcast stream after all.
        if format == nil, status.bytes > 12_000_000 { give(up: .unsuited); return }
        pump()
        // Starts as soon as enough has arrived, not only at the next look. Failures are left to the look.
        if !done, !running, !paused { begin() }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if !done { give(up: .failed) }
    }

    // MARK: Stream

    private func choose(_ tracks: [TransportStream.Track]) {
        guard let picture = tracks.first(where: \.isVideo) else { return }
        let own = tracks.filter(\.isSound)
        // Sound only VLC can decode, or a picture that never comes in HDR.
        guard picture.codec == .hevc, !own.isEmpty || tracks.count == 1 else { give(up: .unsuited); return }
        dolby = picture.dolby
        let wanted = own.first { track in track.language.map { languages.contains($0.lowercased()) } ?? false } ?? own.first
        // Beside stereo in AAC, the surround sound is the Dolby one.
        let wide = surround && wanted?.codec == .aac ? own.first { $0.codec != .aac && $0.language == wanted?.language } : nil
        update { $0.sounds = own; $0.sound = (wide ?? wanted)?.pid }
        restart()
    }

    private func take(_ picture: TransportStream.Picture) {
        if picture.key, !picture.settings.isEmpty, picture.settings != settings {
            guard let new = Self.format(picture.settings, dolby) else { give(up: .unsuited); return }
            guard let range = Self.range(new, dolby) else { give(up: .unsuited); return }
            settings = picture.settings
            format = new
            update { $0.format = new; $0.range = range }
        }
        guard let format else { return }
        if let last = lastPicture, picture.dts < last - 90_000 || picture.dts > last + 5 * 90_000 {
            // The broadcast's clock was set anew.
            restart()
        }
        if needsKey { guard picture.key else { return }; needsKey = false }
        if let last = lastPicture, picture.dts > last, status.frames == nil {
            steps.append(picture.dts - last)
            if steps.count >= 40 {
                // Times are rounded, so one step says little and many together say a lot.
                let middle = steps.sorted()[8..<32]
                update { $0.frames = 90_000 * Double(middle.count) / Double(middle.reduce(0, +)) }
            }
        }
        lastPicture = picture.dts
        if firstShown == nil { firstShown = picture.pts }
        if let sample = Self.sample(picture, format) { pictures.append(sample) }
    }

    private func take(_ sound: TransportStream.Sound) {
        guard sound.pid == status.sound, let start = firstShown, sound.pts + delay >= start else { return }
        if soundFormat?.kind != sound.format {
            guard let new = Self.format(sound.format) else { return }
            soundFormat = (sound.format, new)
            update { $0.soundFormat = sound.format }
        }
        guard let format = soundFormat?.format, let sample = Self.sample(sound, delay, format) else { return }
        sounds.append(sample)
    }

    // MARK: Playing

    /// Hands over whatever the decoders have room for.
    private func pump() {
        if !asksVideo, !pictures.isEmpty {
            asksVideo = true
            video.requestMediaDataWhenReady(on: queue) { [weak self] in
                guard let self else { return }
                var sent = 0
                while self.video.isReadyForMoreMediaData, sent < self.pictures.count { self.video.enqueue(self.pictures[sent]); sent += 1 }
                self.pictures.removeFirst(sent)
                if self.pictures.isEmpty { self.video.stopRequestingMediaData(); self.asksVideo = false }
            }
        }
        if !asksAudio, !sounds.isEmpty {
            asksAudio = true
            audio.requestMediaDataWhenReady(on: queue) { [weak self] in
                guard let self else { return }
                var sent = 0
                while self.audio.isReadyForMoreMediaData, sent < self.sounds.count { self.audio.enqueue(self.sounds[sent]); sent += 1 }
                self.sounds.removeFirst(sent)
                if self.sounds.isEmpty { self.audio.stopRequestingMediaData(); self.asksAudio = false }
            }
        }
    }

    /// Sets the clock going once enough has arrived.
    private func begin() {
        guard !running, !paused, let last = lastPicture, let first = firstShown else { return }
        let from = status.state == .stalled ? clock.currentTime().seconds : Double(first) / 90_000
        guard Double(last) / 90_000 - from >= lead else { return }
        running = true
        clock.setRate(1, time: CMTime(seconds: from, preferredTimescale: 90_000))
        update { $0.state = .playing }
    }

    /// Runs five times a second: starts, waits for more, and recovers.
    private func look() {
        guard !done, let last = lastPicture, let first = firstShown else { return }
        if video.status == .failed || video.requiresFlushToResumeDecoding || audio.status == .failed {
            falls += 1
            if falls > 4 { give(up: .failed) } else { restart() }
            return
        }
        let end = Double(last) / 90_000
        if !running, !paused { begin(); return }
        let ahead = end - (running ? clock.currentTime().seconds : Double(first) / 90_000)
        if running, !paused, ahead < 0.1 {
            running = false
            clock.rate = 0
            update { $0.state = .stalled }
        }
        // Some providers send far more than is needed at once. Let them wait.
        if ahead > 25, !held { held = true; task?.suspend() } else if ahead < 12, held { held = false; task?.resume() }
    }

    @objc private func soundLost() { queue.async { [self] in if !done { restart() } } }

    /// Starts over at the next picture that stands on its own.
    private func restart() {
        clear()
        if status.state == .playing { update { $0.state = .stalled } }
        if status.state == .stalled { update { $0.state = .opening } }
    }

    private func clear() {
        if asksVideo { video.stopRequestingMediaData(); asksVideo = false }
        if asksAudio { audio.stopRequestingMediaData(); asksAudio = false }
        clock.rate = 0
        video.flush()
        audio.flush()
        pictures = []
        sounds = []
        steps = []
        firstShown = nil
        lastPicture = nil
        running = false
        needsKey = true
        if held { held = false; task?.resume() }
    }

    // MARK: Formats

    /// What the TV should switch to. Nil when the picture isn't HDR.
    private static func range(_ format: CMFormatDescription, _ dolby: Data?) -> String? {
        if dolby != nil { return "Dolby Vision" }
        guard let curve = CMFormatDescriptionGetExtension(format, extensionKey: kCMFormatDescriptionExtension_TransferFunction) as? String else { return nil }
        if curve == kCMFormatDescriptionTransferFunction_SMPTE_ST_2084_PQ as String { return "HDR10" }
        if curve == kCMFormatDescriptionTransferFunction_ITU_R_2100_HLG as String { return "HLG" }
        return nil
    }

    private static func format(_ settings: [Data], _ dolby: Data?) -> CMFormatDescription? {
        var kept: [NSData] = []
        for one in settings where !kept.contains(one as NSData) { kept.append(one as NSData) }
        // All three kinds have to be there.
        guard Set(kept.map { $0.bytes.load(as: UInt8.self) >> 1 & 0x3F }).count == 3 else { return nil }
        var base: CMFormatDescription?
        withExtendedLifetime(kept) {
            let places = kept.map { $0.bytes.assumingMemoryBound(to: UInt8.self) }
            _ = CMVideoFormatDescriptionCreateFromHEVCParameterSets(allocator: kCFAllocatorDefault, parameterSetCount: kept.count, parameterSetPointers: places,
                                                                    parameterSetSizes: kept.map(\.length), nalUnitHeaderLength: 4, extensions: nil,
                                                                    formatDescriptionOut: &base)
        }
        guard let base, let dolby, dolby.count > 2 else { return base }
        // Dolby Vision is the same picture with a note attached that says how to read it.
        let profile = dolby[dolby.startIndex + 2] >> 1
        var extras = CMFormatDescriptionGetExtensions(base) as? [String: Any] ?? [:]
        let place = kCMFormatDescriptionExtension_SampleDescriptionExtensionAtoms as String
        var atoms = extras[place] as? [String: Any] ?? [:]
        atoms[profile > 7 ? "dvvC" : "dvcC"] = dolby
        extras[place] = atoms
        let size = CMVideoFormatDescriptionGetDimensions(base)
        var full: CMFormatDescription?
        CMVideoFormatDescriptionCreate(allocator: kCFAllocatorDefault, codecType: profile == 5 ? kCMVideoCodecType_DolbyVisionHEVC : CMFormatDescriptionGetMediaSubType(base),
                                       width: size.width, height: size.height, extensions: extras as CFDictionary, formatDescriptionOut: &full)
        return full ?? base
    }

    private static func format(_ kind: TransportStream.SoundFormat) -> CMFormatDescription? {
        let id: AudioFormatID
        switch kind.codec {
        case .aac: id = kAudioFormatMPEG4AAC
        case .ac3: id = kAudioFormatAC3
        case .eac3: id = kAudioFormatEnhancedAC3
        default: return nil
        }
        var facts = AudioStreamBasicDescription(mSampleRate: Double(kind.rate), mFormatID: id, mFormatFlags: kind.codec == .aac ? 2 : 0, mBytesPerPacket: 0,
                                                mFramesPerPacket: UInt32(kind.samples), mBytesPerFrame: 0, mChannelsPerFrame: UInt32(kind.channels),
                                                mBitsPerChannel: 0, mReserved: 0)
        var format: CMFormatDescription?
        CMAudioFormatDescriptionCreate(allocator: kCFAllocatorDefault, asbd: &facts, layoutSize: 0, layout: nil, magicCookieSize: 0, magicCookie: nil,
                                       extensions: nil, formatDescriptionOut: &format)
        return format
    }

    // MARK: Samples

    private static func block(_ data: Data) -> CMBlockBuffer? {
        var block: CMBlockBuffer?
        guard CMBlockBufferCreateWithMemoryBlock(allocator: kCFAllocatorDefault, memoryBlock: nil, blockLength: data.count, blockAllocator: kCFAllocatorDefault,
                                                 customBlockSource: nil, offsetToData: 0, dataLength: data.count, flags: kCMBlockBufferAssureMemoryNowFlag,
                                                 blockBufferOut: &block) == noErr, let block else { return nil }
        let done = data.withUnsafeBytes { raw in
            raw.baseAddress.map { CMBlockBufferReplaceDataBytes(with: $0, blockBuffer: block, offsetIntoDestination: 0, dataLength: data.count) }
        }
        return done == noErr ? block : nil
    }

    private static func sample(_ picture: TransportStream.Picture, _ format: CMFormatDescription) -> CMSampleBuffer? {
        guard let block = block(picture.data) else { return nil }
        var timing = CMSampleTimingInfo(duration: .invalid, presentationTimeStamp: CMTime(value: picture.pts, timescale: 90_000),
                                        decodeTimeStamp: CMTime(value: picture.dts, timescale: 90_000))
        var size = picture.data.count
        var sample: CMSampleBuffer?
        CMSampleBufferCreateReady(allocator: kCFAllocatorDefault, dataBuffer: block, formatDescription: format, sampleCount: 1, sampleTimingEntryCount: 1,
                                  sampleTimingArray: &timing, sampleSizeEntryCount: 1, sampleSizeArray: &size, sampleBufferOut: &sample)
        if !picture.key, let sample, let notes = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: true) as? [NSMutableDictionary] {
            notes.first?[kCMSampleAttachmentKey_NotSync as String] = true
        }
        return sample
    }

    private static func sample(_ sound: TransportStream.Sound, _ delay: Int64, _ format: CMFormatDescription) -> CMSampleBuffer? {
        guard let block = block(sound.data) else { return nil }
        var packet = AudioStreamPacketDescription(mStartOffset: 0, mVariableFramesInPacket: 0, mDataByteSize: UInt32(sound.data.count))
        var sample: CMSampleBuffer?
        CMAudioSampleBufferCreateReadyWithPacketDescriptions(allocator: kCFAllocatorDefault, dataBuffer: block, formatDescription: format, sampleCount: 1,
                                                             presentationTimeStamp: CMTime(value: sound.pts + delay, timescale: 90_000),
                                                             packetDescriptions: &packet, sampleBufferOut: &sample)
        return sample
    }
}

/// Which channels turned out to be HDR, so that they open the right way from then on.
@MainActor
enum HDRMemory {
    private static let key = "hdrChannels"
    private static var known = UserDefaults.standard.dictionary(forKey: key) as? [String: Bool] ?? [:]

    static func isHDR(_ item: Playable) -> Bool? { known[item.id] }

    static func note(_ item: Playable, _ hdr: Bool) {
        guard known[item.id] != hdr else { return }
        // Small on purpose: tvOS limits what an app may keep.
        if known.count > 400 { known = [:] }
        known[item.id] = hdr
        UserDefaults.standard.set(known, forKey: key)
    }

    /// Whether a channel that was never opened is likely to be: many say so in their name.
    static func hints(_ item: Playable) -> Bool {
        let words = Set(GuideFile.plain(item.title).split { !$0.isLetter && !$0.isNumber }.map(String.init))
        return !words.isDisjoint(with: ["4k", "uhd", "hdr", "hdr10", "hlg", "dv"])
    }
}
