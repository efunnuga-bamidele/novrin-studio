import Foundation

/// One picture on the desk.
public struct Picture: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let file: URL
    public let stamp: Stamp
    public let info: PictureInfo
    /// A pasted picture, or one from Photos: its file lies in the app's own folder.
    public let isOwn: Bool
    public let title: String
    public var steps = Steps()
    public var place = Place()
    public var strokes: [Stroke] = []

    public init(id: String = UUID().uuidString, file: URL, stamp: Stamp, info: PictureInfo, isOwn: Bool = false, title: String? = nil) {
        self.id = id; self.file = file; self.stamp = stamp; self.info = info; self.isOwn = isOwn; self.title = title ?? file.deletingPathExtension().lastPathComponent
    }
    /// Reads and checks the file. Blocks; not for the main thread.
    public static func open(_ url: URL, isOwn: Bool = false, title: String? = nil) throws -> Picture {
        let file = url.resolvingSymlinksInPath()
        let (data, stamp) = try PictureFile.read(file)
        return Picture(file: file, stamp: stamp, info: try PictureFile.inspect(data), isOwn: isOwn, title: title ?? url.deletingPathExtension().lastPathComponent)
    }
    func with(_ s: Stamp) -> Picture {
        var p = Picture(id: id, file: file, stamp: s, info: info, isOwn: isOwn, title: title)
        p.steps = steps; p.place = place; p.strokes = strokes
        return p
    }
    public var job: Job { Job(id: id, file: file, stamp: stamp, info: info, steps: steps, place: place, strokes: strokes) }
    public var isPlain: Bool { steps == Steps() && place == Place() && strokes.isEmpty }
    /// The part of the picture that the brush and the outline depend on.
    public var plan: Plan? { try? job.plan() }
}

/// All that can be undone: the pictures with their steps, and the recipes.
public struct Desk: Equatable, Sendable {
    public var pictures: [Picture] = []
    public var recipes: [Recipe] = []
    public init() {}
}

/// Changes the desk, and takes changes back.
public struct Editor: Sendable {
    public struct Step: Sendable { public let title: String; let desk: Desk, current: String?, picked: Set<String> }
    public private(set) var desk = Desk()
    public private(set) var undos: [Step] = [], redos: [Step] = []
    /// The picture that is shown.
    public private(set) var current: String?
    /// Those that a change goes to. Holds `current`.
    public private(set) var picked: Set<String> = []
    /// Goes up with every change.
    public private(set) var revision = 0
    private var last: String?
    public static let most = 200

    public init() {}
    public var index: Int? { desk.pictures.firstIndex { $0.id == current } }
    public var picture: Picture? { index.map { desk.pictures[$0] } }

    /// Changes with the same `key` that follow each other, like the pulling of a slider, are one step.
    public mutating func change(_ title: String, key: String? = nil, _ body: (inout Desk) -> Void) {
        let before = Step(title: title, desk: desk, current: current, picked: picked)
        body(&desk)
        guard desk != before.desk else { return }
        if key == nil || key != last { undos.append(before); if undos.count > Self.most { undos.removeFirst() } }
        last = key
        redos = []
        revision += 1
        settle()
    }
    /// The next change is a step of its own.
    public mutating func pause() { last = nil }

    /// Changes every picked picture.
    public mutating func edit(_ title: String, key: String? = nil, _ body: (inout Picture) -> Void) {
        let ids = picked
        change(title, key: key.map { $0 + ids.sorted().joined() }) { d in for n in d.pictures.indices where ids.contains(d.pictures[n].id) { body(&d.pictures[n]) } }
    }
    public mutating func undo() { swap(\.undos, \.redos) }
    public mutating func redo() { swap(\.redos, \.undos) }
    private mutating func swap(_ from: WritableKeyPath<Editor, [Step]>, _ to: WritableKeyPath<Editor, [Step]>) {
        guard let s = self[keyPath: from].popLast() else { return }
        self[keyPath: to].append(Step(title: s.title, desk: desk, current: current, picked: picked))
        desk = s.desk
        current = s.current
        picked = s.picked
        last = nil
        revision += 1
        settle()
    }

    public mutating func add(_ all: [Picture]) {
        guard let first = all.first else { return }
        change(all.count == 1 ? "Add Picture" : "Add Pictures") { $0.pictures += all }
        // An empty desk shows the first one; otherwise the view stays where it is
        if undos.last?.desk.pictures.isEmpty == true { pick([first.id]) }
    }
    public mutating func remove() {
        let ids = picked, at = index ?? 0
        change(ids.count == 1 ? "Take Out Picture" : "Take Out Pictures") { $0.pictures.removeAll { ids.contains($0.id) } }
        let left = desk.pictures
        pick(left.isEmpty ? [] : [left[min(at, left.count - 1)].id])
    }
    /// Without an answer in `ids` the pick stays: something is always shown.
    public mutating func pick(_ ids: Set<String>) {
        let there = desk.pictures.map(\.id).filter(ids.contains)
        guard let first = there.first else { settle(); return }
        picked = Set(there)
        if current == nil || !picked.contains(current!) { current = first }
        last = nil
    }
    public mutating func show(_ id: String) { if desk.pictures.contains(where: { $0.id == id }) { current = id; picked = [id]; last = nil } }
    public mutating func pickAll() { pick(Set(desk.pictures.map(\.id))) }
    public mutating func go(by n: Int) { if let i = index { show(desk.pictures[min(desk.pictures.count - 1, max(0, i + n))].id) } }
    private mutating func settle() {
        let there = Set(desk.pictures.map(\.id))
        picked.formIntersection(there)
        if current.map(there.contains) != true { current = desk.pictures.first { picked.contains($0.id) }?.id ?? desk.pictures.first?.id }
        if let c = current { if picked.isEmpty { picked = [c] } else { picked.insert(c) } } else { picked = [] }
    }

    // MARK: Recipes

    /// The recipe's place goes to all; without one every picture keeps its own. Brush strokes stay.
    public mutating func use(_ r: Recipe) {
        edit("Use “\(r.name)”") { $0.steps = r.steps; if let p = r.place { $0.place = p } }
    }
    /// The shown picture's steps for every picture, without place and strokes.
    public mutating func useForAll() {
        guard let s = picture?.steps else { return }
        change("Same Steps for All") { d in for n in d.pictures.indices { d.pictures[n].steps = s } }
    }
    public mutating func clear() { edit("Start Again") { $0.steps = Steps(); $0.place = Place(); $0.strokes = [] } }
    /// A recipe with the same name gets the new steps. False when there is no room or no name.
    @discardableResult public mutating func keep(_ name: String, withPlace: Bool) -> Bool {
        let name = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(100))
        guard let p = picture, !name.isEmpty else { return false }
        let there = desk.recipes.firstIndex { $0.name.compare(name, options: .caseInsensitive) == .orderedSame }
        guard there != nil || desk.recipes.count < Limits.recipes else { return false }
        change("Save Recipe") { d in
            if let n = there { d.recipes[n].steps = p.steps; d.recipes[n].place = withPlace ? p.place : nil } else { d.recipes.append(Recipe(name: name, steps: p.steps, place: withPlace ? p.place : nil)) }
        }
        return true
    }
    public mutating func deleteRecipe(_ id: String) { change("Delete Recipe") { $0.recipes.removeAll { $0.id == id } } }

    /// What was there when the app started. Not a step.
    public mutating func begin(pictures: [Picture], recipes: [Recipe]) {
        desk.pictures = pictures
        desk.recipes = recipes
        undos = []
        redos = []
        current = nil
        picked = []
        settle()
    }
}
