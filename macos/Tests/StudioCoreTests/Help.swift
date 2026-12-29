import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers
@testable import StudioCore

/// A folder that goes away with the test.
final class Folder: @unchecked Sendable {
    let url: URL
    init() {
        url = FileManager.default.temporaryDirectory.appendingPathComponent("novrin-studio-test-\(UUID().uuidString)", isDirectory: true)
        try! FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }
    deinit { try? FileManager.default.removeItem(at: url) }
    func sub(_ n: String) -> URL { let u = url.appendingPathComponent(n, isDirectory: true); try! FileManager.default.createDirectory(at: u, withIntermediateDirectories: true); return u }
    @discardableResult func put(_ d: Data, _ n: String) -> URL { let u = url.appendingPathComponent(n); try! d.write(to: u); return u }
    var names: [String] { try! FileManager.default.contentsOfDirectory(atPath: url.path).sorted() }
}

struct Pixels {
    let width, height: Int
    let v: [UInt8]
    init(_ i: CGImage, _ space: CGColorSpace = Colours.sRGB.space) {
        width = i.width; height = i.height
        var b = [UInt8](repeating: 0, count: i.width * i.height * 4)
        b.withUnsafeMutableBytes { CGContext(data: $0.baseAddress, width: i.width, height: i.height, bitsPerComponent: 8, bytesPerRow: i.width * 4, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!.draw(i, in: CGRect(x: 0, y: 0, width: i.width, height: i.height)) }
        v = b
    }
    /// y going down.
    subscript(x: Int, y: Int) -> [Int] { let k = (y * width + x) * 4; return v[k..<k + 4].map(Int.init) }
    func isNear(_ x: Int, _ y: Int, _ c: [Int], _ by: Int = 2) -> Bool { zip(self[x, y], c).allSatisfy { abs($0 - $1) <= by } }
}
func decode(_ d: Data) -> CGImage { CGImageSourceCreateImageAtIndex(CGImageSourceCreateWithData(d as CFData, nil)!, 0, nil)! }
func properties(_ d: Data) -> [CFString: Any] { CGImageSourceCopyPropertiesAtIndex(CGImageSourceCreateWithData(d as CFData, nil)!, 0, nil) as! [CFString: Any] }

let red = [204, 26, 26, 255], green = [26, 179, 26, 255], blue = [26, 26, 204, 255], yellow = [230, 204, 26, 255]
/// The four quarters, read at their middles: upper left, upper right, lower left, lower right.
func corners(_ p: Pixels) -> [String] {
    [(1, 1), (3, 1), (1, 3), (3, 3)].map { x, y in
        let at = (p.width * x / 4, p.height * y / 4)
        return zip(["R", "G", "B", "Y"], [red, green, blue, yellow]).first { p.isNear(at.0, at.1, $0.1, 8) }?.0 ?? "?"
    }
}

let maker = Maker(assets: Assets(folder: FileManager.default.temporaryDirectory.appendingPathComponent("novrin-studio-none")))
func output(_ f: Format, _ quality: Double = 0.95) -> Output { var o = Output(); o.format = f; o.quality = quality; return o }
/// From a file's bytes straight to the result.
func make(_ d: Data, _ steps: Steps = Steps(), _ place: Place = Place(), strokes: [Stroke] = [], _ o: Output = output(.png), _ m: Maker = maker) throws -> Data {
    let info = try PictureFile.inspect(d)
    let f = Folder(), url = f.put(d, "x")
    return try m.make(Job(id: "x", file: url, stamp: Disk.stamp(url)!, info: info, steps: steps, place: place, strokes: strokes), d, o)
}
func steps(_ body: (inout Steps) -> Void) -> Steps { var s = Steps(); body(&s); return s }
func place(_ body: (inout Place) -> Void) -> Place { var p = Place(); body(&p); return p }
func size(_ w: Int, _ h: Int, _ how: Steps.Size.How) -> Steps { steps { $0.size = .init(box: w, h, how) } }
