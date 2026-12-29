import AppKit
import StudioCore

/// Everything the app can do, once: for the menu bar, the right click, the buttons and the tests.
@MainActor enum Command: Int, CaseIterable {
    case open, export, remove
    case turnLeft, turnRight, mirror, stepsForAll, clear
    case before, fit, actual, next, previous

    var title: String {
        switch self {
        case .open: "Open…"
        case .export: "Export…"
        case .remove: "Take Out of the List"
        case .turnLeft: "Turn Left"
        case .turnRight: "Turn Right"
        case .mirror: "Mirror"
        case .stepsForAll: "Same Steps for All Pictures"
        case .clear: "Start Again with This Picture"
        case .before: "Show the Original"
        case .fit: "Show Whole Picture"
        case .actual: "Show in Real Size"
        case .next: "Next Picture"
        case .previous: "Previous Picture"
        }
    }
    var shortcut: (String, NSEvent.ModifierFlags)? {
        switch self {
        case .open: ("o", .command)
        case .export: ("e", .command)
        case .turnLeft: ("l", .command)
        case .turnRight: ("r", .command)
        case .stepsForAll: ("A", [.command, .shift])
        case .before: ("b", .command)
        case .fit: ("0", .command)
        case .actual: ("1", .command)
        case .next: ("]", .command)
        case .previous: ("[", .command)
        default: nil
        }
    }
    func isOn(_ m: StudioModel) -> Bool? {
        switch self {
        case .before: m.showsBefore
        case .fit: !m.isActual
        case .actual: m.isActual
        default: nil
        }
    }
    func isPossible(_ m: StudioModel) -> Bool {
        guard m.sheet == nil, m.window?.attachedSheet == nil else { return false }
        if self == .open { return true }
        guard let i = m.editor.index else { return false }
        switch self {
        case .next: return i < m.editor.desk.pictures.count - 1
        case .previous: return i > 0
        case .stepsForAll: return m.editor.desk.pictures.count > 1
        case .export: return !m.isExporting
        default: return true
        }
    }
    func run(_ m: StudioModel) {
        guard isPossible(m) else { return }
        switch self {
        case .open: m.askToOpen()
        case .export: m.sheet = .export
        case .remove: m.edit { $0.remove() }
        case .turnLeft: m.turn(-1)
        case .turnRight: m.turn(1)
        case .mirror: m.mirror()
        case .stepsForAll: m.edit { $0.useForAll() }
        case .clear: m.edit { $0.clear() }
        case .before: m.showsBefore.toggle()
        case .fit: m.isActual = false
        case .actual: m.isActual = true
        case .next: m.edit { $0.go(by: 1) }
        case .previous: m.edit { $0.go(by: -1) }
        }
    }
    func item() -> NSMenuItem {
        let i = NSMenuItem(title: title, action: #selector(AppDelegate.command(_:)), keyEquivalent: shortcut?.0 ?? "")
        if let s = shortcut { i.keyEquivalentModifierMask = s.1 }
        i.tag = rawValue
        return i
    }
    static func menus() -> [NSMenuItem] {
        func menu(_ title: String, _ all: [Command?]) -> NSMenuItem {
            let m = NSMenu(title: title), i = NSMenuItem()
            all.forEach { m.addItem($0?.item() ?? .separator()) }
            i.submenu = m
            return i
        }
        return [menu("File", [.open, .export, nil, .remove]), menu("Picture", [.turnLeft, .turnRight, .mirror, nil, .stepsForAll, .clear]), menu("View", [.before, nil, .fit, .actual, nil, .previous, .next])]
    }
}
