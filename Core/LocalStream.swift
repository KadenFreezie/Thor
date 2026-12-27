import Foundation
#if canImport(Glibc)
import Glibc
#else
import Darwin
#endif

/// Hands a recording to a player as a web address that only this device can reach.
/// One of these is made for each time playing starts somewhere, and serves whoever comes with the right address.
final class LocalStream: @unchecked Sendable {
    let url: URL
    private let buffer: LiveBuffer
    private let from: Int64
    private let word: String
    private let lock = NSLock()
    private var door: Int32
    private var guests: Set<Int32> = []
    private var stopped = false

    init?(_ buffer: LiveBuffer, from offset: Int64) {
        #if canImport(Glibc)
        let kind = Int32(SOCK_STREAM.rawValue)
        #else
        let kind = SOCK_STREAM
        #endif
        let door = socket(AF_INET, kind, 0)
        guard door >= 0 else { return nil }
        var place = sockaddr_in()
        place.sin_family = sa_family_t(AF_INET)
        // This device only, on any port that is free.
        place.sin_addr.s_addr = UInt32(0x7F00_0001).bigEndian
        place.sin_port = 0
        var size = socklen_t(MemoryLayout<sockaddr_in>.size)
        let ready = withUnsafeMutablePointer(to: &place) { raw in
            raw.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(door, $0, size) == 0 && listen(door, 4) == 0 && getsockname(door, $0, &size) == 0 }
        }
        let word = UUID().uuidString
        guard ready, let url = URL(string: "http://127.0.0.1:\(UInt16(bigEndian: place.sin_port))/\(word).ts") else { _ = Self.shut(door); return nil }
        self.url = url
        self.buffer = buffer
        self.from = offset
        self.word = word
        self.door = door
        let thread = Thread { [weak self] in
            while true {
                let guest = accept(door, nil, nil)
                guard guest >= 0, let self else { if guest >= 0 { _ = Self.shut(guest) }; if errno == EINTR, guest < 0 { continue }; return }
                self.welcome(guest)
            }
        }
        thread.name = "thor.stream.door"
        thread.start()
    }

    deinit { stop() }

    /// Lets go of every player that is still reading.
    func stop() {
        lock.lock(); defer { lock.unlock() }
        guard !stopped else { return }
        stopped = true
        // Shutting down first wakes the threads that wait on them.
        shutdown(door, Int32(SHUT_RDWR))
        _ = Self.shut(door)
        for guest in guests { shutdown(guest, Int32(SHUT_RDWR)) }
    }

    private var isOver: Bool { lock.lock(); defer { lock.unlock() }; return stopped }

    private static func shut(_ file: Int32) -> Int32 {
        #if canImport(Glibc)
        return Glibc.close(file)
        #else
        return Darwin.close(file)
        #endif
    }

    private func welcome(_ guest: Int32) {
        lock.lock()
        if stopped { lock.unlock(); _ = Self.shut(guest); return }
        guests.insert(guest)
        lock.unlock()
        let thread = Thread { [self] in
            serve(guest)
            lock.lock()
            guests.remove(guest)
            _ = Self.shut(guest)
            lock.unlock()
        }
        thread.name = "thor.stream"
        thread.qualityOfService = .userInitiated
        thread.start()
    }

    private func serve(_ guest: Int32) {
        #if !canImport(Glibc)
        var on: Int32 = 1
        setsockopt(guest, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
        #endif
        var asked = [UInt8]()
        var part = [UInt8](repeating: 0, count: 2048)
        while !asked.suffix(4).elementsEqual([13, 10, 13, 10]) {
            let got = recv(guest, &part, part.count, 0)
            guard got > 0, asked.count < 16_384 else { return }
            asked += part[0..<got]
        }
        let first = String(decoding: asked.prefix { $0 != 13 }, as: UTF8.self).split(separator: " ")
        guard first.count >= 2, first[1].hasPrefix("/\(word).ts") else {
            _ = send(guest, Data("HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\nConnection: close\r\n\r\n".utf8))
            return
        }
        // No length: it goes on for as long as the broadcast does.
        guard send(guest, Data("HTTP/1.1 200 OK\r\nContent-Type: video/mp2t\r\nCache-Control: no-store\r\nAccept-Ranges: none\r\nConnection: close\r\n\r\n".utf8)), first[0] != "HEAD" else { return }
        var at = from
        // A first helping at once, then a steady flow, so that a player that takes all it can get doesn't fill its memory.
        let helping = 16.0 * 1_048_576, flow = 12.0 * 1_048_576
        var room = helping, then = Date()
        while let data = buffer.read(from: &at, most: 128 << 10, until: { self.isOver }) {
            guard send(guest, data) else { return }
            let now = Date()
            room = min(helping, room + now.timeIntervalSince(then) * flow) - Double(data.count)
            then = now
            if room < 0 { Thread.sleep(forTimeInterval: -room / flow) }
        }
    }

    private func send(_ guest: Int32, _ data: Data) -> Bool {
        #if canImport(Glibc)
        let how = Int32(MSG_NOSIGNAL)
        #else
        let how: Int32 = 0
        #endif
        return data.withUnsafeBytes { raw in
            var done = 0
            while done < raw.count {
                #if canImport(Glibc)
                let sent = Glibc.send(guest, raw.baseAddress! + done, raw.count - done, how)
                #else
                let sent = Darwin.send(guest, raw.baseAddress! + done, raw.count - done, how)
                #endif
                if sent <= 0 { if sent < 0, errno == EINTR { continue }; return false }
                done += sent
            }
            return true
        }
    }
}
