import Foundation

/// Names of results, from a pattern.
public enum Names {
    public static let parts = ["{name}", "{number}", "{date}", "{width}", "{height}"]

    /// One name for each, without ending, all different also for a disk that does not tell upper from lower case.
    /// `size` is the result's, nil when it cannot be made.
    public static func all(_ pattern: String, _ items: [(name: String, size: Dots?)], date: Date = Date()) -> [String] {
        let digits = max(2, String(items.count).count), day = date.formatted(.iso8601.year().month().day())
        var used = Set<String>(), next: [String: Int] = [:]
        return items.enumerated().map { n, item in
            let values = ["{name}": item.name, "{number}": String(repeating: "0", count: max(0, digits - String(n + 1).count)) + String(n + 1), "{date}": day, "{width}": item.size.map { String($0.width) } ?? "0", "{height}": item.size.map { String($0.height) } ?? "0"]
            // Put in in one go: a picture may be called "{number}"
            var raw = "", rest = Substring(pattern)
            while let c = rest.first {
                if c == "{", let p = parts.first(where: { rest.hasPrefix($0) }) { raw += values[p]!; rest = rest.dropFirst(p.count) } else { raw.append(c); rest = rest.dropFirst() }
            }
            let base = clean(raw)
            let same = key(base)
            var name = base, k = next[same] ?? 2
            while !used.insert(key(name)).inserted { name = numbered(base, k); k += 1 }
            next[same] = k
            return name
        }
    }
    static func numbered(_ base: String, _ n: Int) -> String { "\(cut(base, 190)) \(n)" }
    /// The same for everything the disk takes as the same name.
    static func key(_ s: String) -> String { s.precomposedStringWithCompatibilityMapping.folding(options: [.caseInsensitive, .widthInsensitive], locale: nil).lowercased() }

    static func clean(_ s: String) -> String {
        var r = String(String.UnicodeScalarView(s.unicodeScalars.map { u in
            // Also marks that turn the direction of writing, which could hide the ending
            u == "/" || u == ":" || u == "\\" || u.properties.generalCategory == .control || u.properties.generalCategory == .lineSeparator || u.properties.generalCategory == .paragraphSeparator || (0x202A...0x202E).contains(u.value) || (0x2066...0x2069).contains(u.value) ? "-" : u
        })).trimmingCharacters(in: .whitespaces)
        while r.hasPrefix(".") { r.removeFirst() }
        r = cut(r, 200).trimmingCharacters(in: .whitespaces)
        return r.isEmpty ? "Picture" : r
    }
    private static func cut(_ s: String, _ most: Int) -> String {
        var r = s
        while r.utf8.count > most { r.removeLast() }
        return r
    }
}
