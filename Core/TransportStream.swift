import Foundation

/// Takes a live broadcast stream (MPEG-TS) apart into pictures and sound, ready for Apple's own decoders.
/// Those are what bring real HDR and Dolby Vision to the TV.
final class TransportStream {
    enum Codec: Equatable { case hevc, h264, aac, ac3, eac3, other }

    struct Track: Equatable {
        let pid: Int
        let codec: Codec
        var language: String?
        /// The Dolby Vision configuration record, when the stream announces one.
        var dolby: Data?
        var isVideo: Bool { codec == .hevc || codec == .h264 }
        var isSound: Bool { codec == .aac || codec == .ac3 || codec == .eac3 }
    }

    /// One picture. Times are in 1/90000 of a second and never wrap around.
    struct Picture {
        let pts: Int64
        let dts: Int64
        let key: Bool
        /// The decoder's settings (VPS, SPS, PPS), when this picture carries them.
        let settings: [Data]
        /// Each part with its length in front, the way Apple's decoders want it.
        let data: Data
    }

    struct SoundFormat: Equatable {
        let codec: Codec
        let rate: Int
        let channels: Int
        /// Samples in one packet.
        let samples: Int
    }

    struct Sound {
        let pid: Int
        let pts: Int64
        let format: SoundFormat
        let data: Data
    }

    enum Event { case tracks([Track]), picture(Picture), sound(Sound) }

    private struct Parcel {
        var data = Data()
        var pts: Int64?
        var dts: Int64?
        /// What the header says is still to come; nil for pictures, which don't say.
        var length: Int?
        var broken = false
        var counter: UInt8?
        var started = false
    }

    private(set) var tracks: [Track] = []
    private var rest = Data()
    private var tableID: Int?
    private var sections: [Int: Data] = [:]
    private var parcels: [Int: Parcel] = [:]
    private var splitters: [Int: SoundSplitter] = [:]
    private var lastTime: Int64?
    /// After damage, pictures are left out until one that stands on its own.
    private var waitsForKey = true
    /// Pictures shown before that one lean on what is missing.
    private var firstShown: Int64 = .min
    /// Parts that were left out because data was missing.
    private(set) var damaged = 0

    // MARK: Packets

    func feed(_ data: Data) -> [Event] {
        var events: [Event] = []
        rest.append(data)
        var used = 0
        rest.withUnsafeBytes { all in
            while all.count - used >= 188 {
                if all[used] != 0x47 || (all.count - used > 188 && all[used + 188] != 0x47) {
                    // Out of step: look for two packets in a row.
                    var at = used + 1
                    while at + 188 < all.count, !(all[at] == 0x47 && all[at + 188] == 0x47) { at += 1 }
                    guard at + 188 < all.count else { used = max(used, all.count - 188); return }
                    used = at
                    continue
                }
                packet(UnsafeRawBufferPointer(rebasing: all[used..<used + 188]), &events)
                used += 188
            }
        }
        rest = Data(rest.dropFirst(used))
        return events
    }

    private func packet(_ p: UnsafeRawBufferPointer, _ events: inout [Event]) {
        let start = p[1] & 0x40 != 0, pid = Int(p[1] & 0x1F) << 8 | Int(p[2]), scrambled = p[3] & 0xC0 != 0
        let error = p[1] & 0x80 != 0
        guard p[3] & 0x10 != 0 else { return } // Nothing but filling.
        var at = 4
        var jump = false
        if p[3] & 0x20 != 0 {
            jump = p[4] > 0 && p[5] & 0x80 != 0
            at = 5 + Int(p[4])
        }
        guard at < 188 else { return }
        let body = UnsafeRawBufferPointer(rebasing: p[at..<188])
        if pid == 0 || pid == tableID { table(pid, start, body, &events); return }
        guard let track = tracks.first(where: { $0.pid == pid }), track.isVideo || track.isSound else { return }

        // Taken out rather than copied: with a second hold on it, every packet would copy the whole frame gathered so far.
        var parcel = parcels.removeValue(forKey: pid) ?? Parcel()
        defer { parcels[pid] = parcel }
        let counter = p[3] & 0x0F
        if let last = parcel.counter, !jump {
            if counter == last { return } // Sent twice.
            if counter != (last + 1) & 0x0F { parcel.broken = true }
        }
        parcel.counter = counter
        if error || scrambled { parcel.broken = true }
        if start {
            finish(track, &parcel, &events)
            open(&parcel, body)
        } else if parcel.started {
            parcel.data.append(contentsOf: body)
        }
        if let length = parcel.length, parcel.started, parcel.data.count >= length { finish(track, &parcel, &events) }
    }

    private func open(_ parcel: inout Parcel, _ body: UnsafeRawBufferPointer) {
        parcel.data = Data()
        parcel.pts = nil
        parcel.dts = nil
        parcel.length = nil
        parcel.broken = false
        parcel.started = false
        guard body.count >= 9, body[0] == 0, body[1] == 0, body[2] == 1 else { return }
        let header = 9 + Int(body[8]), length = Int(body[4]) << 8 | Int(body[5])
        guard header <= body.count else { return }
        func time(_ i: Int) -> Int64 {
            Int64(body[i] >> 1 & 7) << 30 | Int64(body[i + 1]) << 22 | Int64(body[i + 2] >> 1) << 15 | Int64(body[i + 3]) << 7 | Int64(body[i + 4] >> 1)
        }
        if body[7] & 0x80 != 0, body.count >= 14 { parcel.pts = unroll(time(9)) }
        if body[7] & 0xC0 == 0xC0, body.count >= 19 { parcel.dts = unroll(time(14)) }
        if length > 0 { parcel.length = max(0, length + 6 - header) }
        parcel.started = true
        parcel.data.append(contentsOf: body[header...])
    }

    /// The clock in the stream starts over every 26 hours. This one keeps counting.
    private func unroll(_ time: Int64) -> Int64 {
        let turn: Int64 = 1 << 33
        guard let last = lastTime else { lastTime = time; return time }
        var best = time + (last / turn) * turn
        if best - last > turn / 2 { best -= turn } else if last - best > turn / 2 { best += turn }
        lastTime = best
        return best
    }

    private func finish(_ track: Track, _ parcel: inout Parcel, _ events: inout [Event]) {
        defer { parcel.started = false; parcel.data = Data(); parcel.length = nil }
        guard parcel.started, !parcel.data.isEmpty else { return }
        if track.isVideo {
            guard !parcel.broken, let pts = parcel.pts else { damaged += 1; waitsForKey = true; return }
            let parts = NALUnits(parcel.data, hevc: track.codec == .hevc)
            if parts.key, waitsForKey { waitsForKey = false; firstShown = pts }
            guard !waitsForKey, pts >= firstShown, !parts.data.isEmpty else { return }
            events.append(.picture(Picture(pts: pts, dts: parcel.dts ?? pts, key: parts.key, settings: parts.settings, data: parts.data)))
        } else {
            let splitter = splitters[track.pid] ?? SoundSplitter(track.codec)
            splitters[track.pid] = splitter
            if parcel.broken { splitter.reset(); damaged += 1 }
            for (pts, format, data) in splitter.split(parcel.data, pts: parcel.pts) {
                events.append(.sound(Sound(pid: track.pid, pts: pts, format: format, data: data)))
            }
        }
    }

    // MARK: Tables

    private func table(_ pid: Int, _ start: Bool, _ body: UnsafeRawBufferPointer, _ events: inout [Event]) {
        if start {
            let skip = 1 + Int(body[0])
            guard skip < body.count else { return }
            sections[pid] = Data(body[skip...])
        } else {
            guard sections[pid] != nil else { return }
            sections[pid]?.append(contentsOf: body)
        }
        guard let section = sections[pid].map({ [UInt8]($0) }), section.count >= 3 else { return }
        let size = 3 + (Int(section[1] & 0x0F) << 8 | Int(section[2]))
        guard section.count >= size, size > 12 else { return }
        sections[pid] = nil
        if pid == 0 {
            guard section[0] == 0 else { return }
            var at = 8
            while at + 4 <= size - 4 {
                if section[at] != 0 || section[at + 1] != 0 {
                    let found = Int(section[at + 2] & 0x1F) << 8 | Int(section[at + 3])
                    if found != tableID { tableID = found; tracks = [] }
                    break
                }
                at += 4
            }
            return
        }
        guard section[0] == 2 else { return }
        var at = 12 + (Int(section[10] & 0x0F) << 8 | Int(section[11]))
        var found: [Track] = []
        while at + 5 <= size - 4 {
            let kind = section[at], pid = Int(section[at + 1] & 0x1F) << 8 | Int(section[at + 2])
            let end = min(size - 4, at + 5 + (Int(section[at + 3] & 0x0F) << 8 | Int(section[at + 4])))
            var codec: Codec
            switch kind {
            case 0x24: codec = .hevc
            case 0x1B: codec = .h264
            case 0x0F: codec = .aac
            case 0x81: codec = .ac3
            case 0x87: codec = .eac3
            default: codec = .other
            }
            var language: String?, dolby: Data?
            var d = at + 5
            while d + 2 <= end {
                let tag = section[d], next = d + 2 + Int(section[d + 1])
                guard next <= end else { break }
                let content = Array(section[(d + 2)..<next])
                switch tag {
                case 0x0A where content.count >= 3: language = String(decoding: content[0..<3], as: UTF8.self)
                case 0x6A where codec == .other: codec = .ac3
                case 0x7A where codec == .other: codec = .eac3
                case 0x05 where codec == .other:
                    switch String(decoding: content.prefix(4), as: UTF8.self) {
                    case "AC-3": codec = .ac3
                    case "EAC3": codec = .eac3
                    case "HEVC": codec = .hevc
                    default: break
                    }
                case 0xB0 where content.count >= 5: dolby = Self.record(content)
                default: break
                }
                d = next
            }
            found.append(Track(pid: pid, codec: codec, language: language, dolby: dolby))
            at = end
        }
        guard found != tracks else { return }
        tracks = found
        parcels = [:]
        splitters = [:]
        waitsForKey = true
        events.append(.tracks(found))
    }

    /// The broadcast descriptor holds the same facts as the record in a file, packed a little differently.
    private static func record(_ d: [UInt8]) -> Data {
        let base = d[3] & 1 != 0
        // Without the base layer, the descriptor names the stream it depends on first.
        let compatible = base ? d[4] >> 4 : d.count >= 7 ? d[6] >> 4 : 0
        return Data([d[0], d[1], d[2], d[3], compatible << 4] + [UInt8](repeating: 0, count: 19))
    }
}

/// Splits a picture into its parts and puts a length in front of each instead of a start code.
struct NALUnits {
    private(set) var key = false
    private(set) var settings: [Data] = []
    private(set) var data = Data()

    init(_ stream: Data, hevc: Bool) {
        var out = Data()
        out.reserveCapacity(stream.count + 64)
        stream.withUnsafeBytes { b in
            var from: Int?
            var at = 0
            func take(_ start: Int, _ stop: Int) {
                var end = stop
                while end > start, b[end - 1] == 0 { end -= 1 }
                guard end - start > (hevc ? 2 : 1) else { return }
                let kind = hevc ? Int(b[start] >> 1 & 0x3F) : Int(b[start] & 0x1F)
                let part = UnsafeRawBufferPointer(rebasing: b[start..<end])
                if hevc ? (32...34).contains(kind) : (7...8).contains(kind) { settings.append(Data(part)); return }
                if kind == (hevc ? 35 : 9) { return } // Only marks where a picture starts.
                if hevc ? (16...23).contains(kind) : kind == 5 { key = true }
                let size = UInt32(part.count)
                out.append(contentsOf: [UInt8(size >> 24), UInt8(size >> 16 & 255), UInt8(size >> 8 & 255), UInt8(size & 255)])
                out.append(contentsOf: part)
            }
            while at + 2 < b.count {
                // A start code can't begin at or before a byte above 1.
                if b[at + 2] > 1 { at += 3; continue }
                if b[at] == 0, b[at + 1] == 0, b[at + 2] == 1 {
                    if let from { take(from, at) }
                    from = at + 3
                    at += 3
                } else { at += 1 }
            }
            if let from { take(from, b.count) }
        }
        data = out
    }
}

/// Cuts a sound stream into packets and works out when each is heard.
final class SoundSplitter {
    private let codec: TransportStream.Codec
    private var rest: [UInt8] = []
    private var next: Double?

    init(_ codec: TransportStream.Codec) { self.codec = codec }

    func reset() { rest = []; next = nil }

    func split(_ data: Data, pts: Int64?) -> [(Int64, TransportStream.SoundFormat, Data)] {
        // The time belongs to the first packet that starts in this piece.
        let carried = rest.count
        rest.append(contentsOf: data)
        var stamp = pts.map(Double.init)
        var out: [(Int64, TransportStream.SoundFormat, Data)] = []
        var at = 0
        while at < rest.count {
            guard let (size, format) = header(at) else {
                if rest.count - at < 8 { break }
                at += 1
                continue
            }
            guard at + size <= rest.count else { break }
            if at >= carried, let time = stamp {
                // Small differences are rounding; keeping our own count avoids clicks.
                if next.map({ abs($0 - time) > 3600 }) ?? true { next = time }
                stamp = nil
            }
            if let time = next {
                out.append((Int64(time.rounded()), format, Data(body(at, size))))
                next = time + Double(format.samples) * 90000 / Double(format.rate)
            }
            at += size
        }
        rest.removeFirst(at)
        return out
    }

    private func body(_ at: Int, _ size: Int) -> ArraySlice<UInt8> {
        // AAC goes to the decoder without its transport header.
        codec == .aac ? rest[(at + (rest[at + 1] & 1 == 1 ? 7 : 9))..<(at + size)] : rest[at..<(at + size)]
    }

    private static let aacRates = [96000, 88200, 64000, 48000, 44100, 32000, 24000, 22050, 16000, 12000, 11025, 8000, 7350]
    private static let rates = [48000, 44100, 32000]
    private static let bitrates = [32, 40, 48, 56, 64, 80, 96, 112, 128, 160, 192, 224, 256, 320, 384, 448, 512, 576, 640]
    private static let layouts = [2, 1, 2, 3, 3, 4, 4, 5]

    /// The size and kind of the packet at a position. Nil when none starts there, or too little of it has arrived.
    private func header(_ at: Int) -> (Int, TransportStream.SoundFormat)? {
        guard at + 8 <= rest.count else { return nil }
        let b = rest[at..<(at + 8)].map(Int.init)
        if codec == .aac {
            guard b[0] == 0xFF, b[1] & 0xF6 == 0xF0, b[2] >> 2 & 15 < Self.aacRates.count else { return nil }
            let size = (b[3] & 3) << 11 | b[4] << 3 | b[5] >> 5, layout = (b[2] & 1) << 2 | b[3] >> 6
            guard size > 9 else { return nil }
            return (size, .init(codec: .aac, rate: Self.aacRates[b[2] >> 2 & 15], channels: layout == 7 ? 8 : max(1, layout), samples: 1024 * ((b[6] & 3) + 1)))
        }
        guard b[0] == 0x0B, b[1] == 0x77 else { return nil }
        // The version tells the two Dolby formats apart, whatever the stream was announced as.
        if b[5] >> 3 <= 10 {
            let rate = b[4] >> 6, code = b[4] & 63
            guard rate < 3, code < 38 else { return nil }
            let kbps = Self.bitrates[code >> 1], hertz = Self.rates[rate]
            let words = rate == 1 ? kbps * 1000 * 1536 / hertz / 16 + (code & 1) : kbps * 1000 * 1536 / hertz / 16
            let layout = b[6] >> 5
            var bit = 3
            if layout & 1 != 0, layout != 1 { bit += 2 }
            if layout & 4 != 0 { bit += 2 }
            if layout == 2 { bit += 2 }
            let low = b[6] >> (7 - bit) & 1
            return (words * 2, .init(codec: .ac3, rate: hertz, channels: Self.layouts[layout] + low, samples: 1536))
        }
        guard b[5] >> 3 <= 16 else { return nil }
        let size = (((b[2] & 7) << 8 | b[3]) + 1) * 2
        let rate = b[4] >> 6, blocks = rate == 3 ? 6 : [1, 2, 3, 6][b[4] >> 4 & 3]
        let hertz = rate == 3 ? [24000, 22050, 16000, 0][b[4] >> 4 & 3] : Self.rates[rate]
        guard hertz > 0, size > 8 else { return nil }
        // Extra channels follow as packets that depend on this one and belong with it.
        var whole = size
        while at + whole + 8 <= rest.count, rest[at + whole] == 0x0B, rest[at + whole + 1] == 0x77, rest[at + whole + 2] >> 6 == 1 {
            whole += ((Int(rest[at + whole + 2] & 7) << 8 | Int(rest[at + whole + 3])) + 1) * 2
        }
        return (whole, .init(codec: .eac3, rate: hertz, channels: Self.layouts[b[4] >> 1 & 7] + (b[4] & 1), samples: blocks * 256))
    }
}
