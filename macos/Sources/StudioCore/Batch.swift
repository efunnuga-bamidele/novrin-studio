import Foundation

/// Puts results into a folder.
public struct Batch: Sendable {
    /// What to do with a file that already has the name.
    public enum Clash: String, CaseIterable, Sendable { case number, replace, skip }
    public enum Outcome: Equatable, Sendable {
        case saved(URL)
        case skipped
        case failed(String)
        /// Not done, because it was stopped.
        case stopped
    }
    /// Grows when pictures are opened while an export runs.
    public final class Originals: @unchecked Sendable {
        private let lock = NSLock()
        private var all: [(path: String, stamp: Stamp)] = []
        public init(_ p: [(URL, Stamp)]) { add(p) }
        public func add(_ p: [(URL, Stamp)]) {
            // An open picture has its true path already. Asking the disk could hold up the window
            let new = p.map { (path: $0.0.path, stamp: $0.1) }
            lock.withLock { all += new }
        }
        func has(_ path: String, _ now: Stamp) -> Bool { lock.withLock { all }.contains { $0.stamp.isSameFile(now) || $0.path.compare(path, options: .caseInsensitive) == .orderedSame } }
    }
    public struct Item: Sendable {
        public let job: Job
        /// Without ending.
        public let name: String
        public init(job: Job, name: String) { self.job = job; self.name = name }
    }

    public let folder: URL
    public let output: Output
    public let clash: Clash
    /// The files that had one of the names when the user was asked. Only these may be replaced.
    public let known: [String: Stamp]
    /// Pictures that are open: never a place to write to.
    public let originals: Originals
    let maker: Maker
    let work: Work
    /// Puts a file into the Trash.
    var trash: @Sendable (URL) throws -> Void = { try FileManager.default.trashItem(at: $0, resultingItemURL: nil) }

    public init(folder: URL, output: Output, clash: Clash, known: [String: Stamp], originals: Originals, maker: Maker, work: Work, trash: (@Sendable (URL) throws -> Void)? = nil) {
        self.folder = folder; self.output = output; self.clash = clash; self.known = known; self.originals = originals; self.maker = maker; self.work = work
        if let trash { self.trash = trash }
    }

    /// Which of the names are taken in the folder now, by what.
    public static func taken(_ names: [String], in folder: URL) -> [String: Stamp] {
        var r: [String: Stamp] = [:]
        for n in names { r[n] = Disk.stamp(folder.appendingPathComponent(n)) }
        return r
    }

    /// Does all of them, a few at a time, and says about each what became of it. What is finished when it is stopped stays.
    public func run(_ items: [Item], _ tell: @escaping @Sendable (Item, Outcome) -> Void) async {
        let gate = Gate(Limits.dots), names = Set(items.map { Names.key($0.name) }), folder = folder
        _ = try? await apart { _ in Disk.sweep(folder) }
        await withTaskGroup(of: Void.self) { group in
            var waiting = items.makeIterator()
            func next() -> Bool {
                guard let t = waiting.next() else { return false }
                group.addTask { tell(t, await self.one(t, gate, names)) }
                return true
            }
            for _ in 0..<Work.width where !next() { break }
            while await group.next() != nil { _ = next() }
        }
    }

    private func one(_ t: Item, _ gate: Gate, _ names: Set<String>) async -> Outcome {
        do {
            try Task.checkCancellation()
            let ending = output.format.ending, file = "\(t.name).\(ending)"
            if clash == .skip, known[file] != nil { return .skipped }
            let plan = try t.job.plan()
            // Read first: a disk that does not answer must not hold up the others
            let job = t.job, data = try await apart { _ in try job.read() }
            return .saved(try await gate.hold(max(plan.source.count, plan.result.count)) { try await make(t, data, ending, names) })
        } catch is CancellationError { return .stopped } catch { return .failed(Trouble.text(error)) }
    }
    private func make(_ t: Item, _ data: Data, _ ending: String, _ names: Set<String>) async throws -> URL {
        let job = t.job
        let made = try await work.run(.later) { try maker.make(job, data, output) }
        // From here on a Stop waits: either the file is complete under its name, or nothing is left of it
        return try await apart(grace: 10) { isOff in try put(made, t.name, ending, names, isOff) }
    }

    /// Writes a new file beside the place, and gives it its name last.
    /// `names`: those of all results. A free number is never one that another result is called by.
    func put(_ data: Data, _ name: String, _ ending: String, _ names: Set<String>, _ isOff: @Sendable () -> Bool) throws -> URL {
        if isOff() { throw CancellationError() }
        let part = folder.appendingPathComponent(Disk.partial + UUID().uuidString)
        try Disk.write(data, to: part)
        defer { unlink(part.path) }
        if isOff() { throw CancellationError() }
        var place = folder.appendingPathComponent("\(name).\(ending)"), isInTrash = false
        if clash == .replace, mayReplace(place) {
            do { try trash(place) } catch { throw Trouble.refused("The old file could not be moved to the Trash: \(error.localizedDescription)") }
            isInTrash = true
        }
        var n = 2
        while n <= 10_000 {
            do {
                try Disk.takePlace(part, place)
                Disk.sync(folder)
                return place
            } catch Trouble.taken {
                while names.contains(Names.key(Names.numbered(name, n))) { n += 1 }
                place = folder.appendingPathComponent("\(Names.numbered(name, n)).\(ending)")
                n += 1
            } catch {
                throw isInTrash ? Trouble.refused("\(error.text) The old file is in the Trash.") : error
            }
        }
        throw Trouble.taken
    }
    /// Exactly the file the user said yes to, and none of the pictures that are open.
    private func mayReplace(_ place: URL) -> Bool {
        var s = stat()
        guard lstat(place.path, &s) == 0, s.st_mode & S_IFMT == S_IFREG, let now = Disk.stamp(place), known[place.lastPathComponent] == now else { return false }
        return !isOriginal(place, now)
    }
    public func isOriginal(_ place: URL, _ now: Stamp) -> Bool {
        originals.has(place.resolvingSymlinksInPath().path, now)
    }
}
