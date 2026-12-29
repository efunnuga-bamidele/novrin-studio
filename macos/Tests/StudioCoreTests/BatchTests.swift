import CoreGraphics
import Foundation
import Testing
@testable import StudioCore

private final class Results: @unchecked Sendable {
    private let lock = NSLock()
    private var all: [String: Batch.Outcome] = [:]
    func note(_ id: String, _ o: Batch.Outcome) { lock.withLock { all[id] = o } }
    subscript(id: String) -> Batch.Outcome? { lock.withLock { all[id] } }
    var count: Int { lock.withLock { all.count } }
    var saved: Int { lock.withLock { all.values.filter { if case .saved = $0 { true } else { false } }.count } }
}

@Suite struct BatchTests {
    /// Every picture has a colour of its own, so that a mix-up shows.
    static func colour(_ n: Int) -> Tint { Tint(UInt32(n * 7919 % 0xFFFFFF)) }
    private func run(_ pictures: [Picture], _ folder: URL, names: [String]? = nil, _ clash: Batch.Clash = .number, known: [String: Stamp]? = nil, format: Format = .png, trash: URL? = nil, originals: [Picture]? = nil) async -> Results {
        let names = names ?? Names.all("{name}", pictures.map { ($0.title, nil) }), r = Results()
        let b = Batch(folder: folder, output: output(format), clash: clash, known: known ?? Batch.taken(names.map { "\($0).\(format.ending)" }, in: folder), originals: (originals ?? pictures).map { ($0.file, $0.stamp) }, maker: maker, work: Work(), trash: { url in
            guard let trash else { throw Trouble.refused("no trash here") }
            try FileManager.default.moveItem(at: url, to: trash.appendingPathComponent(UUID().uuidString))
        })
        await b.run(zip(pictures, names).map { Batch.Item(job: $0.job, name: $1) }) { t, o in r.note(t.job.id, o) }
        return r
    }

    @Test func picturesAreNotMixedUpAndBrokenOnesAreListed() async throws {
        let f = Folder(), from = f.sub("from"), to = f.sub("to")
        var all: [Picture] = [], bytes: [URL: Data] = [:]
        for n in 0..<120 {
            let url = from.appendingPathComponent("P\(n).png"), d = Drawings.file(Drawings.plain(40 + n, 30 + n % 7, Self.colour(n)), .png)
            try d.write(to: url)
            var p = try Picture.open(url)
            if n % 3 == 0 { p.place.turn = 1 }
            if n % 4 == 0 { p.steps.size.kind = .times }
            all.append(p)
        }
        // Meanwhile one is changed, one is gone, one has no subject, and one would be too large
        try Drawings.file(Drawings.plain(9, 9, .white), .png).write(to: all[10].file)
        try FileManager.default.removeItem(at: all[20].file)
        all[30].steps.cut.isOn = true
        all[40].steps.size = .init(box: 30_000, 30_000, .fill)
        for p in all { bytes[p.file] = try? Data(contentsOf: p.file) }
        let r = await run(all, to)
        #expect(r.count == 120 && r.saved == 116)
        for (n, word) in [(10, "changed"), (20, "not there"), (30, "No subject"), (40, "too large")] {
            guard case .failed(let why)? = r[all[n].id] else { Issue.record("\(n) was not refused"); continue }
            #expect(why.contains(word), "\(n): \(why)")
            #expect(!FileManager.default.fileExists(atPath: to.appendingPathComponent("P\(n).png").path))
        }
        for (n, p) in all.enumerated() {
            guard case .saved(let url)? = r[p.id] else { continue }
            let i = Pixels(decode(try Data(contentsOf: url))), c = Self.colour(n), k = n % 4 == 0 ? 2 : 1, d = n % 3 == 0 ? p.info.dots.turned : p.info.dots
            #expect(url.lastPathComponent == "P\(n).png" && i.width == d.width * k && i.height == d.height * k)
            #expect(i.isNear(5, 5, [c.red, c.green, c.blue, 1].map { Int(($0 * 255).rounded()) }, 2))
        }
        for p in all { #expect((try? Data(contentsOf: p.file)) == bytes[p.file], "originals are only read") }
        #expect(try FileManager.default.contentsOfDirectory(atPath: to.path).allSatisfy { !$0.hasPrefix(".") })
    }

    @Test func nothingIsReplacedWithoutAYes() async throws {
        let f = Folder(), to = f.sub("to"), bin = f.sub("bin")
        let a = try Picture.open(f.put(Drawings.file(Drawings.plain(20, 20, Tint(0xFF0000)), .png), "a.png"))
        let old = Data("somebody's work".utf8), there = to.appendingPathComponent("a.png")
        func contents(_ n: String) -> Data? { try? Data(contentsOf: to.appendingPathComponent(n)) }
        try old.write(to: there)
        var r = await run([a], to)
        #expect(r.saved == 1 && contents("a.png") == old && contents("a 2.png") != nil)
        r = await run([a], to, .skip)
        #expect(r[a.id] == .skipped && contents("a 3.png") == nil)
        // A yes for a file that was there; since then it became another one
        let known = Batch.taken(["a.png"], in: to)
        try Data("newer work".utf8).write(to: there)
        r = await run([a], to, .replace, known: known, trash: bin)
        #expect(contents("a.png") == Data("newer work".utf8) && contents("a 3.png") != nil)
        // A file that nobody knew about
        r = await run([a], to, .replace, known: [:], trash: bin)
        #expect(contents("a.png") == Data("newer work".utf8) && contents("a 4.png") != nil)
        // Without a Trash nothing is thrown away
        r = await run([a], to, .replace)
        #expect(r.saved == 0 && contents("a.png") == Data("newer work".utf8))
        // And the real yes
        r = await run([a], to, .replace, trash: bin)
        #expect(r.saved == 1 && contents("a.png") != Data("newer work".utf8))
        #expect(try FileManager.default.contentsOfDirectory(at: bin, includingPropertiesForKeys: nil).map { try Data(contentsOf: $0) } == [Data("newer work".utf8)])
        // A link with the name is neither followed nor replaced
        let outside = f.put(old, "outside.png")
        try FileManager.default.removeItem(at: there)
        try FileManager.default.createSymbolicLink(at: there, withDestinationURL: outside)
        r = await run([a], to, .replace, trash: bin)
        #expect(try r.saved == 1 && Data(contentsOf: outside) == old && (try? FileManager.default.destinationOfSymbolicLink(atPath: there.path)) != nil)
    }

    @Test func anOriginalIsNeverReplaced() async throws {
        let f = Folder(), bin = f.sub("bin"), from = f.sub("from")
        var all: [Picture] = []
        for n in ["a.png", "b.png"] { let u = from.appendingPathComponent(n); try Drawings.file(Drawings.plain(20, 20, Tint(0x00FF00)), .png).write(to: u); all.append(try Picture.open(u)) }
        let before = try all.map { try Data(contentsOf: $0.file) }
        // Into the folder of the originals, with a yes to replace, and also with only one of them picked
        for picked in [all, [all[0]]] {
            _ = await run(picked, from, names: picked.map { _ in "b" }.count == 2 ? ["b", "a"] : ["B"], .replace, trash: bin, originals: all)
            #expect(try all.map { try Data(contentsOf: $0.file) } == before)
        }
        // Also not through another name for the same file or the same folder
        let link = f.url.appendingPathComponent("door"), twin = f.sub("twin")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: from)
        try FileManager.default.linkItem(at: all[0].file, to: twin.appendingPathComponent("a.png"))
        _ = await run([all[0]], link, .replace, trash: bin, originals: all)
        _ = await run([all[0]], twin, .replace, trash: bin, originals: all)
        #expect(try all.map { try Data(contentsOf: $0.file) } == before)
        #expect(try FileManager.default.contentsOfDirectory(atPath: bin.path).isEmpty && FileManager.default.contentsOfDirectory(atPath: twin.path).count == 2)
    }

    @Test func aStoppedBatchLeavesOnlyFinishedFiles() async throws {
        let f = Folder(), to = f.sub("to"), url = f.put(Drawings.file(Drawings.scene(.duck, width: 1600, height: 1200), .jpeg), "big.jpg")
        let one = try Picture.open(url), all = (0..<60).map { _ in Picture(file: one.file, stamp: one.stamp, info: one.info) }, r = Results()
        let names = Names.all("n {number}", all.map { ($0.title, nil) })
        let b = Batch(folder: to, output: output(.png), clash: .number, known: [:], originals: [], maker: maker, work: Work())
        let t = Task { await b.run(zip(all, names).map { Batch.Item(job: $0.job, name: $1) }) { i, o in r.note(i.job.id, o) } }
        while r.saved < 3 { try await Task.sleep(for: .milliseconds(5)) }
        t.cancel()
        let start = Date()
        await t.value
        #expect(Date().timeIntervalSince(start) < 0.5 && r.count == 60 && r.saved < 60)
        try await Task.sleep(for: .milliseconds(600))
        let left = try FileManager.default.contentsOfDirectory(atPath: to.path)
        #expect(left.count == r.saved && left.allSatisfy { $0.hasSuffix(".png") && !$0.hasPrefix(".") })
        for n in left { #expect(decode(try Data(contentsOf: to.appendingPathComponent(n))).width == 1600) }
    }

    @Test func aFolderThatCannotBeWrittenIsNamed() async throws {
        let f = Folder(), to = f.sub("shut"), a = try Picture.open(f.put(Drawings.file(Drawings.plain(20, 20, .black), .png), "a.png"))
        chmod(to.path, 0o500)
        defer { chmod(to.path, 0o700) }
        #expect(await run([a], to)[a.id] == .failed("macOS does not allow it there."))
        #expect(await run([a], f.url.appendingPathComponent("gone"))[a.id] == .failed("The folder is not there any more."))
    }

    @Test func theGateKeepsCountAndOrder() async throws {
        let g = Gate(10), a = try await g.enter(8)
        let waiting = Task { try await g.enter(500) }
        let stopped = Task { try await g.enter(1) }
        try await Task.sleep(for: .milliseconds(50))
        stopped.cancel()
        await #expect(throws: CancellationError.self) { try await stopped.value }
        await g.leave(a)
        #expect(try await waiting.value == 10)
        await g.leave(10)
        #expect(try await g.enter(10) == 10)
    }
    @Test func aThreadThatHangsDoesNotHoldUpTheOthers() async throws {
        let hanging = (0..<20).map { _ in Task { try await apart { _ in Thread.sleep(forTimeInterval: 10) } } }
        let start = Date()
        #expect(try await apart { _ in 7 } == 7)
        hanging.forEach { $0.cancel() }
        for h in hanging { _ = await h.result }
        #expect(Date().timeIntervalSince(start) < 4)
    }
}

/// `NOVRIN_BIG=1`: the largest picture that is let in, and many large ones. Takes about a minute and much memory, so not every time.
@Suite(.enabled(if: ProcessInfo.processInfo.environment["NOVRIN_BIG"] != nil), .serialized) struct BigTests {
    static func memory() -> Int {
        var i = task_vm_info_data_t(), n = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        _ = withUnsafeMutablePointer(to: &i) { $0.withMemoryRebound(to: integer_t.self, capacity: Int(n)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &n) } }
        return Int(i.phys_footprint >> 20)
    }
    private func run(_ all: [Picture], _ f: Format, _ to: URL) async -> (Results, Int, Double) {
        let names = Names.all("{number}", all.map { ($0.title, nil) }), r = Results(), start = Date()
        let b = Batch(folder: to, output: output(f, 0.8), clash: .number, known: [:], originals: [], maker: maker, work: Work())
        let watch = Task { var m = 0; while !Task.isCancelled { m = max(m, Self.memory()); try? await Task.sleep(for: .milliseconds(20)) }; return m }
        await b.run(zip(all, names).map { Batch.Item(job: $0.job, name: $1) }) { i, o in r.note(i.job.id, o); if case .failed(let why) = o { print("failed", why) } }
        watch.cancel()
        return (r, await watch.value, Date().timeIntervalSince(start))
    }
    @Test func theLargestPicture() async throws {
        let f = Folder(), p = try Picture.open(f.put(Drawings.file(Drawings.quarters(20_000, 10_000), .jpeg, quality: 0.8), "a.jpg"))
        for (n, format) in [Format.jpeg, .png, .heic, .tiff].enumerated() {
            let to = f.sub("to\(n)"), (r, m, t) = await run([p], format, to)
            print("BIG", format, r[p.id]!, m, "MB", t, "s")
            guard case .saved(let u)? = r[p.id] else { Issue.record("\(format)"); continue }
            let i = Pixels(decode(try Data(contentsOf: u)))
            #expect(i.width == 20_000 && corners(i) == ["R", "G", "B", "Y"])
        }
        // 12.5 million dots, four times larger
        var s = try Picture.open(f.put(Drawings.file(Drawings.quarters(4000, 3125), .jpeg), "s.jpg"))
        s.steps.size.kind = .times
        s.steps.size.times = 4
        s.steps.cut.isOn = false
        let (r, m, t) = await run([s], .jpeg, f.sub("four"))
        print("BIG x4", r[s.id]!, m, "MB", t, "s")
        guard case .saved(let u)? = r[s.id] else { Issue.record("x4"); return }
        let i = Pixels(decode(try Data(contentsOf: u)))
        #expect(i.width == 16_000 && i.height == 12_500 && corners(i) == ["R", "G", "B", "Y"])
    }
    @Test func fiveHundredLargePictures() async throws {
        let f = Folder(), one = try Picture.open(f.put(Drawings.file(Drawings.scene(.duck, width: 6000, height: 4000), .jpeg, quality: 0.8), "a.jpg"))
        let all = (0..<500).map { _ in var p = Picture(file: one.file, stamp: one.stamp, info: one.info); p.steps.cut.isOn = true; p.steps.size = .init(box: 2000, 2000, .margin); return p }
        let (r, m, t) = await run(all, .jpeg, f.sub("to"))
        print("BIG 500", r.saved, m, "MB", t, "s")
        #expect(r.saved == 500 && m < 4000)
    }
}
