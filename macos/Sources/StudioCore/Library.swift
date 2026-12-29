import Foundation

/// The app's own folder: recipes, the open pictures for after a crash, pasted pictures, and pictures for recipes.
public struct Library: Sendable {
    public let folder: URL
    public init(folder: URL) { self.folder = folder }
    public var assets: Assets { Assets(folder: folder.appendingPathComponent("Pictures")) }
    public var pasted: URL { folder.appendingPathComponent("Pasted") }
    private var recipesFile: URL { folder.appendingPathComponent("recipes.json") }
    private var deskFile: URL { folder.appendingPathComponent("open.json") }

    private struct RecipesFile: Codable { var format = "novrin-studio-recipes", version = 1, recipes: [Recipe] }
    private struct DeskFile: Codable { var format = "novrin-studio-open", version = 1, pictures: [Picture] }
    private struct Head: Decodable { let format: String, version: Int }

    public enum Loaded<T: Sendable>: Sendable {
        case value(T)
        case none
        /// Left alone, and not to be written to.
        case newer
        /// Moved aside.
        case damaged(URL)
    }

    public func recipes() throws -> Loaded<[Recipe]> {
        switch try load(recipesFile, "novrin-studio-recipes", RecipesFile.self) {
        case .value(let f):
            // Two with the same mark would be changed together
            var seen = Set<String>()
            return .value(f.recipes.prefix(Limits.recipes).map { r in var r = r; if !seen.insert(r.id).inserted { r.id = UUID().uuidString; seen.insert(r.id) }; return r })
        case .none: return .none
        case .newer: return .newer
        case .damaged(let u): return .damaged(u)
        }
    }
    public func save(_ all: [Recipe]) throws { try write(RecipesFile(recipes: all), to: recipesFile) }

    /// What a crash left.
    public func open() throws -> Loaded<[Picture]> {
        switch try load(deskFile, "novrin-studio-open", DeskFile.self) {
        case .value(let f): return .value(Array(f.pictures.prefix(Limits.pictures)))
        case .none: return .none
        case .newer: return .newer
        case .damaged(let u): return .damaged(u)
        }
    }
    public func save(open all: [Picture]) throws { try write(DeskFile(pictures: all), to: deskFile) }
    /// After a normal end nothing is left of the open pictures.
    public func forgetOpen() { unlink(deskFile.path); tidy(keeping: []) }
    /// Takes away pasted pictures that nobody needs any more.
    public func tidy(keeping all: [Picture]) {
        let keep = Set(all.filter(\.isOwn).map { $0.file.resolvingSymlinksInPath().path })
        for f in (try? FileManager.default.contentsOfDirectory(at: pasted, includingPropertiesForKeys: nil)) ?? [] where !keep.contains(f.resolvingSymlinksInPath().path) { try? FileManager.default.removeItem(at: f) }
    }
    /// Takes away pictures for backgrounds and watermarks that nothing uses any more, and what arrived only halfway.
    public func tidy(assets keep: Set<String>) {
        for f in (try? FileManager.default.contentsOfDirectory(at: assets.folder, includingPropertiesForKeys: nil)) ?? [] where !keep.contains(f.lastPathComponent) { try? FileManager.default.removeItem(at: f) }
        for f in (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [] where f.lastPathComponent.hasPrefix(Self.arriving) { try? FileManager.default.removeItem(at: f) }
    }
    public static let arriving = "Arriving-"
    /// A picture without a file of its own gets one here.
    public func keep(_ data: Data, title: String) throws -> Picture {
        let info = try PictureFile.inspect(data)
        try FileManager.default.createDirectory(at: pasted, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let f = pasted.appendingPathComponent("\(UUID().uuidString).\(info.kind)")
        try Disk.write(data, to: f, mode: 0o600)
        return try Picture.open(f, isOwn: true, title: title)
    }

    private func load<T: Decodable>(_ url: URL, _ format: String, _: T.Type) throws -> Loaded<T> {
        let data: Data
        do { data = try Disk.read(url, most: Limits.listBytes).0 } catch Trouble.missing { return .none }
        let d = JSONDecoder()
        if let h = try? d.decode(Head.self, from: data), h.format == format, h.version > 1 { return .newer }
        if let h = try? d.decode(Head.self, from: data), h.format == format, let v = try? d.decode(T.self, from: data) { return .value(v) }
        let aside = url.deletingPathExtension().appendingPathExtension("damaged-\(UUID().uuidString.prefix(8)).json")
        try FileManager.default.moveItem(at: url, to: aside)
        return .damaged(aside)
    }
    private func write(_ v: some Encodable, to url: URL) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let e = JSONEncoder()
        e.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let part = folder.appendingPathComponent(Disk.partial + UUID().uuidString)
        try Disk.write(try e.encode(v), to: part, mode: 0o600)
        guard rename(part.path, url.path) == 0 else { let why = Disk.reason(); unlink(part.path); throw Trouble.refused(why) }
    }
}

/// Which files are meant when files and folders are dropped.
public enum Gather {
    /// In the order of their names, as the Finder counts: 2 before 10. A folder gives the pictures right in it.
    public static func files(_ dropped: [URL]) -> [URL] {
        func order(_ a: [URL]) -> [URL] { a.sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending } }
        let endings: Set = ["jpg", "jpeg", "jpe", "png", "heic", "heif", "tif", "tiff", "webp"]
        return order(dropped).flatMap { f -> [URL] in
            guard Disk.isFolder(f) else { return [f] }
            return order(((try? FileManager.default.contentsOfDirectory(at: f, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? []).filter { endings.contains($0.pathExtension.lowercased()) })
        }
    }
}
