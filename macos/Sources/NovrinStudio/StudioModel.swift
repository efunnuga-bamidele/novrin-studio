import AppKit
import NovrinKit
import Observation
import StudioCore
import UniformTypeIdentifiers

/// The surroundings: the real ones, or made up ones for trying the app out.
@MainActor struct Surroundings {
    var library: Library
    var board = NSPasteboard.general
    var isReal = true
    var trash: @Sendable (URL) throws -> Void = { try FileManager.default.trashItem(at: $0, resultingItemURL: nil) }
}

/// Something that takes a while beside the window.
@MainActor @Observable final class Running: Identifiable {
    let title: String, total: Int
    var done = 0
    @ObservationIgnored var task: Task<Void, Never>?
    init(_ title: String, _ total: Int) { self.title = title; self.total = total }
    @ObservationIgnored var onStop: (() -> Void)?
    func stop() { task?.cancel(); onStop?() }
}

struct Notice: Identifiable {
    struct Action: Identifiable { let title: String, run: @MainActor () -> Void; var id: String { title } }
    let id = UUID()
    let title, text: String
    var actions: [Action] = []
}

/// What became of the last export.
struct Report: Equatable {
    struct Line: Identifiable, Equatable { let id, name, why: String }
    let folder: URL
    let saved: [URL]
    /// Saved under another name than the list said.
    let renamed: Int
    let skipped, stopped: Int
    let failed: [Line]
}

@MainActor @Observable final class StudioModel {
    enum Tool: String, CaseIterable, Identifiable {
        case background, crop, light, size, frame, mark, recipes
        var id: String { rawValue }
        var title: String { switch self { case .background: "Cut Out"; case .crop: "Crop"; case .light: "Light"; case .size: "Size"; case .frame: "Frame"; case .mark: "Watermark"; case .recipes: "Recipes" } }
        var symbol: String { switch self { case .background: "person.and.background.dotted"; case .crop: "crop.rotate"; case .light: "sun.max"; case .size: "arrow.up.left.and.arrow.down.right"; case .frame: "square.dashed.inset.filled"; case .mark: "signature"; case .recipes: "list.star" } }
    }
    enum Sheet: Identifiable, Equatable {
        case export, report
        /// Looks at a recipe on some pictures before it is used.
        case tryOut(String)
        var id: String { switch self { case .export: "export"; case .report: "report"; case .tryOut(let r): r } }
    }
    enum Extent: Hashable { case shown, picked, all }

    private(set) var editor = Editor()
    var tool = Tool.background { didSet { if tool != .background { isPainting = false } } }
    var isPainting = false
    /// Adds with the brush, or takes away.
    var brushKeeps = true
    var brushRadius = 0.03
    /// Width by height that cropping keeps.
    private(set) var ratio: Double?
    var showsBefore = false
    var isActual = false
    var sheet: Sheet?
    var notices: [Notice] = []
    var isTargeted = false
    var isLight = false
    private(set) var running: [Running] = []
    private(set) var isExporting = false
    private(set) var report: Report?

    // For the export
    var output = Output()
    var pattern = "{name}"
    var extent = Extent.all

    @ObservationIgnored let around: Surroundings
    @ObservationIgnored let work = Work()
    @ObservationIgnored let maker: Maker
    @ObservationIgnored let views: Views
    @ObservationIgnored weak var window: NSWindow?
    /// Pictures from last time that are not there now: moved, changed, or on a disk that is not connected. Kept for the next start.
    @ObservationIgnored private(set) var absent: [Picture] = []
    @ObservationIgnored private var originals: Batch.Originals?
    /// Each picture as it was when it was last exported.
    @ObservationIgnored private var exported: [String: Job] = [:]
    @ObservationIgnored private var savesRecipes = true
    @ObservationIgnored private var savesOpen = true
    @ObservationIgnored private var writes = 0
    @ObservationIgnored private var isEnding = false
    @ObservationIgnored private var saving: Task<Void, Never>?
    @ObservationIgnored private(set) var savedRevision = 0
    @ObservationIgnored var saveDelay = 2.0
    // Answers to the Mac's own windows, given by the self-test
    @ObservationIgnored var chooseFolder: (() -> URL?)?
    @ObservationIgnored var chooseFile: ((String) -> URL?)?
    @ObservationIgnored var answerClash: ((Int) -> Batch.Clash?)?
    @ObservationIgnored var answerQuit: (() -> NSApplication.ModalResponse)?

    init(_ around: Surroundings) {
        self.around = around
        maker = Maker(assets: around.library.assets)
        views = Views(maker, work)
    }

    var picture: Picture? { editor.picture }
    var pictures: [Picture] { editor.desk.pictures }

    // MARK: Changing

    func edit(_ body: (inout Editor) -> Void) {
        let before = editor.revision, recipes = editor.desk.recipes, there = originals == nil ? [] : pictures
        // On a copy, so that `body` may look at the model meanwhile
        var e = editor
        body(&e)
        editor = e
        if let originals {
            let known = Set(there.map(\.id))
            originals.add(pictures.filter { !known.contains($0.id) }.map { ($0.file, $0.stamp) })
        }
        guard editor.revision != before else { return }
        if editor.desk.recipes != recipes { saveRecipes() }
        saveSoon()
    }
    /// Changes the steps of all picked pictures.
    func steps(_ title: String, key: String? = nil, _ body: (inout Steps) -> Void) { edit { $0.edit(title, key: key) { body(&$0.steps) } } }
    func place(_ title: String, key: String? = nil, _ body: (inout Place) -> Void) { edit { $0.edit(title, key: key) { body(&$0.place) } } }

    /// What is seen is turned. The crop turns along.
    func turn(_ by: Int) {
        ratio = ratio.map { 1 / $0 }
        place(by > 0 ? "Turn Right" : "Turn Left") { p in
            // Turned after mirroring is the other way round before it
            p.turn = (p.turn + (p.isMirrored ? -by : by) + 4) % 4
            let c = p.crop
            p.crop = by > 0 ? Part(x: 1 - c.y - c.height, y: c.x, width: c.height, height: c.width) : Part(x: c.y, y: 1 - c.x - c.width, width: c.height, height: c.width)
        }
    }
    func mirror() { place("Mirror") { $0.isMirrored.toggle(); $0.tilt = -$0.tilt; $0.crop.x = 1 - $0.crop.x - $0.crop.width } }
    /// The crop for all picked pictures; those of another shape get the largest part of it that keeps the ratio.
    func crop(_ c: Part, key: String? = nil) {
        let ratio = ratio
        edit { e in
            let own = e.picture.map(Self.shape)
            e.edit("Crop", key: key) { p in
                let shape = Self.shape(p)
                p.place.crop = ratio == nil || shape == own ? c : c.shaped(ratio! / shape)
            }
        }
    }
    func setRatio(_ r: Double?) {
        ratio = r
        guard let r else { return }
        edit { $0.edit("Crop") { $0.place.crop = Part.whole.shaped(r / Self.shape($0)) } }
    }
    /// Width by height of the straightened frame.
    static func shape(_ p: Picture) -> Double {
        let d = p.place.turn % 2 == 0 ? p.info.dots : p.info.dots.turned
        return Double(d.width) / Double(d.height)
    }
    func undo() { edit { $0.undo() } }
    func redo() { edit { $0.redo() } }

    /// A line of the brush on the shown picture.
    func paint(_ points: [Float]) {
        guard let id = editor.current, points.count >= 2 else { return }
        if (picture?.strokes.count ?? 0) >= Limits.strokes { say("This picture has \(Limits.strokes) brush marks", "More are not possible. Undo some, or take larger strokes."); return }
        let s = Stroke(keeps: brushKeeps, radius: brushRadius, points: points)
        edit { e in
            e.change(brushKeeps ? "Brush: Keep" : "Brush: Take Away") { d in
                guard let n = d.pictures.firstIndex(where: { $0.id == id }), d.pictures[n].strokes.count < Limits.strokes else { return }
                d.pictures[n].strokes.append(s)
            }
        }
    }

    func say(_ title: String, _ text: String, actions: [Notice.Action] = []) {
        notices.removeAll { $0.title == title }
        notices.append(Notice(title: title, text: text, actions: actions))
        if notices.count > 3 { notices.removeFirst() }
    }

    // MARK: Adding

    enum Source: Sendable {
        case file(URL)
        case data(Data, String)
        var name: String { switch self { case .file(let u): u.lastPathComponent; case .data(_, let n): n } }
    }
    static func sources(on board: NSPasteboard) -> [Source] {
        let files = (board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]) ?? []
        if !files.isEmpty { return files.map(Source.file) }
        for t in [UTType.heic, .jpeg, .png, .tiff, .webP] { if let d = board.data(forType: .init(t.identifier)) { return [.data(d, "Pasted picture")] } }
        return []
    }
    @discardableResult func add(files: [URL]) -> Task<Void, Never>? { add(files.map(Source.file)) }
    @discardableResult func add(_ sources: [Source]) -> Task<Void, Never>? {
        guard !sources.isEmpty else { return nil }
        let library = around.library
        let t = Task {
            // Folders are looked into on a thread of its own as well
            let all: [Source] = (try? await apart { _ in
                Gather.files(sources.compactMap { if case .file(let u) = $0 { u } else { nil } }).map(Source.file) + sources.filter { if case .data = $0 { true } else { false } }
            }) ?? []
            guard !all.isEmpty else { say("No pictures were found", "The folder has no JPEG, PNG, HEIC, TIFF or WebP pictures right in it."); return }
            let room = Limits.pictures - pictures.count, taken = Array(all.prefix(max(0, room)))
            let r = Running("Opening pictures", taken.count)
            running.append(r)
            let inner = Task {
                var opened: [(Int, Picture)] = [], bad: [String] = []
                await withTaskGroup(of: (Int, Result<Picture, any Error>).self) { g in
                    var next = taken.enumerated().makeIterator()
                    func start() -> Bool {
                        guard let (n, s) = next.next() else { return false }
                        g.addTask {
                            do {
                                return (n, .success(try await apart { _ in
                                    switch s {
                                    case .file(let u): try Picture.open(u)
                                    case .data(let d, let name): try library.keep(d, title: name)
                                    }
                                }))
                            } catch { return (n, .failure(error)) }
                        }
                        return true
                    }
                    for _ in 0..<6 where !start() { break }
                    while let (n, x) = await g.next() {
                        r.done += 1
                        switch x {
                        case .success(let p): opened.append((n, p))
                        case .failure(let e): if !(e is CancellationError) { bad.append("“\(taken[n].name)”: \(Trouble.text(e))") }
                        }
                        if !Task.isCancelled { _ = start() }
                    }
                }
                // In the order they were given, whichever was ready first
                let new = opened.sorted { $0.0 < $1.0 }.map(\.1)
                insert(new)
                if !bad.isEmpty { say(bad.count == 1 ? "One file could not be opened" : "\(bad.count) files could not be opened", bad.prefix(4).joined(separator: "\n") + (bad.count > 4 ? "\nand \(bad.count - 4) more" : "")) }
                if new.contains(where: { $0.info.count > 1 && $0.info.kind != "heic" }) { say("Only the first picture is used", "One of the files has several pictures in it.") }
                if all.count > taken.count { say("Not everything was opened", "At most \(Limits.pictures) pictures can be open at a time.") }
            }
            r.task = inner
            await inner.value
            running.removeAll { $0 === r }
        }
        return t
    }
    private func insert(_ new: [Picture]) {
        // Others may have come in meanwhile
        let room = max(0, Limits.pictures - pictures.count - absent.count)
        edit { $0.add(Array(new.prefix(room))) }
        if new.count > room { say("Not everything was opened", "At most \(Limits.pictures) pictures can be open at a time.") }
    }
    /// Photos and Mail only promise their files. They get a place in the app's folder.
    func take(_ promised: [NSFilePromiseReceiver]) {
        let folder = around.library.folder.appendingPathComponent(Library.arriving + UUID().uuidString), queue = OperationQueue(), library = around.library
        guard (try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])) != nil else { return }
        let r = Running("Receiving pictures", promised.count)
        running.append(r)
        for p in promised {
            p.receivePromisedFiles(atDestination: folder, options: [:], operationQueue: queue) { url, error in
                let title = url.deletingPathExtension().lastPathComponent
                let got = Result { () throws -> Picture in
                    if let error { throw error }
                    defer { try? FileManager.default.removeItem(at: url) }
                    return try library.keep(Picture.open(url).job.read(), title: title)
                }
                Task { @MainActor in
                    r.done += 1
                    switch got {
                    case .success(let p): self.insert([p])
                    case .failure(let e): self.say("“\(title)” did not arrive", Trouble.text(e))
                    }
                    if r.done >= r.total { self.running.removeAll { $0 === r } }
                }
            }
        }
        // Stop only takes the line away; what still arrives is added. The empty folder goes at the next start
        r.onStop = { [weak self] in self?.running.removeAll { $0 === r } }
    }
    func paste() {
        let all = Self.sources(on: around.board)
        if all.isEmpty { say("There is no picture on the clipboard", "Copy a picture first, or drag it into the window.") } else { add(all) }
    }
    func askToOpen() {
        let p = NSOpenPanel()
        p.allowedContentTypes = PictureFile.types
        p.allowsMultipleSelection = true
        p.canChooseDirectories = true
        p.message = "Choose pictures, or a folder with pictures. They are only read, never changed."
        guard let window else { return }
        p.beginSheetModal(for: window) { answer in if answer == .OK { self.add(files: p.urls) } }
    }

    // MARK: Pictures for backgrounds and watermarks

    func chooseAsset(_ done: @escaping @MainActor (String) -> Void) {
        guard let window else { return }
        let p = NSOpenPanel()
        p.allowedContentTypes = PictureFile.types
        p.message = "The app keeps a copy of this picture, so that recipes go on working."
        p.beginSheetModal(for: window) { answer in if answer == .OK, let u = p.url { self.asset(u, done) } }
    }
    @discardableResult func asset(_ u: URL, _ done: @escaping @MainActor (String) -> Void) -> Task<Void, Never> {
        let assets = around.library.assets
        return Task { do { done(try await apart { _ in try assets.add(u) }) } catch { say("“\(u.lastPathComponent)” cannot be used", Trouble.text(error)) } }
    }

    // MARK: Exporting

    var chosen: [Picture] {
        switch extent {
        case .shown: picture.map { [$0] } ?? []
        case .picked: pictures.filter { editor.picked.contains($0.id) }
        case .all: pictures
        }
    }
    /// Names without ending, in the order of the list.
    func names(_ all: [Picture]) -> [String] { Names.all(pattern, all.map { ($0.title, $0.plan?.result) }) }

    /// Asks where to, and does it.
    @discardableResult func export() -> Task<Void, Never>? {
        let all = chosen
        guard !all.isEmpty, !isExporting else { return nil }
        let names = names(all), ending = output.format.ending
        if all.count == 1 {
            let suggested = "\(names[0]).\(ending)"
            if let chooseFile { sheet = nil; return chooseFile(suggested).map { one(all[0], $0) } }
            guard let window = window?.attachedSheet ?? window else { return nil }
            let p = NSSavePanel()
            p.nameFieldStringValue = suggested
            p.allowedContentTypes = [UTType(filenameExtension: ending) ?? .image]
            p.message = "The original stays as it is."
            p.beginSheetModal(for: window) { answer in
                guard answer == .OK, let u = p.url else { return }
                self.sheet = nil
                self.one(all[0], u)
            }
            return nil
        }
        if let chooseFolder { sheet = nil; return chooseFolder().map { many(all, names, $0) } }
        guard let window = window?.attachedSheet ?? window else { return nil }
        let p = NSOpenPanel()
        p.canChooseDirectories = true
        p.canChooseFiles = false
        p.canCreateDirectories = true
        p.prompt = "Export Here"
        p.message = "Choose a folder for the \(all.count) results. The originals stay as they are."
        p.beginSheetModal(for: window) { answer in
            guard answer == .OK, let u = p.url else { return }
            self.sheet = nil
            self.many(all, names, u)
        }
        return nil
    }
    /// The Mac's own window has asked already whether a file may be replaced.
    @discardableResult private func one(_ p: Picture, _ place: URL) -> Task<Void, Never> {
        let folder = place.deletingLastPathComponent(), ending = output.format.ending
        // “.jpeg” is as good as “.jpg”
        let isKnown = UTType(filenameExtension: place.pathExtension).map { $0 == UTType(filenameExtension: ending) } ?? false
        let name = isKnown ? place.deletingPathExtension().lastPathComponent : place.lastPathComponent
        return start([Batch.Item(job: p.job, name: name)], folder) { taken in
            // Only when the name in the window was the whole name
            guard taken.isEmpty || "\(name).\(ending)" == place.lastPathComponent else { return .number }
            return .replace
        }
    }
    @discardableResult private func many(_ all: [Picture], _ names: [String], _ folder: URL) -> Task<Void, Never> {
        start(zip(all, names).map { Batch.Item(job: $0.job, name: $1) }, folder) { taken in
            guard !taken.isEmpty else { return .number }
            return await self.ask(taken.count, all.count, folder)
        }
    }
    private func ask(_ taken: Int, _ all: Int, _ folder: URL) async -> Batch.Clash? {
        if let answerClash { return answerClash(taken) }
        let a = NSAlert()
        a.messageText = "\(taken) of the \(all) names \(taken == 1 ? "is" : "are") taken in “\(folder.lastPathComponent)”"
        a.informativeText = "Your opened pictures are never replaced, whatever you choose. Replaced files go to the Trash."
        for t in ["Keep Both", "Skip These", "Replace", "Cancel"] { a.addButton(withTitle: t) }
        a.buttons[2].hasDestructiveAction = true
        guard let window else { return nil }
        return switch await a.beginSheetModal(for: window) { case .alertFirstButtonReturn: .number; case .alertSecondButtonReturn: .skip; case .alertThirdButtonReturn: .replace; default: nil }
    }
    private func start(_ items: [Batch.Item], _ folder: URL, _ decide: @escaping @MainActor ([String: Stamp]) async -> Batch.Clash?) -> Task<Void, Never> {
        isExporting = true
        report = nil
        let r = Running("Exporting", items.count), output = output, originals = Batch.Originals((pictures + absent).map { ($0.file, $0.stamp) })
        self.originals = originals
        running.append(r)
        let t = Task {
            defer { isExporting = false; self.originals = nil; running.removeAll { $0 === r } }
            let names = items.map { "\($0.name).\(output.format.ending)" }
            guard let known = try? await apart({ _ in Batch.taken(names, in: folder) }), let clash = await decide(known), !Task.isCancelled else { return }
            let b = Batch(folder: folder, output: output, clash: clash, known: known, originals: originals, maker: maker, work: work, trash: around.trash)
            var became: [String: Batch.Outcome] = [:]
            let (news, tell) = AsyncStream.makeStream(of: (Batch.Item, Batch.Outcome).self)
            async let all: Void = { await b.run(items) { tell.yield(($0, $1)) }; tell.finish() }()
            for await (i, o) in news {
                r.done += 1
                became[i.job.id] = o
                if case .saved = o { exported[i.job.id] = i.job }
            }
            await all
            finish(items, became, folder, output.format.ending)
        }
        r.task = t
        return t
    }
    private func finish(_ items: [Batch.Item], _ became: [String: Batch.Outcome], _ folder: URL, _ ending: String) {
        var saved: [URL] = [], failed: [Report.Line] = [], skipped = 0, stopped = 0, renamed = 0
        for i in items {
            switch became[i.job.id] {
            case .saved(let u): saved.append(u); if u.lastPathComponent != "\(i.name).\(ending)" { renamed += 1 }
            case .failed(let why): failed.append(.init(id: i.job.id, name: i.job.file.lastPathComponent, why: why))
            case .skipped: skipped += 1
            // Without an answer it was not done
            case .stopped, nil: stopped += 1
            }
        }
        let r = Report(folder: folder, saved: saved, renamed: renamed, skipped: skipped, stopped: stopped, failed: failed)
        report = r
        var words: [String] = []
        if !failed.isEmpty { words.append("\(failed.count) could not be made.") }
        if skipped > 0 { words.append("\(skipped) skipped, because the name was taken.") }
        if stopped > 0 { words.append("\(stopped) not done, because you stopped.") }
        if renamed > 0, saved.count > 1 { words.append("\(renamed) got another number, because the name was taken.") }
        if items.count == 1, let f = failed.first { words = [f.why] } else if words.isEmpty { words = [saved.count == 1 ? "“\(saved[0].lastPathComponent)” in “\(folder.lastPathComponent)”." : "All in “\(folder.lastPathComponent)”."] }
        var actions: [Notice.Action] = []
        if !failed.isEmpty, items.count > 1 { actions.append(.init(title: "Show What Went Wrong") { self.sheet = .report }) }
        if !saved.isEmpty { actions.append(.init(title: "Show in Finder") { if self.around.isReal { NSWorkspace.shared.activateFileViewerSelecting(Array(saved.prefix(50))) } }) }
        say(saved.count == 1 ? "One picture was exported" : saved.isEmpty ? "Nothing was exported" : "\(saved.count) pictures were exported", words.joined(separator: " "), actions: actions)
    }
    /// The size of the file or files, from up to three that are really made. True: exact.
    func weigh(_ all: [Picture]) async -> (bytes: Int, isExact: Bool)? {
        guard !all.isEmpty else { return nil }
        let some = Set([0, all.count / 2, all.count - 1]).map { all[$0] }
        var bytes = 0, dots = 0
        for p in some {
            guard let plan = p.plan else { continue }
            let maker = maker, job = p.job, output = output, n: Int
            do {
                let data = try await views.shelf.data(job, keep: false), mask = try await views.shelf.mask(job, data, .normal)
                n = try await views.passage.all.hold(max(job.info.dots.count, plan.result.count)) { try await work.run(.normal) { try maker.make(job, data, output, found: mask).count } }
            } catch { continue }
            bytes += n
            dots += plan.result.count
        }
        guard dots > 0, !Task.isCancelled else { return nil }
        if all.count == 1 { return (bytes, true) }
        let every = all.reduce(0.0) { $0 + Double($1.plan?.result.count ?? 0) }
        return (Int(Double(bytes) / Double(dots) * every), false)
    }

    // MARK: Keeping

    private func saveRecipes() {
        guard savesRecipes else { return }
        do { try around.library.save(editor.desk.recipes) } catch { say("The recipes could not be saved", Trouble.text(error)) }
    }
    private func saveSoon() {
        guard saving == nil, savesOpen, !isEnding else { return }
        saving = Task {
            try? await Task.sleep(for: .seconds(saveDelay))
            guard !Task.isCancelled else { return }
            await saveNow()
            saving = nil
            if savedRevision != editor.revision { saveSoon() }
        }
    }
    @discardableResult func saveNow() async -> Bool {
        guard savesOpen else { return false }
        let all = pictures + absent, n = editor.revision, library = around.library
        writes += 1
        defer { writes -= 1 }
        do {
            // Waited for, also when it is called off: an old copy must not come after the last one
            try await apart(grace: 10) { _ in try library.save(open: all) }
            savedRevision = n
            return true
        } catch {
            say("The safety copy could not be written", Trouble.text(error))
            savedRevision = n
            return false
        }
    }
    /// Recipes, and what a crash or "Keep Open" left.
    func begin() async {
        let library = around.library
        var recipes: [Recipe] = [], isWhole = true
        do {
            switch try library.recipes() {
            case .value(let all): recipes = all
            case .none: break
            case .newer: savesRecipes = false; isWhole = false; say("Your recipes were made by a newer version", "They are left as they are. Recipes you save now last only until you quit.")
            case .damaged(let u): isWhole = false; say("The file with your recipes is damaged", "It was put aside as “\(u.lastPathComponent)”, and you start with an empty list.")
            }
        } catch { savesRecipes = false; isWhole = false; say("Your recipes cannot be read", Trouble.text(error)) }
        var back: [Picture] = []
        do {
            switch try library.open() {
            case .value(let all):
                (back, absent) = await library.look(all)
            case .none: break
            // Left for the version that made it, with its pasted pictures
            case .newer: savesOpen = false; isWhole = false; say("The pictures from last time belong to a newer version", "They are left as they are. This time, nothing is kept for after a crash.")
            case .damaged(let u): isWhole = false; say("The list of pictures from last time is damaged", "It was put aside as “\(u.lastPathComponent)”. Your picture files were not touched.")
            }
        } catch { savesOpen = false; isWhole = false; say("The pictures from last time cannot be read", Trouble.text(error)) }
        editor.begin(pictures: back, recipes: recipes)
        if isWhole {
            library.tidy(keeping: back + absent)
            library.tidy(assets: Set(recipes.flatMap(\.steps.assets) + (back + absent).flatMap(\.steps.assets)))
        }
        if !back.isEmpty { say("Your pictures from last time are here again", "With all their steps.") }
        if !absent.isEmpty {
            let names = absent.prefix(5).map { "“\($0.title)”" }.joined(separator: ", ") + (absent.count > 5 ? " and \(absent.count - 5) more" : "")
            say(absent.count == 1 ? "One picture from last time is not there" : "\(absent.count) pictures from last time are not there", "\(names): moved, changed, or on a disk that is not connected. The app keeps the steps and looks again at the next start.", actions: [.init(title: "Forget \(absent.count == 1 ? "It" : "Them")") { self.askToForget() }])
        }
    }
    private func askToForget() {
        guard let window else { return }
        let a = NSAlert()
        a.messageText = absent.count == 1 ? "Forget the steps of this picture?" : "Forget the steps of these \(absent.count) pictures?"
        a.informativeText = "This cannot be undone. The picture files are not touched."
        a.addButton(withTitle: "Forget")
        a.addButton(withTitle: "Cancel")
        a.buttons[0].hasDestructiveAction = true
        Task { if await a.beginSheetModal(for: window) == .alertFirstButtonReturn { forgetAbsent() } }
    }
    private func forgetAbsent() {
        absent = []
        notices.removeAll { $0.title.hasSuffix("not there") }
        // Off the disk with the next copy
        Task { await saveNow() }
    }

    /// Pictures with steps that were not exported like this, and pasted ones, of which there may be no other.
    var unfinished: Int { pictures.filter { (!$0.isPlain || $0.isOwn) && exported[$0.id] != $0.job }.count }
    /// Nothing to ask and nothing to wait for: also a Mac that is being shut down need not wait.
    func endsAtOnce() -> Bool {
        guard unfinished == 0, !isExporting, running.isEmpty, writes == 0 else { return false }
        isEnding = true
        saving?.cancel()
        if savesOpen { try? around.library.forgetOpen(but: absent) }
        return true
    }
    static func quitWords(pasted n: Int) -> String {
        "“Keep for Next Time” opens your pictures with all their steps again when you start the app. "
            + (n == 0 ? "The originals are never changed." : "“Give Up Changes” also deletes \(n == 1 ? "a picture" : "\(n) pictures") you pasted or got from another app, for good.")
    }
    /// True when the app may end now.
    func readyToQuit() async -> Bool {
        let n = unfinished
        var keeps = false
        if isExporting || n > 0 {
            let answer: NSApplication.ModalResponse
            if let answerQuit { answer = answerQuit() } else {
                let a = NSAlert()
                a.messageText = isExporting ? "Pictures are still being exported" : n == 1 ? "One picture was not exported" : "\(n) pictures were not exported"
                a.informativeText = Self.quitWords(pasted: pictures.filter { $0.isOwn && exported[$0.id] != $0.job }.count)
                for t in ["Keep for Next Time", "Cancel", "Give Up Changes"] { a.addButton(withTitle: t) }
                a.buttons[2].hasDestructiveAction = true
                guard let window else { return true }
                if let s = window.attachedSheet { window.endSheet(s) }
                window.makeKeyAndOrderFront(nil)
                answer = await a.beginSheetModal(for: window)
            }
            switch answer {
            case .alertFirstButtonReturn: keeps = true
            case .alertThirdButtonReturn: break
            default: return false
            }
        }
        if keeps, !savesOpen {
            say("The pictures cannot be kept this time", "The list from last time belongs to a newer version of the app and is left as it is. Export your pictures, or quit without them.")
            return false
        }
        isEnding = true
        for r in running { r.stop(); await r.task?.value }
        saving?.cancel()
        await saving?.value
        saving = nil
        if keeps {
            // Without a copy the work would be lost
            if await saveNow() { return true }
            isEnding = false
            return false
        }
        if savesOpen { try? around.library.forgetOpen(but: absent) }
        return true
    }
}
