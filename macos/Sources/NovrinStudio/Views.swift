import AppKit
import Observation
import StudioCore

/// AppKit has something very old with the same name.
typealias Picture = StudioCore.Picture

/// Files and outlines of the last few pictures, so that a slider does not read everything again.
actor Shelf {
    private var files: [(id: String, data: Data)] = [], masks: [(id: String, mask: Mask)] = []
    private let maker: Maker, work: Work
    init(_ maker: Maker, _ work: Work) { self.maker = maker; self.work = work }

    func data(_ job: Job, keep: Bool) async throws -> Data {
        if let f = files.first(where: { $0.id == job.id }) { return f.data }
        let d = try await apart { _ in try job.read() }
        if keep, !files.contains(where: { $0.id == job.id }) { files.append((job.id, d)); if files.count > 3 { files.removeFirst() } }
        return d
    }
    func mask(_ job: Job, _ data: Data, _ rank: Work.Rank) async throws -> Mask? {
        guard job.steps.cut.isOn else { return nil }
        if let m = masks.first(where: { $0.id == job.id }) { return m.mask }
        let maker = maker, info = job.info, m = try await work.run(rank) { try maker.mask(data, info) }
        if !masks.contains(where: { $0.id == job.id }) { masks.append((job.id, m)); if masks.count > 24 { masks.removeFirst() } }
        return m
    }
}

/// One picture on the screen that follows its steps. The newest wish wins; what is being drawn is still shown, so that a slider can be watched.
@MainActor @Observable final class Box {
    /// `frame`: the straightened picture before cropping.
    enum Kind: Hashable { case result, original, outline, frame }
    struct Wish: Equatable { let job: Job, kind: Kind, side: Int }
    private(set) var image: CGImage?
    private(set) var trouble: String?
    private(set) var isWorking = false
    /// What `image` shows.
    private(set) var shown: Wish?
    @ObservationIgnored private var wish: Wish?
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private let views: Views
    @ObservationIgnored let rank: Work.Rank
    init(_ v: Views, _ r: Work.Rank) { views = v; rank = r }

    func want(_ w: Wish) {
        guard w != wish else { return }
        // Another picture: the old one must not be taken for it
        if w.job.id != shown?.job.id || w.kind != shown?.kind { image = nil; trouble = nil; task?.cancel(); task = nil }
        wish = w
        guard task == nil else { return }
        isWorking = true
        task = Task { [weak self] in
            while let self, let w = self.wish, w != self.shown, !Task.isCancelled {
                do {
                    let i = try await self.views.draw(w, self.rank)
                    guard !Task.isCancelled else { return }
                    self.image = i
                    self.trouble = nil
                } catch is CancellationError { return } catch {
                    guard !Task.isCancelled else { return }
                    self.image = nil
                    self.trouble = Trouble.text(error)
                }
                self.shown = w
            }
            guard !Task.isCancelled else { return }
            self?.isWorking = false
            self?.task = nil
        }
    }
    func forget() { task?.cancel(); task = nil; wish = nil; shown = nil; image = nil; trouble = nil; isWorking = false }
}

/// All pictures on the screen. Small ones are kept for a limited number of pictures.
@MainActor final class Views {
    let maker: Maker, work: Work, shelf: Shelf
    private(set) lazy var stage = Box(self, .seen)
    /// So that a few very large pictures are not unpacked at the same time.
    private let gate = Gate(Limits.dots)
    private var small: [String: Box] = [:], order: [String] = []
    init(_ maker: Maker, _ work: Work) { self.maker = maker; self.work = work; shelf = Shelf(maker, work) }

    func small(_ id: String) -> Box {
        if let b = small[id] { return b }
        let b = Box(self, .normal)
        small[id] = b
        order.append(id)
        if order.count > 400 { small.removeValue(forKey: order.removeFirst())?.forget() }
        return b
    }
    func gated<T: Sendable>(_ dots: Int, first: Bool = false, _ body: () async throws -> T) async throws -> T {
        let held = try await gate.enter(dots, first: first)
        do {
            let r = try await body()
            await gate.leave(held)
            return r
        } catch { await gate.leave(held); throw error }
    }
    fileprivate func draw(_ w: Box.Wish, _ rank: Work.Rank) async throws -> CGImage { try await gated(w.job.info.dots.count, first: rank == .seen) { try await drawNow(w, rank) } }
    private func drawNow(_ w: Box.Wish, _ rank: Work.Rank) async throws -> CGImage {
        let data = try await shelf.data(w.job, keep: rank == .seen), maker = maker, job = w.job, side = w.side
        switch w.kind {
        case .original: return try await work.run(rank) { try maker.original(data, job.info, side: side) }
        case .result, .frame:
            let m = try await shelf.mask(job, data, rank)
            return try await work.run(rank) { try maker.preview(job, data, side: side, found: m) }
        case .outline:
            guard let m = try await shelf.mask(job, data, rank) else { return try await work.run(rank) { try maker.original(data, job.info, side: side) } }
            return try await work.run(rank) { try maker.outline(job, data, side: side, found: m) }
        }
    }
}
