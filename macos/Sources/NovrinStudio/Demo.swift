#if DEBUG
import AppKit
import StudioCore
import UniformTypeIdentifiers

/// `NOVRIN_DEMO=1`: everything in a temporary folder of its own. `NOVRIN_DATA=<folder>`: the app's data there. Nothing real is shown or touched.
@MainActor enum Demo {
    private(set) static var root = ""
    static func surroundings() -> Surroundings? {
        let e = ProcessInfo.processInfo.environment, test = SelfTest.folder?.path, data = e["NOVRIN_DATA"]
        guard e["NOVRIN_DEMO"] != nil || e["NOVRIN_SNAPSHOT"] != nil || test != nil || data != nil else { return nil }
        root = test ?? data ?? FileManager.default.temporaryDirectory.path + "/novrin-studio-demo-\(getpid())"
        let bin = root + "/trash"
        try! FileManager.default.createDirectory(atPath: bin, withIntermediateDirectories: true)
        return Surroundings(library: Library(folder: URL(fileURLWithPath: root + "/data")), board: NSPasteboard(name: .init("org.novrin.studio.demo.\(getpid())")), isReal: false,
                            trash: { try FileManager.default.moveItem(at: $0, to: URL(fileURLWithPath: bin + "/" + UUID().uuidString.prefix(4) + " " + $0.lastPathComponent)) })
    }
    /// Only ever the folder made above.
    static func cleanUp() { if root.contains("/novrin-studio-demo-") { try? FileManager.default.removeItem(atPath: root) } }

    /// Invented photos of invented things.
    nonisolated static func photos(in folder: URL) async -> [URL] {
        await Task.detached {
            try! FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let all: [(String, Drawings.Thing, Int, Int, UTType, Int)] = [("Mug 1.jpg", .mug, 2400, 1800, .jpeg, 0), ("Bottle 2.heic", .bottle, 1600, 1200, .heic, 1), ("Duck 3.png", .duck, 1200, 900, .png, 2), ("Mug 10.tif", .mug, 1600, 1200, .tiff, 1)]
            return all.map { name, thing, w, h, type, hue in
                let f = folder.appendingPathComponent(name)
                try! Drawings.file(Drawings.scene(thing, width: w, height: h, hue: hue), type, withSecrets: true).write(to: f)
                return f
            }
        }.value
    }
}

/// `NOVRIN_SNAPSHOT=out.png` draws the window with invented pictures into a file and quits, without showing it.
/// `NOVRIN_SCENE`: `start`, `cut`, `brush`, `crop`, `light`, `size`, `mark`, `recipes`, `try`, `export` or `report`; `NOVRIN_SIZE`: `1240x780` or `smallest`; `NOVRIN_LOOK`: `light` or `dark`.
@MainActor enum Snapshot {
    static func runIfAsked(_ app: AppDelegate) -> Bool {
        let e = ProcessInfo.processInfo.environment
        guard let path = e["NOVRIN_SNAPSHOT"] else { return false }
        Task {
            let w = app.main.window, m = app.main.model
            await app.start()
            hide(w)
            let size = e["NOVRIN_SIZE"] == "smallest" ? [w.contentMinSize.width, w.contentMinSize.height] : (e["NOVRIN_SIZE"] ?? "1240x780").split(separator: "x").compactMap { Double($0) }
            if size.count == 2 { w.setContentSize(NSSize(width: size[0], height: size[1])) }
            let scene = e["NOVRIN_SCENE"] ?? "cut", root = URL(fileURLWithPath: Demo.root)
            if scene != "start" {
                await m.add(files: Demo.photos(in: root.appendingPathComponent("photos")))?.value
                m.steps("Cut Out") { $0.cut.isOn = true }
            }
            @MainActor func recipe() {
                m.steps("") { $0.cut.ground = .colour; $0.cut.colour = Tint(0xF1ECE4); $0.size = .init(box: 2000, 2000, .margin); $0.size.margin = Tint(0xF1ECE4) }
                m.edit { $0.keep("Shop, square", withPlace: false) }
                m.edit { $0.go(by: 1) }
                m.steps("") { $0.mark.kind = .text; $0.mark.text = "© Garden House"; $0.size.kind = .side; $0.size.side = 1600 }
                m.edit { $0.keep("For the blog", withPlace: false); $0.go(by: -1) }
            }
            switch scene {
            case "brush":
                m.isPainting = true
                m.brushKeeps = false
                m.paint([0.62, 0.45, 0.7, 0.55])
                m.brushKeeps = true
                m.paint([0.2, 0.75, 0.32, 0.8])
            case "crop": m.tool = .crop; m.place("") { $0.tilt = 4 }; m.setRatio(1)
            case "light": m.tool = .light; m.steps("") { $0.cut.ground = .blur; $0.tone.light = 0.2; $0.tone.colour = 0.3 }
            case "size": m.tool = .size; m.steps("") { $0.size = .init(box: 1080, 1350, .margin) }
            case "mark": m.tool = .mark; m.steps("") { $0.cut.isOn = false; $0.mark.kind = .text; $0.mark.text = "© Garden House"; $0.frame.width = 0.2; $0.frame.round = 0.15 }
            case "recipes": m.tool = .recipes; recipe()
            case "try": m.tool = .recipes; recipe(); m.edit { $0.pickAll() }; m.sheet = .tryOut(m.editor.desk.recipes[0].id)
            case "export": m.edit { $0.useForAll() }; m.pattern = "Shop {number} {name}"; m.sheet = .export
            case "report":
                let out = root.appendingPathComponent("out")
                try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
                try? Data("other".utf8).write(to: m.pictures[1].file)
                try? FileManager.default.removeItem(at: m.pictures[3].file)
                m.chooseFolder = { out }
                await m.export()?.value
                m.sheet = .report
            default: break
            }
            try? await Task.sleep(for: .seconds(2.5))
            write(w.attachedSheet ?? w, to: path)
            Demo.cleanUp()
            exit(0)
        }
        return true
    }
    static func hide(_ w: NSWindow) {
        w.setFrameAutosaveName("")
        w.alphaValue = 0
        w.ignoresMouseEvents = true
        w.orderFrontRegardless()
    }
    static func write(_ window: NSWindow, to path: String) {
        guard let view = window.contentView, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
    }
}
#endif
