/// Fixed-capacity FIFO of program counters (engine-spec §3.3).
/// Capacity is exactly maxProcesses, so the queue can never grow past the cap.
/// Ring buffer: pop/push are O(1); pushFront/popBack exist for `Engine.unstep`.

public struct ProcessQueue: Sendable {
    private var storage: [Int]
    private var head: Int = 0
    public private(set) var count: Int = 0

    public init(capacity: Int) {
        storage = Array(repeating: 0, count: max(1, capacity))
    }

    public var capacity: Int { storage.count }
    public var isEmpty: Bool { count == 0 }

    public var front: Int? {
        count > 0 ? storage[head] : nil
    }

    public mutating func popFront() -> Int? {
        guard count > 0 else { return nil }
        let value = storage[head]
        head = (head + 1) % storage.count
        count -= 1
        return value
    }

    /// Append; returns false (dropped) when at capacity.
    public mutating func pushBack(_ value: Int) -> Bool {
        guard count < storage.count else { return false }
        storage[(head + count) % storage.count] = value
        count += 1
        return true
    }

    /// Undo support: restore a previously popped PC to the head.
    public mutating func pushFront(_ value: Int) {
        precondition(count < storage.count, "pushFront on full queue")
        head = (head - 1 + storage.count) % storage.count
        storage[head] = value
        count += 1
    }

    /// Undo support: remove the most recently appended entry.
    @discardableResult
    public mutating func popBack() -> Int? {
        guard count > 0 else { return nil }
        count -= 1
        return storage[(head + count) % storage.count]
    }

    /// Read a logical offset without copying a potentially large queue.
    public subscript(offset: Int) -> Int {
        precondition(offset >= 0 && offset < count)
        return storage[(head + offset) % storage.count]
    }

    /// Queue contents front-to-back (for UI/tests).
    public func toArray() -> [Int] {
        (0..<count).map { self[$0] }
    }
}

extension ProcessQueue: Hashable {
    /// Logical equality: same elements in order, regardless of ring layout.
    public static func == (lhs: ProcessQueue, rhs: ProcessQueue) -> Bool {
        lhs.capacity == rhs.capacity && lhs.count == rhs.count
            && (0..<lhs.count).allSatisfy { lhs[$0] == rhs[$0] }
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(capacity)
        hasher.combine(toArray())
    }
}
