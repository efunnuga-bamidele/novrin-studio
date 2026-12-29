import Foundation
import zlib

/// Whether a picture file was copied completely. macOS shows half a photo without a word and leaves the rest grey, so this is looked at here.
enum Whole {
    static func isWhole(_ d: Data, _ ending: String) -> Bool {
        d.withUnsafeBytes { b in
            switch ending {
            case "jpg": jpeg(b)
            case "png": png(b)
            case "heic": heic(b)
            case "tif": tiff(b)
            case "webp": webp(b)
            default: true
            }
        }
    }

    private static func big(_ b: UnsafeRawBufferPointer, _ i: Int, _ n: Int) -> Int { (0..<n).reduce(0) { $0 << 8 | Int(b[i + $1]) } }

    /// Walks through the parts to the picture itself, then looks for its end mark. The small preview inside has one too, and phones put more behind it.
    private static func jpeg(_ b: UnsafeRawBufferPointer) -> Bool {
        var i = 2
        while i + 4 <= b.count {
            guard b[i] == 0xFF else { i += 1; continue }
            let mark = b[i + 1]
            if mark == 0xDA {
                i += 2
                while i + 1 < b.count { if b[i] == 0xFF, b[i + 1] == 0xD9 { return true }; i += 1 }
                return false
            }
            if mark == 0xFF { i += 1 } else if mark <= 0x01 || (0xD0...0xD8).contains(mark) { i += 2 } else { i += 2 + big(b, i + 2, 2) }
        }
        return false
    }
    private static func png(_ b: UnsafeRawBufferPointer) -> Bool {
        var i = 8
        while i + 12 <= b.count {
            let size = big(b, i, 4)
            // Every part has a check number. macOS shows a picture with wrong ones without a word. Only the parts that make the picture count: those have a capital letter first
            guard size <= b.count - i - 12, b[i + 4] & 0x20 != 0 || big(b, i + 8 + size, 4) == Int(crc32(0, b.baseAddress!.advanced(by: i + 4).assumingMemoryBound(to: UInt8.self), uInt(size + 4))) else { return false }
            if b[i + 4] == 0x49, b[i + 5] == 0x45, b[i + 6] == 0x4E, b[i + 7] == 0x44 { return true }
            i += 12 + size
        }
        return false
    }
    /// The boxes must fill the file.
    private static func heic(_ b: UnsafeRawBufferPointer) -> Bool {
        var i = 0
        while i + 8 <= b.count {
            var size = big(b, i, 4)
            if size == 0 { return true }
            if size == 1 {
                guard i + 16 <= b.count, b[i + 8] < 0x40 else { return false }
                size = big(b, i + 8, 8)
            }
            guard size >= 8, size <= b.count - i else { return false }
            i += size
        }
        // A few bytes of filling behind the last box do no harm
        return i > 0
    }
    /// The size in the head is that of the whole file.
    private static func webp(_ b: UnsafeRawBufferPointer) -> Bool {
        guard b.count >= 16 else { return false }
        return 8 + (0..<4).reduce(0) { $0 | Int(b[4 + $1]) << (8 * $1) } <= b.count
    }
    /// Every piece of every picture must lie inside the file.
    private static func tiff(_ b: UnsafeRawBufferPointer) -> Bool {
        guard b.count >= 8 else { return false }
        let isLittle = b[0] == 0x49
        func number(_ i: Int, _ n: Int) -> Int? {
            guard i >= 0, i <= b.count - n else { return nil }
            return (0..<n).reduce(0) { $0 | Int(b[i + $1]) << (8 * (isLittle ? $1 : n - 1 - $1)) }
        }
        // The kind for files over 4 GB; those are refused by their size anyway
        guard number(2, 2) == 42 else { return true }
        guard var at = number(4, 4) else { return false }
        // Every piece needs at least two bytes of the file for its place; a file that names more than that is made to keep us busy
        var budget = b.count
        for _ in 0...1_000 {
            if at == 0 { return true }
            guard let count = number(at, 2) else { return false }
            typealias List = (start: Int, bytes: Int, count: Int)
            var places: List?, sizes: List?
            for n in 0..<count {
                let e = at + 2 + n * 12
                guard let tag = number(e, 2), let kind = number(e + 2, 2), let many = number(e + 4, 4) else { return false }
                guard [273, 279, 324, 325].contains(tag) else { continue }
                let bytes = kind == 3 ? 2 : 4
                guard many <= b.count / bytes else { return false }
                let start = many * bytes <= 4 ? e + 8 : number(e + 8, 4) ?? -1
                guard start >= 0, start <= b.count - many * bytes else { return false }
                if tag == 273 || tag == 324 { places = (start, bytes, many) } else { sizes = (start, bytes, many) }
            }
            if let p = places, let s = sizes, p.count == s.count {
                budget -= p.count
                guard budget >= 0 else { return false }
                for k in 0..<p.count { guard let a = number(p.start + k * p.bytes, p.bytes), let n = number(s.start + k * s.bytes, s.bytes), a + n <= b.count else { return false } }
            }
            guard let next = number(at + 2 + count * 12, 4) else { return false }
            at = next
        }
        return true
    }
}
