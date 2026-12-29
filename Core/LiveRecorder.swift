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

    init?(_ url: URL, folder: URL = LiveRecorder.home.appendingPathComponent(UUID().uuidString, isDirectory: true), limit: Int64 = LiveRecorder.room()) {
        // Too little room to be of use.
        guard limit > 64 << 20, let buffer = try? LiveBuffer(folder: folder, limit: limit) else { return nil }
        self.buffer = buffer
        self.url = url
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
