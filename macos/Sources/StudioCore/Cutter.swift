import CoreGraphics
import CoreImage
import Foundation
import Vision

/// What belongs to the subject: 255 inside, 0 outside, row by row from the top.
public struct Mask: Equatable, Sendable {
    public let width, height: Int
    public var values: [UInt8]
    /// False when nothing was found.
    public var hasSubject: Bool

    public init(width: Int, height: Int, values: [UInt8], hasSubject: Bool) { self.width = width; self.height = height; self.values = values; self.hasSubject = hasSubject }

    /// Not managed as a colour: the numbers are parts, not light.
    var image: CIImage {
        CIImage(bitmapData: Data(values), bytesPerRow: width, size: CGSize(width: width, height: height), format: .L8, colorSpace: nil)
    }

    func painted(_ strokes: [Stroke]) -> Mask {
        guard !strokes.isEmpty else { return self }
        var m = self
        let long = Double(max(width, height)), w = Double(width), h = Double(height)
        m.values.withUnsafeMutableBytes { b in
            guard let c = CGContext(data: b.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return }
            c.translateBy(x: 0, y: h)
            c.scaleBy(x: 1, y: -1)
            c.setLineCap(.round)
            c.setLineJoin(.round)
            for s in strokes where s.isProper {
                c.setStrokeColor(gray: s.keeps ? 1 : 0, alpha: 1)
                c.setFillColor(gray: s.keeps ? 1 : 0, alpha: 1)
                let r = s.radius * long, p = stride(from: 0, to: s.points.count, by: 2).map { CGPoint(x: Double(s.points[$0]) * w, y: Double(s.points[$0 + 1]) * h) }
                if p.count == 1 { c.fillEllipse(in: CGRect(x: p[0].x - r, y: p[0].y - r, width: 2 * r, height: 2 * r)); continue }
                c.setLineWidth(2 * r)
                c.addLines(between: p)
                c.strokePath()
            }
        }
        if strokes.contains(where: \.keeps) { m.hasSubject = true }
        return m
    }
}

/// Finds the subjects of a picture with Apple's Vision, on this Mac.
public enum Cutter {
    public static let side = 2048

    static func mask(_ picture: CIImage) throws(Trouble) -> Mask {
        let e = picture.extent, w = Int(e.width), h = Int(e.height)
        let nothing = Mask(width: w, height: h, values: [UInt8](repeating: 0, count: w * h), hasSubject: false)
        guard let image = Renderer.context.createCGImage(picture, from: e, format: .RGBA8, colorSpace: Colours.sRGB.space) else { throw .refused("There is not enough memory for this picture.") }
        let request = VNGenerateForegroundInstanceMaskRequest(), handler = VNImageRequestHandler(cgImage: image)
        do {
            try handler.perform([request])
            guard let found = request.results?.first, !found.allInstances.isEmpty else { return nothing }
            let b = try found.generateScaledMaskForImage(forInstances: found.allInstances, from: handler)
            CVPixelBufferLockBaseAddress(b, .readOnly)
            defer { CVPixelBufferUnlockBaseAddress(b, .readOnly) }
            guard CVPixelBufferGetPixelFormatType(b) == kCVPixelFormatType_OneComponent32Float, let base = CVPixelBufferGetBaseAddress(b), CVPixelBufferGetWidth(b) == w, CVPixelBufferGetHeight(b) == h else { throw Trouble.refused("macOS gave no usable outline.") }
            let row = CVPixelBufferGetBytesPerRow(b)
            var m = nothing
            m.hasSubject = true
            m.values.withUnsafeMutableBufferPointer { to in
                for y in 0..<h {
                    let from = (base + y * row).assumingMemoryBound(to: Float.self)
                    for x in 0..<w { to[y * w + x] = UInt8(max(0, min(1, from[x])) * 255 + 0.5) }
                }
            }
            return m
        } catch let t as Trouble { throw t } catch { throw .refused("macOS could not look for the subject: \(error.localizedDescription)") }
    }
}
