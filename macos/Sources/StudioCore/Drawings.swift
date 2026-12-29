#if DEBUG
import CoreGraphics
import CoreText
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Invented pictures for the tests and for trying the app out. Nobody's photos.
public enum Drawings {
    public enum Thing: Int, CaseIterable, Sendable { case mug, bottle, duck }
    /// What stands in the photo data of test files and must never come out.
    public static let secrets = ["SECRETCAM", "SERIAL-778899", "Owner Invented", "SecretLens 42", "2026:03:14", "Private comment"]

    private static func colour(_ r: Double, _ g: Double, _ b: Double, _ a: Double = 1) -> CGColor { CGColor(srgbRed: r, green: g, blue: b, alpha: a) }
    static func canvas(_ w: Int, _ h: Int, _ space: CGColorSpace = Colours.sRGB.space, deep: Bool = false) -> CGContext {
        CGContext(data: nil, width: w, height: h, bitsPerComponent: deep ? 16 : 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | (deep ? CGBitmapInfo.byteOrder16Little.rawValue : 0))!
    }
    /// On a sheet of 1200 × 900, y going up.
    public static func outline(_ t: Thing) -> CGPath {
        let p = CGMutablePath()
        switch t {
        case .mug:
            p.addRoundedRect(in: CGRect(x: 420, y: 200, width: 320, height: 400), cornerWidth: 40, cornerHeight: 40)
            return p.union(CGPath(ellipseIn: CGRect(x: 660, y: 290, width: 200, height: 220), transform: nil).copy(strokingWithWidth: 44, lineCap: .round, lineJoin: .round, miterLimit: 1))
        case .bottle:
            p.move(to: CGPoint(x: 480, y: 150)); p.addLine(to: CGPoint(x: 720, y: 150)); p.addLine(to: CGPoint(x: 720, y: 480))
            p.addQuadCurve(to: CGPoint(x: 640, y: 600), control: CGPoint(x: 720, y: 560)); p.addLine(to: CGPoint(x: 640, y: 740)); p.addLine(to: CGPoint(x: 560, y: 740)); p.addLine(to: CGPoint(x: 560, y: 600))
            p.addQuadCurve(to: CGPoint(x: 480, y: 480), control: CGPoint(x: 480, y: 560)); p.closeSubpath()
            return p
        case .duck:
            let beak = CGMutablePath(), tail = CGMutablePath()
            beak.move(to: CGPoint(x: 850, y: 540)); beak.addLine(to: CGPoint(x: 960, y: 500)); beak.addLine(to: CGPoint(x: 850, y: 470)); beak.closeSubpath()
            tail.move(to: CGPoint(x: 380, y: 400)); tail.addLine(to: CGPoint(x: 300, y: 500)); tail.addLine(to: CGPoint(x: 480, y: 470)); tail.closeSubpath()
            return CGPath(ellipseIn: CGRect(x: 350, y: 200, width: 480, height: 300), transform: nil).union(CGPath(ellipseIn: CGRect(x: 640, y: 400, width: 230, height: 230), transform: nil)).union(beak).union(tail)
        }
    }
    private static func fade(_ c: CGContext, _ p: CGPath, _ a: CGColor, _ b: CGColor, _ from: CGPoint, _ to: CGPoint) {
        c.saveGState(); c.addPath(p); c.clip()
        c.drawLinearGradient(CGGradient(colorsSpace: Colours.sRGB.space, colors: [a, b] as CFArray, locations: nil)!, start: from, end: to, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        c.restoreGState()
    }
    /// A thing on a wooden table before a wall.
    public static func scene(_ t: Thing, width w: Int = 1200, height h: Int = 900, hue: Int = 0) -> CGImage {
        let c = canvas(w, h)
        c.scaleBy(x: Double(w) / 1200, y: Double(h) / 900)
        let walls = [(colour(0.75, 0.78, 0.8), colour(0.6, 0.65, 0.7)), (colour(0.86, 0.8, 0.72), colour(0.74, 0.66, 0.6)), (colour(0.66, 0.76, 0.72), colour(0.5, 0.62, 0.6))][hue % 3]
        fade(c, CGPath(rect: CGRect(x: 0, y: 300, width: 1200, height: 600), transform: nil), walls.0, walls.1, .zero, CGPoint(x: 1200, y: 900))
        fade(c, CGPath(rect: CGRect(x: 0, y: 0, width: 1200, height: 300), transform: nil), colour(0.62, 0.45, 0.3), colour(0.72, 0.56, 0.4), .zero, CGPoint(x: 0, y: 300))
        for i in 0..<12 { c.setFillColor(colour(0.4, 0.28, 0.18, 0.35)); c.fill(CGRect(x: 0, y: i * 25, width: 1200, height: 2)) }
        let p = outline(t), b = p.boundingBox
        c.saveGState()
        c.setShadow(offset: .zero, blur: Double(w) / 30, color: colour(0, 0, 0, 0.6))
        c.setFillColor(colour(0.2, 0.12, 0.08, 0.8))
        c.fillEllipse(in: CGRect(x: b.minX + 10, y: b.minY - 22, width: b.width - 10, height: 50))
        c.restoreGState()
        let (light, dark) = [(colour(0.95, 0.35, 0.3), colour(0.6, 0.08, 0.1)), (colour(0.3, 0.75, 0.45), colour(0.05, 0.3, 0.15)), (colour(1, 0.88, 0.3), colour(0.9, 0.6, 0.05))][t.rawValue]
        fade(c, p, light, dark, CGPoint(x: b.minX, y: b.maxY), CGPoint(x: b.maxX, y: b.minY))
        c.addPath(p)
        c.clip()
        c.setFillColor(colour(1, 1, 1, 0.35))
        c.fillEllipse(in: CGRect(x: b.minX + 40, y: b.midY, width: 40, height: b.height * 0.4))
        switch t {
        case .mug: c.setFillColor(colour(0.5, 0.05, 0.08)); c.fillEllipse(in: CGRect(x: 430, y: 560, width: 300, height: 40))
        case .bottle: c.setFillColor(colour(0.97, 0.95, 0.88)); c.fill(CGRect(x: 480, y: 250, width: 240, height: 170)); c.setFillColor(colour(0.6, 0.5, 0.2)); c.fill(CGRect(x: 540, y: 700, width: 120, height: 60))
        case .duck:
            c.setFillColor(colour(0.95, 0.45, 0.1)); c.fill(CGRect(x: 850, y: 400, width: 200, height: 200))
            c.setFillColor(colour(0.05, 0.05, 0.05)); c.fillEllipse(in: CGRect(x: 770, y: 530, width: 32, height: 32))
            c.setStrokeColor(colour(0.8, 0.5, 0.05)); c.setLineWidth(8); c.strokeEllipse(in: CGRect(x: 450, y: 290, width: 220, height: 120))
        }
        return c.makeImage()!
    }
    /// The thing's true outline, 0 to 255, from the top row.
    public static func truth(_ t: Thing, _ w: Int, _ h: Int) -> [UInt8] {
        var v = [UInt8](repeating: 0, count: w * h)
        v.withUnsafeMutableBytes { b in
            let c = CGContext(data: b.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0)!
            c.scaleBy(x: Double(w) / 1200, y: Double(h) / 900)
            c.setFillColor(gray: 1, alpha: 1)
            c.addPath(outline(t))
            c.fillPath()
        }
        return v
    }
    /// Red, green, blue and yellow quarters: upper left, upper right, lower left, lower right.
    public static func quarters(_ w: Int, _ h: Int, _ space: CGColorSpace = Colours.sRGB.space, deep: Bool = false) -> CGImage {
        let c = canvas(w, h, space, deep: deep)
        for (n, x) in [[0.8, 0.1, 0.1, 1], [0.1, 0.7, 0.1, 1], [0.1, 0.1, 0.8, 1], [0.9, 0.8, 0.1, 1]].enumerated() {
            c.setFillColor(CGColor(colorSpace: space, components: x.map { CGFloat($0) })!)
            c.fill(CGRect(x: n % 2 * (w / 2), y: (1 - n / 2) * (h - h / 2), width: w - w / 2, height: h - h / 2))
        }
        return c.makeImage()!
    }
    /// One colour, with a clear lower half when asked.
    public static func plain(_ w: Int, _ h: Int, _ c: Tint, halfClear: Bool = false) -> CGImage {
        let g = canvas(w, h)
        g.setFillColor(colour(c.red, c.green, c.blue))
        g.fill(CGRect(x: 0, y: halfClear ? h / 2 : 0, width: w, height: h))
        return g.makeImage()!
    }

    /// As a file; `orientation` only notes the turn. With `withSecrets` there is a camera, a place, an owner and a serial number in it.
    public static func file(_ i: CGImage, _ type: UTType, orientation: Int = 1, withSecrets: Bool = false, quality: Double = 0.95) -> Data {
        let d = NSMutableData(), to = CGImageDestinationCreateWithData(d, type.identifier as CFString, 1, nil)!
        var p: [CFString: Any] = [kCGImagePropertyOrientation: orientation, kCGImageDestinationLossyCompressionQuality: quality]
        if withSecrets {
            p[kCGImagePropertyTIFFDictionary] = [kCGImagePropertyTIFFMake: "SECRETCAM", kCGImagePropertyTIFFModel: "SECRETCAM 9", kCGImagePropertyTIFFArtist: "Owner Invented", kCGImagePropertyTIFFImageDescription: "Private comment", kCGImagePropertyTIFFOrientation: orientation, kCGImagePropertyTIFFDateTime: "2026:03:14 15:09:26"] as [CFString: Any]
            p[kCGImagePropertyExifDictionary] = [kCGImagePropertyExifBodySerialNumber: "SERIAL-778899", kCGImagePropertyExifCameraOwnerName: "Owner Invented", kCGImagePropertyExifLensModel: "SecretLens 42", kCGImagePropertyExifDateTimeOriginal: "2026:03:14 15:09:26", kCGImagePropertyExifUserComment: "Private comment", kCGImagePropertyExifFNumber: 2.8] as [CFString: Any]
            p[kCGImagePropertyGPSDictionary] = [kCGImagePropertyGPSLatitude: 12.345678, kCGImagePropertyGPSLatitudeRef: "N", kCGImagePropertyGPSLongitude: 98.765432, kCGImagePropertyGPSLongitudeRef: "E"] as [CFString: Any]
        }
        CGImageDestinationAddImage(to, i, p as CFDictionary)
        precondition(CGImageDestinationFinalize(to))
        return d as Data
    }
}
#endif
