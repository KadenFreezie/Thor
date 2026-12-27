import Foundation

/// A list being put in order with the remote. What is picked up goes wherever the highlight goes.
struct Arranging<Row> {
    private(set) var rows: [Row]
    /// Where the picked up row is now.
    private(set) var held: Int?
    /// There is something to save.
    private(set) var changed = false
    private var origin: Int?
    /// How many were sent to the top so far. The next one goes below them, so they end up in the order they were sent.
    private var sent = 0

    init(_ rows: [Row] = []) { self.rows = rows }

    mutating func pick(_ at: Int) {
        guard rows.indices.contains(at) else { return }
        held = at
        origin = at
    }

    mutating func drop() {
        held = nil
        origin = nil
    }

    /// The highlight went to another row, maybe several further on.
    mutating func carry(to: Int) {
        guard let held, rows.indices.contains(to) else { return }
        move(held, to: to)
        self.held = to
    }

    /// Back to where it was picked up. Returns that place.
    mutating func putBack() -> Int? {
        guard let held, let origin else { return nil }
        move(held, to: origin)
        drop()
        return origin
    }

    mutating func move(_ at: Int, to: Int) {
        guard at != to, rows.indices.contains(at), rows.indices.contains(to) else { return }
        rows.insert(rows.remove(at: at), at: to)
        changed = true
    }

    mutating func send(_ at: Int) {
        guard rows.indices.contains(at) else { return }
        if at >= sent { sent += 1 }
        move(at, to: sent - 1)
    }

    mutating func saved() { changed = false }
}
