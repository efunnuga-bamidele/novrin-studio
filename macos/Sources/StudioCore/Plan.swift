import CoreGraphics
import Foundation

/// A size in whole dots.
public struct Dots: Codable, Equatable, Hashable, Sendable {
    public var width, height: Int
    public init(_ w: Int, _ h: Int) { width = w; height = h }
    public var count: Int { width * height }
    public var turned: Dots { Dots(height, width) }
    public var text: String { "\(width) × \(height)" }
}

/// All measures of one result, worked out before anything is drawn. The window, the list of names and the export use the same.
public struct Plan: Equatable, Sendable {
    /// The upright picture.
    public let source: Dots
    public let place: Place
    /// The straightened frame inside the turned picture. Not always whole dots.
    public let frame: CGSize
    /// What is used of the frame, in dots of the picture, y going down from its upper edge. Whole numbers.
    public let crop: CGRect
    /// The result.
    public let result: Dots
    /// Where the picture lies in it, y going down.
    public let inner: CGRect
    /// How much larger the picture's dots become; below 1 it gets smaller.
    public let scale: Double

    public init(_ source: Dots, _ place: Place, _ size: Steps.Size) throws(Trouble) {
        self.source = source
        self.place = place
        let t = place.turn % 2 == 0 ? source : source.turned, w = Double(t.width), h = Double(t.height)
        frame = Self.frame(t, tilt: place.tilt)
        let c = place.crop.proper
        // Whole dots, so that a crop alone changes none of them
        let cw = max(1, (frame.width * c.width).rounded()), ch = max(1, (frame.height * c.height).rounded())
        var r = CGRect(x: min(max(0, (frame.width * c.x).rounded()), max(0, frame.width - cw)), y: min(max(0, (frame.height * c.y).rounded()), max(0, frame.height - ch)), width: min(cw, w), height: min(ch, h))
        let out: Dots, place: CGRect
        switch size.kind {
        case .own: out = Dots(Int(r.width), Int(r.height)); place = CGRect(x: 0, y: 0, width: r.width, height: r.height)
        case .times: out = Dots(Int(r.width) * size.times, Int(r.height) * size.times); place = CGRect(x: 0, y: 0, width: out.width, height: out.height)
        case .side:
            out = Self.fit(r.size, Double(size.side), Double(size.side), most: 1)
            place = CGRect(x: 0, y: 0, width: out.width, height: out.height)
        case .box:
            let bw = Double(size.width), bh = Double(size.height)
            switch size.how {
            case .inside:
                out = Self.fit(r.size, bw, bh, most: 1)
                place = CGRect(x: 0, y: 0, width: out.width, height: out.height)
            case .margin:
                out = Dots(size.width, size.height)
                let p = Self.fit(r.size, bw, bh, most: .infinity)
                place = CGRect(x: (out.width - p.width) / 2, y: (out.height - p.height) / 2, width: p.width, height: p.height)
            case .fill:
                out = Dots(size.width, size.height)
                place = CGRect(x: 0, y: 0, width: out.width, height: out.height)
                // Cut off evenly on both sides what does not fit the shape
                let k = max(bw / r.width, bh / r.height), nw = min(r.width, max(1, (bw / k).rounded())), nh = min(r.height, max(1, (bh / k).rounded()))
                r = CGRect(x: r.minX + ((r.width - nw) / 2).rounded(.down), y: r.minY + ((r.height - nh) / 2).rounded(.down), width: nw, height: nh)
            }
        }
        crop = r
        result = out
        inner = place
        scale = max(place.width / r.width, place.height / r.height)
        guard out.width <= Limits.side, out.height <= Limits.side, out.count <= Limits.dots else { throw .refused("The result would be too large: \(out.text) dots. The most is \(Limits.dots / 1_000_000) million, and \(Limits.side) on a side.") }
    }

    /// The largest frame of the same shape in the picture turned by `tilt` without empty corners.
    public static func frame(_ t: Dots, tilt: Double) -> CGSize {
        let w = Double(t.width), h = Double(t.height), a = abs(tilt) * .pi / 180
        guard a > 0 else { return CGSize(width: w, height: h) }
        let s = 1 / (cos(a) + sin(a) * max(w / h, h / w))
        return CGSize(width: w * s, height: h * s)
    }
    private static func fit(_ s: CGSize, _ w: Double, _ h: Double, most: Double) -> Dots {
        let k = min(most, w / s.width, h / s.height)
        return Dots(max(1, Int((s.width * k).rounded())), max(1, Int((s.height * k).rounded())))
    }
}

/// Ready sizes, as plain measures.
public struct ReadySize: Identifiable, Hashable, Sendable {
    public let group, name: String
    public let width, height, dpi: Int
    public var id: String { group + name }
    init(_ g: String, _ n: String, _ w: Int, _ h: Int, dpi: Int = 72) { group = g; name = n; width = w; height = h; self.dpi = dpi }
    /// Millimetres at 300 dots per inch.
    private init(_ n: String, mm w: Double, _ h: Double) { self.init("Documents", n, Int((w / 25.4 * 300).rounded()), Int((h / 25.4 * 300).rounded()), dpi: 300) }
    public static let groups = ["Shops", "Social pages", "Documents"]
    public static let all = [
        ReadySize("Shops", "Square, large", 2000, 2000), ReadySize("Shops", "Square, medium", 1600, 1600), ReadySize("Shops", "Square, small", 1000, 1000), ReadySize("Shops", "Upright 3:4", 1500, 2000), ReadySize("Shops", "Wide 4:3", 2000, 1500),
        ReadySize("Social pages", "Square", 1080, 1080), ReadySize("Social pages", "Upright 4:5", 1080, 1350), ReadySize("Social pages", "Full phone screen 9:16", 1080, 1920), ReadySize("Social pages", "Wide 16:9", 1920, 1080), ReadySize("Social pages", "Link picture", 1200, 630), ReadySize("Social pages", "Page banner 3:1", 1500, 500),
        ReadySize("ID photo 35 × 45 mm", mm: 35, 45), ReadySize("Photo 10 × 15 cm", mm: 100, 150), ReadySize("Photo 13 × 18 cm", mm: 130, 180), ReadySize("A5 page", mm: 148, 210), ReadySize("A4 page", mm: 210, 297),
    ]
}
