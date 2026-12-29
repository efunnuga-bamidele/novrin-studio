import Foundation

/// Heavy work on threads of its own, a few at a time. Swift's own threads must not be blocked by it.
public final class Work: Sendable {
    public enum Rank: Sendable { case seen, normal, later }
    public static let width = 3
    private let queue = OperationQueue()

    public init() {
        queue.maxConcurrentOperationCount = Self.width
        queue.qualityOfService = .userInitiated
    }

    /// Throws CancellationError at once when it is called off; what has begun comes to its end unheard.
    public func run<T: Sendable>(_ rank: Rank, _ body: @escaping @Sendable () throws -> T) async throws -> T {
        let once = Once<T>()
        let o = BlockOperation { once.finish(once.isCalledOff ? .failure(CancellationError()) : autoreleasepool { Result { try body() } }) }
        o.queuePriority = rank == .seen ? .veryHigh : rank == .normal ? .normal : .veryLow
        return try await once.wait { queue.addOperation(o) }
    }
}

/// Does something with files on a thread of its own: a few files on a server that does not answer would otherwise hold up everything else.
/// `body` gets a question to ask before a step that cannot be taken back: whether it was called off meanwhile.
/// `grace`: when it is called off, this many seconds are given to come to a proper end, whose answer then counts.
public func apart<T: Sendable>(grace: Double? = nil, _ body: @escaping @Sendable (_ isOff: @Sendable () -> Bool) throws -> T) async throws -> T {
    let once = Once<T>()
    return try await once.wait(grace) {
        let t = Thread { once.finish(autoreleasepool { Result { try body { once.isCalledOff } } }) }
        t.stackSize = 4 << 20
        t.qualityOfService = .userInitiated
        t.start()
    }
}

/// One answer, or being called off, whichever is first.
private final class Once<T: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<T, any Error>?
    private var off = false
    var isCalledOff: Bool { lock.withLock { off } }

    func wait(_ grace: Double? = nil, _ start: () -> Void) async throws -> T {
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { c in
                if begin(c) { start() } else { c.resume(throwing: CancellationError()) }
            }
        } onCancel: { callOff(grace) }
    }
    func finish(_ r: sending Result<T, any Error>) { take()?.resume(with: r) }
    private func begin(_ c: CheckedContinuation<T, any Error>) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if off { return false }
        continuation = c
        return true
    }
    private func callOff(_ grace: Double?) {
        lock.withLock { off = true }
        if let grace {
            DispatchQueue.global().asyncAfter(deadline: .now() + grace) { self.take()?.resume(throwing: Trouble.refused("The disk does not answer. Look in the folder whether the picture is there.")) }
            return
        }
        take()?.resume(throwing: CancellationError())
    }
    private func take() -> CheckedContinuation<T, any Error>? { lock.withLock { defer { continuation = nil }; return continuation } }
}

/// Lets pictures be read and worked on without too many large ones at a time. Every disk has a line of its own for reading, so that one that does not answer holds up only its own pictures.
public actor Passage {
    /// For work whose file is already read.
    public let all: Gate
    private let size: Int
    private var disks: [String: Gate] = [:]
    public init(_ size: Int) { self.size = size; all = Gate(size) }
    public func through<D: Sendable, R: Sendable>(_ file: URL, _ dots: Int, first: Bool, read: @Sendable () async throws -> D, _ body: @Sendable (D) async throws -> R) async throws -> R {
        let name = Disk.volume(file), disk = disks[name] ?? Gate(size)
        disks[name] = disk
        return try await disk.hold(dots, first: first) { let d = try await read(); return try await all.hold(dots, first: first) { try await body(d) } }
    }
}

/// Lets only so much through at a time. Whoever wants more than there is waits; first come, first served.
public actor Gate {
    private let size: Int
    private var free: Int
    private var line: [(id: UUID, need: Int, go: CheckedContinuation<Void, any Error>)] = []
    public init(_ size: Int) { self.size = size; free = size }

    /// Gives back how much was taken: something larger than everything goes alone.
    /// `first`: goes to the head of the line.
    public func enter(_ want: Int, first: Bool = false) async throws -> Int {
        let need = min(size, max(1, want))
        if line.isEmpty || first, free >= need { free -= need; return need }
        let id = UUID()
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (c: CheckedContinuation<Void, any Error>) in
                if Task.isCancelled { c.resume(throwing: CancellationError()) } else { line.insert((id: id, need: need, go: c), at: first ? 0 : line.count) }
            }
        } onCancel: { Task { await self.giveUp(id) } }
        return need
    }
    public nonisolated func hold<R: Sendable>(_ want: Int, first: Bool = false, _ body: @Sendable () async throws -> R) async throws -> R {
        let held = try await enter(want, first: first)
        do {
            let r = try await body()
            await leave(held)
            return r
        } catch { await leave(held); throw error }
    }
    public func leave(_ need: Int) { free += need; pass() }
    private func giveUp(_ id: UUID) {
        guard let n = line.firstIndex(where: { $0.id == id }) else { return }
        line.remove(at: n).go.resume(throwing: CancellationError())
        pass()
    }
    private func pass() { while let f = line.first, free >= f.need { free -= f.need; line.removeFirst(); f.go.resume() } }
}
