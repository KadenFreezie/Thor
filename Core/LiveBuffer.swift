import Foundation
#if canImport(Glibc)
import Glibc
#else
import Darwin
#endif

/// Keeps the last stretch of a live broadcast on disk, so that it can be paused and gone back in.
///
/// The broadcast is written at one end, and played from wherever the viewer is. Both players read it as an
/// ordinary web address on this device, which is what they already know how to do.
final class LiveBuffer: @unchecked Sendable {
    /// A place where playing can start.
    struct Mark: Equatable {
        /// Seconds since the first picture that was kept.
        let time: Double
        let offset: Int64
    }

    struct Status {
        /// The stretch that can be played, in seconds.
        var start = 0.0
        var end = 0.0
        var bytes: Int64 = 0
        /// Nil until enough has arrived to tell whether this is a broadcast stream at all.
        var isBroadcast: Bool?
        var closed = false
    }

    private let folder: URL
    private let limit: Int64
    private let piece: Int64
    private let lock = NSCondition()
    // All of this under the lock.
    private var clock = BroadcastClock()
    private var keys: [Mark] = []
    private var others: [Mark] = []
    private var end: Int64 = 0
    private var start: Int64 = 0
    /// The pieces that are open. An app may only have so many files open at once, and an hour of recording is hundreds of pieces.
    private var files: [Int64: Int32] = [:]
    /// Those pieces, the one that was needed last at the end.
    private var recent: [Int64] = []
    private static let mostOpen = 6
    private var closed = false
    private var broken = false

    /// `limit` is how much to keep, in bytes. `piece` is the size of each file it is kept in.
    init(folder: URL, limit: Int64, piece: Int64 = 16 << 20) throws {
        self.folder = folder
        self.limit = max(limit, piece * 2)
        self.piece = piece
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    deinit { close() }

    var status: Status {
        lock.lock(); defer { lock.unlock() }
        return Status(start: (keys.first ?? others.first)?.time ?? 0, end: clock.time, bytes: end, isBroadcast: broken ? false : clock.isBroadcast, closed: closed)
    }

    // MARK: Writing

    func append(_ data: Data) {
        lock.lock(); defer { lock.broadcast(); lock.unlock() }
        guard !closed, !data.isEmpty else { return }
        for mark in clock.read(data, at: end) {
            if mark.key { keys.append(mark.mark) } else if mark.mark.time - (others.last?.time ?? -1) >= 0.5 { others.append(mark.mark) }
        }
        var done = 0
        while done < data.count {
            let index = end / piece, inside = end % piece, size = min(data.count - done, Int(piece - inside))
            let from = done
            let wrote = file(index, make: true).map { file in data.withUnsafeBytes { pwrite(file, $0.baseAddress! + from, size, off_t(inside)) } } ?? -1
            guard wrote > 0 else {
                // Most likely the Apple TV is full. The oldest piece makes room, as long as there is an older one.
                if start / piece < index { dropOldest(); continue }
                broken = true
                return
            }
            done += wrote
            end += Int64(wrote)
        }
        // Whole files go at once, oldest first.
        while end - start > limit { dropOldest() }
        keys.removeFirst(keys.firstIndex { $0.offset >= start } ?? keys.count)
        others.removeFirst(others.firstIndex { $0.offset >= start } ?? others.count)
    }

    private func dropOldest() {
        let index = start / piece
        shut(index)
        unlink(path(index))
        start = (index + 1) * piece
    }

    /// How many files are open right now.
    var openFiles: Int { lock.lock(); defer { lock.unlock() }; return files.count }

    /// Ends all reading and removes the files.
    func close() {
        lock.lock()
        let was = closed
        closed = true
        for file in files.values { _ = Self.shut(file) }
        files = [:]
        recent = []
        lock.broadcast()
        lock.unlock()
        if !was { try? FileManager.default.removeItem(at: folder) }
    }

    private func path(_ index: Int64) -> String { folder.appendingPathComponent("\(index).ts").path }
    private static func shut(_ file: Int32) -> Int32 {
        #if canImport(Glibc)
        return Glibc.close(file)
        #else
        return Darwin.close(file)
        #endif
    }

    private func file(_ index: Int64, make: Bool) -> Int32? {
        if let open = files[index] {
            if recent.last != index { recent.removeAll { $0 == index }; recent.append(index) }
            return open
        }
        // A piece is made when its first byte comes. After that it is only ever opened again.
        let fresh = make && end % piece == 0
        let new = open(path(index), fresh ? O_RDWR | O_CREAT | O_TRUNC : O_RDWR, 0o600)
        guard new >= 0 else { return nil }
        files[index] = new
        recent.append(index)
        while recent.count > Self.mostOpen { shut(recent[0]) }
        return new
    }

    private func shut(_ index: Int64) {
        recent.removeAll { $0 == index }
        if let old = files.removeValue(forKey: index) { _ = Self.shut(old) }
    }

    // MARK: Reading

    /// Where to start for a moment: at the last picture before it that stands on its own.
    func mark(at time: Double) -> Mark? {
        lock.lock(); defer { lock.unlock() }
        // Not every broadcast says where those are.
        let list = keys.count > 1 || others.isEmpty ? keys : others
        return list.last { $0.time <= time } ?? list.first
    }

    /// Up to `most` bytes from a place, waiting for them if they are still to come. Nil once there won't be any.
    /// Someone who fell behind what is kept goes on from the oldest there is.
    func read(from offset: inout Int64, most: Int, until gone: () -> Bool = { false }) -> Data? {
        lock.lock(); defer { lock.unlock() }
        while !closed, !gone() {
            if offset < start { offset = (keys.first ?? others.first)?.offset ?? start }
            if offset < end {
                let index = offset / piece, inside = offset % piece, size = min(most, Int(min(piece - inside, end - offset)))
                guard let file = file(index, make: false) else { return nil }
                var data = Data(count: size)
                let got = data.withUnsafeMutableBytes { pread(file, $0.baseAddress!, size, off_t(inside)) }
                guard got > 0 else { return nil }
                offset += Int64(got)
                return got == size ? data : data.prefix(got)
            }
            _ = lock.wait(until: Date(timeIntervalSinceNow: 0.25))
        }
        return nil
    }
}

/// Follows a broadcast's own clock, and notes where playing can start.
struct BroadcastClock {
    var time: Double { Double(passed) / 90_000 }
    private(set) var isBroadcast: Bool?
    private var passed: Int64 = 0
    /// Packets in a row that were where they should be.
    private var steady = 0
    private var rest = Data()
    private var pid: Int?
    private var last: Int64?
    /// Clocks of other parts of the stream since this one was last heard.
    private var strangers = 0

    mutating func read(_ data: Data, at offset: Int64) -> [(mark: LiveBuffer.Mark, key: Bool)] {
        var marks: [(mark: LiveBuffer.Mark, key: Bool)] = []
        let base = offset - Int64(rest.count)
        rest.append(data)
        var used = 0
        rest.withUnsafeBytes { all in
            func inStep(_ at: Int) -> Bool { all[at] == 0x47 && (at + 188 >= all.count || all[at + 188] == 0x47) && (at + 376 >= all.count || all[at + 376] == 0x47) }
            while all.count - used >= 188 {
                if !inStep(used) {
                    // Web pages and lists of parts never get into step.
                    if isBroadcast == nil, base + Int64(used) > 4096 { isBroadcast = false }
                    used += 1
                    steady = 0
                    continue
                }
                steady += 1
                if steady == 5 { isBroadcast = true }
                let p = UnsafeRawBufferPointer(rebasing: all[used..<used + 188])
                if p[3] & 0x20 != 0, p[4] > 0 {
                    let from = Int(p[1] & 0x1F) << 8 | Int(p[2])
                    let ticks = p[5] & 0x10 != 0 && p[4] >= 7
                    if ticks, let own = pid, own != from {
                        // Another programme in the same stream, or this one after a break in which the provider numbered everything anew.
                        // Then the old clock is never heard again, and time would stand still.
                        strangers += 1
                        if strangers > 100 { pid = nil; last = nil }
                    }
                    if ticks, pid == nil || pid == from {
                        pid = from
                        strangers = 0
                        let now = Int64(p[6]) << 25 | Int64(p[7]) << 17 | Int64(p[8]) << 9 | Int64(p[9]) << 1 | Int64(p[10]) >> 7
                        if let last {
                            var step = now - last
                            if step < -(1 << 32) { step += 1 << 33 } // Starts over every 26 hours.
                            // Anything else is a cut in the broadcast, which takes no time.
                            if step > 0, step < 10 * 90_000 { passed += step }
                        }
                        last = now
                        marks.append((LiveBuffer.Mark(time: time, offset: base + Int64(used)), false))
                    }
                    let body = 5 + Int(p[4])
                    if p[5] & 0x40 != 0, p[1] & 0x40 != 0, body + 4 <= 188, p[body] == 0, p[body + 1] == 0, p[body + 2] == 1, p[body + 3] & 0xF0 == 0xE0, last != nil {
                        marks.append((LiveBuffer.Mark(time: time, offset: base + Int64(used)), true))
                    }
                }
                used += 188
            }
        }
        rest = Data(rest.dropFirst(used))
        return marks
    }
}
