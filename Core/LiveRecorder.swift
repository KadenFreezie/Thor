import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Fetches a live channel into a buffer for as long as it is being watched, and picks it up again when it drops.
final class LiveRecorder: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    enum State: Equatable {
        case opening, recording
        /// Not a stream that can be kept this way, such as a list of parts.
        case unsuited
        /// The channel gave up, or never answered.
        case failed
    }

    let buffer: LiveBuffer
    private let url: URL
    private let work = OperationQueue()
    private var session: URLSession!
    private let lock = NSLock()
    private var now = State.opening
    private var fresh = 0
    private var tries = 0
    private var stopped = false
    private var last = Date()
    /// Only used on `work`.
    private var task: URLSessionDataTask?
    private var hurry = false
    /// Files that get everything that arrives from now on, by the recording they belong to. Only used on `work`.
    private var copies: [String: FileHandle] = [:]
    /// Who still needs this: somebody watching, and recordings.
    private var watched = true
    private var kept = Set<String>()
    private var spoiled = Set<String>()

    /// Seconds since anything arrived.
    var silence: Double { lock.lock(); defer { lock.unlock() }; return Date().timeIntervalSince(last) }

    var state: State { lock.lock(); defer { lock.unlock() }; return now }

    /// Where recordings live. tvOS may clear it, and so does Thor at every start.
    static var home: URL { FileManager.default.temporaryDirectory.appendingPathComponent("live", isDirectory: true) }

    static func tidy() { try? FileManager.default.removeItem(at: home) }

    /// An hour of most channels, but never more than a third of what is free.
    static func room() -> Int64 {
        let free = (try? FileManager.default.attributesOfFileSystem(forPath: NSTemporaryDirectory()))?[.systemFreeSize] as? NSNumber
        return min(4 << 30, (free?.int64Value ?? 1 << 30) / 3)
    }

    /// `watched` is false when a recording asks for the channel by itself.
    init?(_ url: URL, watched: Bool = true, folder: URL = LiveRecorder.home.appendingPathComponent(UUID().uuidString, isDirectory: true), limit: Int64 = LiveRecorder.room()) {
        // Too little room to be of use.
        guard limit > 64 << 20, let buffer = try? LiveBuffer(folder: folder, limit: limit) else { return nil }
        self.buffer = buffer
        self.url = url
        self.watched = watched
        super.init()
        work.maxConcurrentOperationCount = 1
        work.qualityOfService = .userInitiated
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 15
        config.timeoutIntervalForResource = 7 * 24 * 3600
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        session = URLSession(configuration: config, delegate: self, delegateQueue: work)
        connect()
    }

    /// Has to be called: until then the connection keeps this alive.
    func stop() {
        lock.lock()
        let was = stopped
        stopped = true
        lock.unlock()
        guard !was else { return }
        session.invalidateAndCancel()
        buffer.close()
        work.addOperation { [self] in
            for file in copies.values { try? file.close() }
            copies = [:]
        }
    }

    // MARK: Recordings

    /// Nobody is watching any more. It only goes on for a recording.
    func letGo() {
        lock.lock()
        watched = false
        let over = kept.isEmpty
        lock.unlock()
        if over { stop() }
    }

    /// Somebody is watching what a recording fetches.
    func join() { lock.lock(); watched = true; lock.unlock() }

    /// Adds everything that arrives from now on to a file.
    func copy(to file: URL, for id: String) {
        lock.lock()
        kept.insert(id)
        spoiled.remove(id)
        lock.unlock()
        work.addOperation { [self] in
            if !FileManager.default.fileExists(atPath: file.path) { FileManager.default.createFile(atPath: file.path, contents: nil) }
            guard let handle = try? FileHandle(forWritingTo: file), (try? handle.seekToEnd()) != nil else { spoil(id); return }
            try? copies.updateValue(handle, forKey: id)?.close()
        }
    }

    func endCopy(for id: String) {
        lock.lock()
        kept.remove(id)
        let over = kept.isEmpty && !watched
        lock.unlock()
        work.addOperation { [self] in try? copies.removeValue(forKey: id)?.close() }
        if over { stop() }
    }

    /// A file could no longer be written, most likely because the Apple TV is full.
    func isSpoiled(_ id: String) -> Bool { lock.lock(); defer { lock.unlock() }; return spoiled.contains(id) }
    private func spoil(_ id: String) { lock.lock(); spoiled.insert(id); lock.unlock() }

    private func write(_ data: Data) {
        for (id, file) in copies {
            do { try file.write(contentsOf: data) } catch {
                try? file.close()
                copies[id] = nil
                spoil(id)
            }
        }
    }

    /// Hangs up on a connection that went quiet and calls again. What was kept stays.
    func refresh() {
        work.addOperation { [weak self] in
            guard let self, !self.isOver, self.state == .recording, let task = self.task else { return }
            self.hurry = true
            task.cancel()
        }
    }

    private var isOver: Bool { lock.lock(); defer { lock.unlock() }; return stopped }
    private func set(_ state: State) { lock.lock(); now = state; lock.unlock() }

    private func connect() {
        guard !isOver else { return }
        fresh = 0
        heard()
        var request = URLRequest(url: url)
        request.setValue(Agent.current, forHTTPHeaderField: "User-Agent")
        let next = session.dataTask(with: request)
        task = next
        next.resume()
    }

    private func heard() { lock.lock(); last = Date(); lock.unlock() }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse, completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        completionHandler((200..<300).contains((response as? HTTPURLResponse)?.statusCode ?? 200) ? .allow : .cancel)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        guard !isOver else { return }
        heard()
        fresh += data.count
        if fresh > 2 << 20 { tries = 0 }
        buffer.append(data)
        write(data)
        switch buffer.status.isBroadcast {
        case true?: if state == .opening { set(.recording) }
        case false?: set(.unsuited); dataTask.cancel()
        case nil: break
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard !isOver, state != .unsuited else { return }
        // Something short that isn't a broadcast is an error page or a list.
        if state == .opening { set(fresh > 0 && error == nil ? .unsuited : .failed); return }
        tries += 1
        self.task = nil
        guard tries <= 6 else { set(.failed); return }
        // What was kept stays, so going back works across the gap.
        let wait = hurry ? 0.2 : min(8, pow(2, Double(tries - 1)))
        hurry = false
        DispatchQueue.global().asyncAfter(deadline: .now() + wait) { [weak self] in
            self?.work.addOperation { [weak self] in self?.connect() }
        }
    }
}
