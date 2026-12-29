#if DEBUG
import AppKit
import ImageIO
import StudioCore
import UniformTypeIdentifiers

/// `NOVRIN_SELFTEST=<empty folder>` drives the app through its own keys, buttons, mouse, clipboard and files, with invented pictures in that folder.
/// `NOVRIN_PART=big` does the part with 300 pictures and the changing window size instead. Nothing is shown, and the real files, Trash and clipboard are not touched. Exit code 0 when everything was right.
@MainActor enum SelfTest {
    static let folder = ProcessInfo.processInfo.environment["NOVRIN_SELFTEST"].map { URL(fileURLWithPath: $0, isDirectory: true) }
    private static var bad = 0, checks = 0

    static func runIfAsked(_ app: AppDelegate) -> Bool {
        let e = ProcessInfo.processInfo.environment
        if let photos = e["NOVRIN_CRASH"] { Task { await crash(app, URL(fileURLWithPath: photos)) }; return true }
        guard let folder else { return false }
        Task { try? await Task.sleep(for: .seconds(110)); say("done in time", false); exit(1) }
        Task {
            if e["NOVRIN_PART"] == "big" { await runBig(app, folder) } else { await run(app, folder) }
            print(bad == 0 ? "ok   all \(checks) checks" : "BAD  \(bad) of \(checks) wrong")
            exit(bad == 0 ? 0 : 1)
        }
        return true
    }
    private static func say(_ what: String, _ ok: Bool) { checks += 1; if !ok { bad += 1 }; print(ok ? "ok  " : "BAD ", what); fflush(stdout); if bad == 4 { print("BAD  stopped after four"); exit(1) } }
    private static func expect(_ what: String, within seconds: Double = 8, _ check: () -> Bool) async {
        let end = Date().addingTimeInterval(seconds)
        while !check(), Date() < end { try? await Task.sleep(for: .milliseconds(20)) }
        say(what, check())
    }
    private static func rest(_ s: Double = 0.1) async { try? await Task.sleep(for: .seconds(s)) }

    // MARK: Hands

    /// As the keyboard: our own keys first, the menu with ⌘, then the window.
    private static func press(_ code: UInt16, _ text: String, _ flags: NSEvent.ModifierFlags = [], in w: NSWindow) async {
        let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber, context: nil,
                                 characters: text, charactersIgnoringModifiers: flags.contains(.shift) ? text.uppercased() : text, isARepeat: false, keyCode: code)!
        if flags.contains(.command) { if !w.performKeyEquivalent(with: e), NSApp.mainMenu?.performKeyEquivalent(with: e) != true { w.sendEvent(e) } } else if !delegate.key(e) { w.sendEvent(e) }
        await rest()
    }
    /// Pulls the mouse; places from the window's upper left corner.
    private static func pull(_ all: [CGPoint], in w: NSWindow) async {
        let high = w.contentView!.bounds.height
        var target: NSView?
        for (n, p) in ([all[0]] + all + [all.last!]).enumerated() {
            let type: NSEvent.EventType = n == 0 ? .leftMouseDown : n == all.count + 1 ? .leftMouseUp : .leftMouseDragged
            let e = NSEvent.mouseEvent(with: type, location: NSPoint(x: p.x, y: high - p.y), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
            // The first pull into a window behind others does nothing, and this one is never in front: so straight to the view that lies there
            if n == 0 { let v = w.contentView!.hitTest(e.locationInWindow); target = v is SheetView.Sheet || all.count > 1 ? v : nil }
            if let target { switch type { case .leftMouseDown: target.mouseDown(with: e); case .leftMouseUp: target.mouseUp(with: e); default: target.mouseDragged(with: e) } } else { w.sendEvent(e) }
            await rest(0.02)
        }
        await rest()
    }
    private static func element(_ label: String, in w: NSWindow) -> AnyObject? {
        func find(_ e: AnyObject, _ depth: Int) -> AnyObject? {
            guard depth < 60 else { return nil }
            if e.accessibilityLabel?() == label || e.accessibilityTitle?() == label, e.accessibilityRole?() != .staticText, e.accessibilityRole?() != .group { return e }
            for c in e.accessibilityChildren?() ?? [] { if let r = find(c as AnyObject, depth + 1) { return r } }
            return nil
        }
        return find(w.contentView!, 0)
    }
    /// Clicks a button where it lies on the screen.
    @discardableResult private static func click(_ label: String, in w: NSWindow) async -> Bool {
        await rest(0.15)
        var e: AnyObject?
        for _ in 0..<50 { e = element(label, in: w); if e != nil { break }; await rest(0.04) }
        guard let f = e?.accessibilityFrame?() else { say("there is a button “\(label)”", false); return false }
        let r = w.convertFromScreen(f), high = w.contentView!.bounds.height
        await pull([CGPoint(x: r.midX, y: high - r.midY)], in: w)
        return true
    }
    private static func view<T: NSView>(_: T.Type, in v: NSView) -> T? { v as? T ?? v.subviews.lazy.compactMap { view(T.self, in: $0) }.first }
    private static func memory() -> Int {
        var i = task_vm_info_data_t(), n = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        _ = withUnsafeMutablePointer(to: &i) { $0.withMemoryRebound(to: integer_t.self, capacity: Int(n)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &n) } }
        return Int(i.phys_footprint >> 20)
    }
    /// Red, green, blue and how solid, 0 to 255, at a part of the picture.
    private static func dot(_ i: CGImage?, _ x: Double, _ y: Double) -> [Int] {
        guard let i else { return [] }
        var b = [UInt8](repeating: 0, count: 4)
        b.withUnsafeMutableBytes { CGContext(data: $0.baseAddress, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!.draw(i, in: CGRect(x: -x * Double(i.width), y: -(1 - y) * Double(i.height), width: Double(i.width), height: Double(i.height))) }
        return b.map(Int.init)
    }
    private static func picture(_ u: URL) -> CGImage? { CGImageSourceCreateWithURL(u as CFURL, nil).flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) } }
    private static func files(_ u: URL) -> [String] { ((try? FileManager.default.contentsOfDirectory(atPath: u.path)) ?? []).sorted() }

    /// A second app that works on something and is then killed without warning.
    private static func crash(_ app: AppDelegate, _ photos: URL) async {
        let m = app.main.model
        await app.start()
        m.saveDelay = 0.1
        await m.add(files: [photos])?.value
        m.paint([0.1, 0.1, 0.2, 0.2])
        m.steps("Cut Out") { $0.cut.isOn = true }
        while m.savedRevision < m.editor.revision { await rest(0.02) }
        kill(getpid(), SIGKILL)
    }

    // MARK: The usual part

    private static func run(_ app: AppDelegate, _ root: URL) async {
        let w = app.main.window, m = app.main.model, photos = root.appendingPathComponent("photos"), board = m.around.board
        let made = await Demo.photos(in: photos), before = made.map { try! Data(contentsOf: $0) }
        func command(_ x: Command) { app.command(x.item()) }
        func titles() -> [String] { m.pictures.map(\.title) }
        func folder(_ n: String) -> URL { let u = root.appendingPathComponent(n); try! FileManager.default.createDirectory(at: u, withIntermediateDirectories: true); return u }
        await app.start()
        m.saveDelay = 0.2
        Snapshot.hide(w)
        w.setContentSize(NSSize(width: 1240, height: 780))
        // As VoiceOver asks for it: only then do the buttons have names and places
        NSApp.perform(NSSelectorFromString("accessibilitySetValue:forAttribute:"), with: true, with: "AXEnhancedUserInterface")

        say("nothing real is touched", m.around.library.folder.path.hasPrefix(root.path) && board != .general && !m.around.isReal)
        say("the window cannot get too small", w.contentMinSize.width >= 1000 && w.contentMinSize.height >= 600)
        say("it starts empty", m.pictures.isEmpty && !Command.export.isPossible(m) && Command.open.isPossible(m))
        let second = Process()
        second.executableURL = Bundle.main.executableURL
        try! second.run()
        await expect("a second app with the same data steps aside") { !second.isRunning && second.terminationStatus == 0 }

        // Opening
        board.clearContents()
        board.writeObjects([photos as NSURL])
        say("a folder can be dropped", app.main.drop(board))
        await expect("four pictures, 2 before 10") { titles() == ["Bottle 2", "Duck 3", "Mug 1", "Mug 10"] && m.notices.isEmpty }
        await press(6, "z", .command, in: w)
        say("⌘Z takes them out", m.pictures.isEmpty)
        await press(6, "z", [.command, .shift], in: w)
        say("⇧⌘Z brings them back", m.pictures.count == 4)
        await expect("the first one is on the screen") { m.views.stage.shown?.job.id == m.pictures[0].id && dot(m.views.stage.image, 0.5, 0.5)[3] == 255 }
        await expect("the list shows them all") { m.pictures.allSatisfy { m.views.small($0.id).image != nil } }
        board.clearContents()
        board.setData(before[2], forType: .png)
        w.makeFirstResponder(nil)
        app.main.paste(nil)
        await expect("a picture can be pasted") { m.pictures.count == 5 && m.pictures[4].isOwn }
        m.edit { $0.show(m.pictures[4].id) }
        await press(51, "\u{7f}", in: w)
        say("⌫ takes it out", m.pictures.count == 4)
        board.clearContents()
        app.main.paste(nil)
        say("an empty clipboard is said", m.notices.count == 1)
        m.notices = []
        let odd = folder("odd"), half = odd.appendingPathComponent("Half.jpg"), words = odd.appendingPathComponent("Words.png")
        try! before[0].prefix(before[0].count / 2).write(to: half)
        try! Data("no picture".utf8).write(to: words)
        await m.add(files: [half, words])?.value
        say("damaged files are named and not added", m.pictures.count == 4 && m.notices.contains { $0.text.contains("Half.jpg") && $0.text.contains("Words.png") })
        m.notices = []

        // Steps
        let duck = m.pictures[1].id
        m.edit { $0.show(m.pictures[0].id) }
        await press(124, String(UnicodeScalar(NSRightArrowFunctionKey)!), [.numericPad, .function], in: w)
        say("an arrow key goes to the next picture", m.editor.current == duck)
        await click("Take the background away", in: w)
        await expect("the switch takes the background away") { m.picture!.steps.cut.isOn && dot(m.views.stage.image, 0.05, 0.1).last == 0 && dot(m.views.stage.image, 0.5, 0.62).last == 255 }
        await expect("and the small picture shows it too") { dot(m.views.small(duck).image, 0.05, 0.1).last == 0 }
        await click("Correct with the brush", in: w)
        await expect("the brush shows the whole picture") { m.isPainting && m.views.stage.shown?.kind == .outline && dot(m.views.stage.image, 0.05, 0.1).last == 255 }
        await rest(0.2)
        if let s = view(SheetView.self, in: w.contentView!), let d = s.documentView {
            func at(_ x: Double, _ y: Double) -> CGPoint { let p = d.convert(NSPoint(x: x * d.bounds.width, y: y * d.bounds.height), to: nil); return CGPoint(x: p.x, y: w.contentView!.bounds.height - p.y) }
            await pull([at(0.1, 0.1), at(0.15, 0.1), at(0.2, 0.1)], in: w)
            let line = m.picture!.strokes.first
            say("the mouse paints", m.picture!.strokes.count == 1 && line!.keeps && abs(line!.points[0] - 0.1) < 0.01 && abs(line!.points[1] - 0.1) < 0.01 && abs(line!.points[line!.points.count - 2] - 0.2) < 0.01)
            await click("Take Away", in: w)
            await pull([at(0.5, 0.62)], in: w)
            say("and takes away with one click", m.picture!.strokes.count == 2 && !m.picture!.strokes[1].keeps)
        } else { say("there is a picture to paint on", false) }
        m.isPainting = false
        await expect("what was painted is in the result, what was taken away is not") { dot(m.views.stage.image, 0.15, 0.1).last == 255 && dot(m.views.stage.image, 0.5, 0.62).last == 0 && dot(m.views.stage.image, 0.15, 0.3).last == 0 }
        await press(6, "z", .command, in: w)
        await press(6, "z", .command, in: w)
        say("⌘Z takes back one line at a time", m.picture!.strokes.isEmpty && m.picture!.steps.cut.isOn)

        await click("Crop", in: w)
        await expect("cropping shows the whole picture") { m.views.stage.shown?.kind == .frame && m.views.stage.image != nil }
        // The stage lies between the list and the tools
        let stage = CGRect(x: 204, y: 88, width: 1240 - 204 - 342, height: 780 - 88 - 12), k = min((stage.width - 60) / 1200, (stage.height - 70) / 900)
        let right = CGPoint(x: stage.midX + 600 * k, y: stage.midY)
        await pull([right, CGPoint(x: right.x - 100 * k, y: right.y), CGPoint(x: right.x - 300 * k, y: right.y)], in: w)
        say("the right side can be pulled in: \(m.picture!.place.crop)", abs(m.picture!.place.crop.width - 0.75) < 0.01 && m.picture!.place.crop.height == 1 && m.picture!.place.crop.x == 0)
        let steps = m.editor.undos.count
        await click("Square", in: w)
        say("a square is a square", m.picture!.plan!.result == Dots(900, 900) && m.editor.undos.count == steps + 1)
        await press(15, "r", .command, in: w)
        say("⌘R turns", m.picture!.place.turn == 1)
        await press(37, "l", .command, in: w)
        await click("Whole Picture Again", in: w)
        say("and all is back", m.picture!.place == Place() && m.ratio == nil)

        await click("Size", in: w)
        await click("Enlarge", in: w)
        say("twice as large", m.picture!.plan!.result == Dots(2400, 1800))
        await click("Exact", in: w)
        m.steps("") { $0.size.width = 500; $0.size.height = 400; $0.size.how = .margin }
        await expect("an exact size is shown") { m.views.stage.image.map { abs(Double($0.width) / Double($0.height) - 1.25) < 0.01 } ?? false }
        await press(11, "b", .command, in: w)
        await expect("⌘B shows the original") { m.showsBefore && m.views.stage.shown?.kind == .original && dot(m.views.stage.image, 0.05, 0.1).last == 255 }
        await press(11, "b", .command, in: w)

        // Recipes
        m.edit { $0.keep("Shop", withPlace: false) }
        say("a recipe is on the disk", { if case .value(let r)? = try? m.around.library.recipes() { r.count == 1 && r[0].steps == m.picture!.steps } else { false } }())
        await click("Recipes", in: w)
        await click("Use…", in: w)
        await expect("the recipe is shown on pictures before it is used") { m.sheet == .tryOut(m.editor.desk.recipes[0].id) && w.attachedSheet != nil && m.views.small("try " + duck).image != nil }
        say("until then nothing changes", m.pictures[0].isPlain)
        m.sheet = nil
        await expect("the sheet goes") { w.attachedSheet == nil }
        w.makeFirstResponder(nil)
        app.main.selectAll(nil)
        say("⌘A picks all", m.editor.picked.count == 4)
        m.edit { $0.use($0.desk.recipes[0]) }
        say("a recipe goes to all picked", m.pictures.allSatisfy { $0.steps == m.editor.desk.recipes[0].steps })

        // Exporting
        let out = folder("out")
        m.chooseFolder = { out }
        await press(14, "e", .command, in: w)
        await expect("⌘E asks for what is needed, for all pictures") { m.sheet == .export && m.extent == .all && w.attachedSheet != nil }
        say("photo data is off", !m.output.withCamera && !m.output.withPlace)
        m.output.format = .png
        m.pattern = "Shop {number} {name}"
        let weight = await m.weigh([m.pictures[1]])
        await m.export()?.value
        let names = ["Shop 01 Bottle 2.png", "Shop 02 Duck 3.png", "Shop 03 Mug 1.png", "Shop 04 Mug 10.png"]
        say("four files with the right names", files(out) == names && m.report?.failed.isEmpty == true)
        let results = names.map { picture(out.appendingPathComponent($0)) }
        say("each in its size and clear at the corner", results.allSatisfy { $0?.width == 500 && $0?.height == 400 && dot($0, 0.02, 0.02).last == 0 })
        let colours = results.map { dot($0, 0.5, 0.58) }
        say("and nothing is mixed up: \(colours)", colours[0][2] > 180 && colours[1][0] > 200 && colours[1][1] > 150 && colours[1][2] < 120 && [2, 3].allSatisfy { colours[$0][0] > colours[$0][1] + 60 })
        say("the size said before is the real one", weight?.isExact == true && weight?.bytes == (try? Data(contentsOf: out.appendingPathComponent(names[1])))?.count)
        let raw = names.map { try! Data(contentsOf: out.appendingPathComponent($0)) }
        say("nothing of the photos’ data is in them", raw.allSatisfy { d in !Drawings.secrets.contains { d.range(of: Data($0.utf8)) != nil } } && results.indices.allSatisfy { n in
            let p = CGImageSourceCreateWithData(raw[n] as CFData, nil).flatMap { CGImageSourceCopyPropertiesAtIndex($0, 0, nil) as? [CFString: Any] }
            return p != nil && p![kCGImagePropertyGPSDictionary] == nil
        })
        var asked = 0
        m.answerClash = { asked = $0; return nil }
        await m.export()?.value
        say("taken names are asked about, and Cancel changes nothing", asked == 4 && files(out) == names && m.report == nil)
        m.answerClash = { _ in .skip }
        await m.export()?.value
        say("Skip leaves them", files(out) == names && m.report?.skipped == 4)
        m.answerClash = { _ in .number }
        await m.export()?.value
        say("Keep Both makes new names", files(out).count == 8 && names.indices.allSatisfy { (try? Data(contentsOf: out.appendingPathComponent(names[$0]))) == raw[$0] })
        m.answerClash = { _ in .replace }
        m.steps("") { $0.size.width = 300; $0.size.height = 300 }
        await m.export()?.value
        let bin = root.appendingPathComponent("trash")
        say("Replace puts the old ones into the Trash", files(out).count == 8 && files(bin).count == 4 && picture(out.appendingPathComponent(names[0]))?.width == 300)
        // Right into the folder of the originals, with their names
        m.chooseFolder = { photos }
        m.pattern = "{name}"
        await m.export()?.value
        say("an original is never replaced", zip(made, before).allSatisfy { (try? Data(contentsOf: $0)) == $1 } && files(bin).count == 4 && m.report?.saved.count == 4)
        m.edit { $0.show(duck) }
        m.extent = .shown
        m.chooseFile = { _ in made[2] }
        await m.export()?.value
        say("nor when it is chosen by name", (try? Data(contentsOf: made[2])) == before[2] && files(bin).count == 4)
        for f in files(photos) where !made.contains(where: { $0.lastPathComponent == f }) { try! FileManager.default.removeItem(at: photos.appendingPathComponent(f)) }

        // What goes wrong is said
        let shaky = folder("shaky"), gone = shaky.appendingPathComponent("Gone.png"), other = shaky.appendingPathComponent("Changed.png"), fine = shaky.appendingPathComponent("Fine.png")
        for f in [gone, other, fine] { try! before[2].write(to: f) }
        await m.add(files: [shaky])?.value
        try! FileManager.default.removeItem(at: gone)
        try! before[2].dropLast().write(to: other)
        let three = Array(m.pictures.suffix(3))
        m.edit { $0.pick(Set(three.map(\.id))) }
        m.extent = .picked
        m.chooseFolder = { folder("shakyout") }
        await m.export()?.value
        say("one of three works, two are named with the reason", m.report?.saved.count == 1 && m.report?.failed.map(\.name).sorted() == ["Changed.png", "Gone.png"] && m.report?.failed.allSatisfy { !$0.why.isEmpty } == true && files(folder("shakyout")) == ["Fine.png"])
        m.notices.last?.actions.first?.run()
        await expect("the list of problems opens") { m.sheet == .report && w.attachedSheet != nil }
        m.sheet = nil
        await expect("and closes") { w.attachedSheet == nil }
        m.edit { $0.remove() }

        // A crash
        let p = Process(), data = root.appendingPathComponent("crash")
        p.executableURL = Bundle.main.executableURL
        p.environment = ProcessInfo.processInfo.environment.filter { $0.key != "NOVRIN_SELFTEST" }.merging(["NOVRIN_CRASH": photos.path, "NOVRIN_DATA": data.path]) { $1 }
        try! p.run()
        await expect("another app is killed at work", within: 20) { !p.isRunning && p.terminationReason == .uncaughtSignal }
        func restart() async -> StudioModel { let x = StudioModel(Surroundings(library: Library(folder: data.appendingPathComponent("data")), isReal: false)); await x.begin(); return x }
        let again = await restart()
        say("its pictures come back with their steps", again.pictures.map(\.title) == ["Bottle 2", "Duck 3", "Mug 1", "Mug 10"] && again.pictures[0].steps.cut.isOn && again.pictures[0].strokes.count == 1)
        // Quitting
        again.answerQuit = { .alertSecondButtonReturn }
        let isCalledOff = await !again.readyToQuit()
        say("a quit can be called off", isCalledOff && again.pictures.count == 4 && again.unfinished == 1)
        again.answerQuit = { .alertFirstButtonReturn }
        again.mirror()
        let isKept = await again.readyToQuit(), next = await restart()
        say("kept for next time means everything", isKept && next.pictures == again.pictures && next.pictures[0].place.isMirrored)
        next.answerQuit = { .alertThirdButtonReturn }
        let isGivenUp = await next.readyToQuit(), empty = await restart()
        say("given up means nothing is left", isGivenUp && empty.pictures.isEmpty && empty.notices.isEmpty)
        // A disk that is not connected at one start
        empty.add(files: [photos.appendingPathComponent("Mug 1.jpg")])
        await expect("a picture is opened again") { empty.pictures.count == 1 }
        empty.mirror()
        empty.answerQuit = { .alertFirstButtonReturn }
        _ = await empty.readyToQuit()
        let here = photos.appendingPathComponent("Mug 1.jpg"), away = root.appendingPathComponent("Away.jpg")
        try! FileManager.default.moveItem(at: here, to: away)
        let without = await restart()
        say("a picture that is not there is named", without.pictures.isEmpty && without.notices.contains { $0.text.contains("Mug 1") })
        say("and the app ends without a question", without.endsAtOnce())
        try! FileManager.default.moveItem(at: away, to: here)
        let with = await restart()
        say("with the disk it is there again, with its steps", with.pictures.count == 1 && with.pictures.first?.place.isMirrored == true)
        with.answerQuit = { .alertThirdButtonReturn }
        _ = await with.readyToQuit()
        // A pasted picture may be the only one
        let pasted = await restart()
        pasted.edit { $0.add([try! pasted.around.library.keep(before[2], title: "Pasted")]) }
        say("and the question says that it would be deleted", StudioModel.quitWords(pasted: 1).contains("deletes a picture") && !StudioModel.quitWords(pasted: 0).contains("delete"))
        say("a pasted picture is not given up without a question", pasted.unfinished == 1 && !pasted.endsAtOnce())
        say("the photos were only read", zip(made, before).allSatisfy { (try? Data(contentsOf: $0)) == $1 } && files(photos).count == 4)
        say("no half files are left", !((try? FileManager.default.subpathsOfDirectory(atPath: root.path)) ?? [Disk.partial]).contains { $0.contains(Disk.partial) })
    }

    // MARK: Many

    /// How long the window was not answered at most: a beat on the main thread every 10 ms.
    private final class Pulse: NSObject {
        var longest = 0.0
        private var last = Date(), timer: Timer?
        func start() {
            let t = Timer(timeInterval: 0.01, target: self, selector: #selector(beat), userInfo: nil, repeats: true)
            RunLoop.main.add(t, forMode: .common)
            timer = t
        }
        @objc private func beat() { longest = max(longest, Date().timeIntervalSince(last)); last = Date() }
        func reset() { longest = 0; last = Date() }
    }
    private static func runBig(_ app: AppDelegate, _ root: URL) async {
        let w = app.main.window, m = app.main.model, made = await Demo.photos(in: root.appendingPathComponent("photos")), out = root.appendingPathComponent("out"), many = root.appendingPathComponent("many")
        for u in [out, many] { try! FileManager.default.createDirectory(at: u, withIntermediateDirectories: true) }
        for n in 0..<300 { try! FileManager.default.linkItem(at: made[n % 2], to: many.appendingPathComponent("Photo \(n + 1).\(made[n % 2].pathExtension)")) }
        await app.start()
        Snapshot.hide(w)
        w.setContentSize(NSSize(width: 1240, height: 780))
        let pulse = Pulse()
        pulse.start()
        var most = 0, start = Date()
        func watch(_ t: Task<Void, Never>?) async { pulse.reset(); start = Date(); while !m.running.isEmpty || m.isExporting { try? await Task.sleep(for: .milliseconds(10)); most = max(most, memory()) }; await t?.value }
        let adding = m.add(files: [many])
        await rest(0.05)
        await watch(adding)
        say("300 pictures opened in \(Int(Date().timeIntervalSince(start))) s, the window never waits longer than \(Int(pulse.longest * 1000)) ms", m.pictures.count == 300 && pulse.longest < 0.4)
        m.steps("") { $0.cut.isOn = true; $0.size.kind = .side; $0.size.side = 400 }
        pulse.reset()
        await press(0, "a", [.command, .shift], in: w)
        for n in 0..<20 { m.steps("Light", key: "Light") { $0.tone.light = Double(n) / 40 }; await rest(0.02) }
        m.edit { $0.useForAll() }
        await rest(0.5)
        say("a slider and steps for all: \(Int(pulse.longest * 1000)) ms at most", m.pictures.allSatisfy { $0.steps == m.pictures[0].steps } && pulse.longest < 0.4)
        m.chooseFolder = { out }
        await watch(m.export())
        say("300 cut out and exported in \(Int(Date().timeIntervalSince(start))) s, waiting \(Int(pulse.longest * 1000)) ms at most", m.report?.saved.count == 300 && files(out).count == 300 && pulse.longest < 0.4)
        say("at most \(most) MB of memory", most < 3_000)
        let stopped = root.appendingPathComponent("stopped")
        try! FileManager.default.createDirectory(at: stopped, withIntermediateDirectories: true)
        m.chooseFolder = { stopped }
        let t = m.export()
        await rest(1)
        m.running.first?.stop()
        await t?.value
        let left = files(stopped)
        say("stopped after \(left.count): only whole files are left", m.report!.stopped > 0 && m.report!.saved.count == left.count && !left.contains { $0.hasPrefix(".") } && left.allSatisfy { picture(stopped.appendingPathComponent($0))?.width == 400 })

        // No size of the window may set the layout off without an end
        m.edit { $0.pick([m.pictures[0].id]) }
        m.steps("") { $0.mark.kind = .text; $0.mark.text = "Novrin"; $0.cut.ground = .colour; $0.size.kind = .box; $0.size.how = .margin; $0.frame.round = 0.2 }
        for n in 0..<8 { m.edit { $0.keep("Recipe \(n)", withPlace: false) } }
        m.isPainting = true
        pulse.reset()
        for t in StudioModel.Tool.allCases {
            m.tool = t
            for (n, width) in stride(from: 1040, through: 1500, by: 46).enumerated() { w.setContentSize(NSSize(width: width, height: 660 + n * 17)); await rest(0.012) }
        }
        say("the window can take any size with every tool: \(Int(pulse.longest * 1000)) ms at most", pulse.longest < 0.5)
    }
}
#endif
