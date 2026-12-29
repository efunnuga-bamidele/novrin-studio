import AppKit
import NovrinKit
import NovrinUI
import StudioCore
import UniformTypeIdentifiers

/// The one window. Takes what is dropped, pasted or sent into it.
@MainActor final class StudioWindow: NSObject, NSWindowDelegate, NSMenuItemValidation {
    let model: StudioModel
    let window: NSWindow

    init(_ model: StudioModel) {
        self.model = model
        window = AppWindow.make(title: "Novrin Studio", minimum: NSSize(width: 1040, height: 660), content: RootView(model: model))
        super.init()
        window.isRestorable = false
        window.delegate = self
        window.registerForDraggedTypes([.fileURL, .tiff, .png] + [UTType.heic, .jpeg, .webP].map { .init($0.identifier) } + NSFilePromiseReceiver.readableDraggedTypes.map { .init($0) })
        model.window = window
    }

    @objc func draggingEntered(_ info: any NSDraggingInfo) -> NSDragOperation {
        guard info.draggingSource == nil, Command.open.isPossible(model) else { return [] }
        model.isTargeted = true
        return .copy
    }
    @objc func draggingUpdated(_ info: any NSDraggingInfo) -> NSDragOperation { model.isTargeted ? .copy : [] }
    @objc func draggingExited(_ info: (any NSDraggingInfo)?) { model.isTargeted = false }
    @objc func draggingEnded(_ info: any NSDraggingInfo) { model.isTargeted = false }
    @objc func performDragOperation(_ info: any NSDraggingInfo) -> Bool { model.isTargeted = false; return drop(info.draggingPasteboard) }
    @discardableResult func drop(_ board: NSPasteboard) -> Bool {
        let all = StudioModel.sources(on: board)
        // A promise comes with a small picture beside it, so files first, then promises
        let isFiles = all.contains { if case .file = $0 { true } else { false } }
        if !isFiles, let promised = board.readObjects(forClasses: [NSFilePromiseReceiver.self]) as? [NSFilePromiseReceiver], !promised.isEmpty { model.take(promised); return true }
        model.add(all)
        return !all.isEmpty
    }

    @objc func paste(_ sender: Any?) { if Command.open.isPossible(model) { model.paste() } }
    @objc func selectAll(_ sender: Any?) { model.edit { $0.pickAll() } }
    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        switch item.action {
        case #selector(paste(_:)): Command.open.isPossible(model)
        case #selector(selectAll(_:)): model.picture != nil && model.sheet == nil
        default: true
        }
    }
    func windowShouldClose(_ sender: NSWindow) -> Bool { NSApp.terminate(nil); return false }
}

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuItemValidation {
    private(set) var main: StudioWindow!
    private var waiting: [URL] = []
    private var isReady = false, isAsking = false, mayEnd = false
    private var appearance: NSKeyValueObservation?
    private var keys: Any?
    private var model: StudioModel { main.model }

    func applicationDidFinishLaunching(_ notification: Notification) {
        #if DEBUG
        let around = Demo.surroundings() ?? Surroundings(library: Library(folder: AppFolder(app: "Novrin Studio").url))
        if let look = ProcessInfo.processInfo.environment["NOVRIN_LOOK"] { NSApp.appearance = NSAppearance(named: look == "dark" ? .darkAqua : .aqua) }
        #else
        let around = Surroundings(library: Library(folder: AppFolder(app: "Novrin Studio").url))
        #endif
        guard isAlone(around.library.folder) else {
            // Another one works with the same files: it comes to the front instead
            NSRunningApplication.runningApplications(withBundleIdentifier: Bundle.main.bundleIdentifier ?? "").first { $0 != .current }?.activate()
            exit(0)
        }
        main = StudioWindow(StudioModel(around))
        NSApp.mainMenu = menu()
        appearance = NSApp.observe(\.effectiveAppearance, options: [.initial, .new]) { [weak self] _, _ in MainActor.assumeIsolated { self?.look() } }
        keys = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in MainActor.assumeIsolated { self?.key(e) == true } ? nil : e }
        #if DEBUG
        if Snapshot.runIfAsked(self) || SelfTest.runIfAsked(self) { return }
        #endif
        Task {
            await start()
            main.window.makeKeyAndOrderFront(nil)
            NSApp.activate()
        }
    }
    func start() async {
        await model.begin()
        isReady = true
        if !waiting.isEmpty { model.add(files: waiting); waiting = [] }
    }
    private func isAlone(_ folder: URL) -> Bool {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        // Held open until the app ends
        let f = Darwin.open(folder.appendingPathComponent(".in-use").path, O_CREAT | O_RDWR | O_CLOEXEC | O_NOFOLLOW, 0o600)
        return f < 0 || flock(f, LOCK_EX | LOCK_NB) == 0
    }
    private func look() { main?.model.isLight = NSApp.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .aqua }

    /// ⌫ and the arrows, when nobody is writing.
    func key(_ e: NSEvent) -> Bool {
        guard let w = main?.window, w === e.window, w.attachedSheet == nil, !(w.firstResponder is NSText), e.modifierFlags.intersection([.command, .control, .option]).isEmpty, model.picture != nil else { return false }
        // A slider that has the keyboard moves itself
        if w.firstResponder is NSControl, !(w.firstResponder is NSTableView) { return false }
        switch e.keyCode {
        case 51, 117: Command.remove.run(model); return true
        case 123: Command.previous.run(model); return true
        case 124: Command.next.run(model); return true
        case 125, 126:
            // The list does this itself, also with ⇧
            if w.firstResponder is NSTableView { return false }
            (e.keyCode == 125 ? Command.next : .previous).run(model)
            return true
        default: return false
        }
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        let files = urls.filter(\.isFileURL)
        guard isReady else { waiting += files; return }
        model.add(files: files)
        main.window.makeKeyAndOrderFront(nil)
    }
    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool { true }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool { if isReady { main.window.makeKeyAndOrderFront(nil) }; return true }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard main != nil, isReady, !mayEnd else { return .terminateNow }
        guard !isAsking else { return .terminateCancel }
        if model.endsAtOnce() { return .terminateNow }
        isAsking = true
        // Not terminateLater: that would stop the question from being drawn on some systems
        Task {
            mayEnd = await model.readyToQuit()
            isAsking = false
            if mayEnd { NSApp.terminate(nil) }
        }
        return .terminateCancel
    }

    // MARK: Menu

    private func menu() -> NSMenu {
        let all = MainMenu.make(app: "Novrin Studio", extra: Command.menus())
        guard let edit = all.items.first(where: { $0.submenu?.title == "Edit" }), let e = edit.submenu else { return all }
        all.removeItem(edit)
        all.insertItem(edit, at: 2)
        e.item(withTitle: "Undo")?.action = #selector(undoStep(_:))
        e.item(withTitle: "Redo")?.action = #selector(redoStep(_:))
        e.item(withTitle: "Redo")?.keyEquivalent = "Z"
        return all
    }
    private var isTyping: Bool { NSApp.keyWindow?.firstResponder is NSText }

    @objc func command(_ sender: NSMenuItem) { if let c = Command(rawValue: sender.tag) { c.run(model) } }
    @objc func undoStep(_ sender: Any?) {
        if isTyping, let u = NSApp.keyWindow?.firstResponder?.undoManager, u.canUndo { u.undo() } else if model.sheet == nil { model.undo() }
    }
    @objc func redoStep(_ sender: Any?) {
        if isTyping, let u = NSApp.keyWindow?.firstResponder?.undoManager, u.canRedo { u.redo() } else if model.sheet == nil { model.redo() }
    }
    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        guard main != nil else { return false }
        switch item.action {
        case #selector(undoStep(_:)):
            item.title = model.editor.undos.last.map { isTyping ? "Undo" : "Undo \($0.title)" } ?? "Undo"
            return isTyping || !model.editor.undos.isEmpty && model.sheet == nil
        case #selector(redoStep(_:)):
            item.title = model.editor.redos.last.map { isTyping ? "Redo" : "Redo \($0.title)" } ?? "Redo"
            return isTyping || !model.editor.redos.isEmpty && model.sheet == nil
        case #selector(command(_:)):
            guard let c = Command(rawValue: item.tag) else { return false }
            if let on = c.isOn(model) { item.state = on ? .on : .off }
            return c.isPossible(model)
        default: return true
        }
    }
}

IconExport.runIfAsked(emblem: .studio, palette: .studio)
let delegate = AppDelegate()
NSApplication.shared.delegate = delegate
NSApp.setActivationPolicy(.regular)
NSApp.run()
