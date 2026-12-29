import CoreGraphics
import CoreImage
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// One picture with everything that should happen to it. Travels as one piece from the list to the file, so nothing can be mixed up on the way.
public struct Job: Identifiable, Equatable, Sendable {
    public let id: String
    public let file: URL
    public let stamp: Stamp
    public let info: PictureInfo
    public let steps: Steps
    public let place: Place
    public let strokes: [Stroke]
    public init(id: String, file: URL, stamp: Stamp, info: PictureInfo, steps: Steps, place: Place, strokes: [Stroke]) {
        self.id = id; self.file = file; self.stamp = stamp; self.info = info; self.steps = steps; self.place = place; self.strokes = strokes
    }
    /// Its bytes, when the file is still the one that was opened. Blocks.
    public func read() throws(Trouble) -> Data { try PictureFile.read(file, expecting: stamp).0 }
    public func plan() throws(Trouble) -> Plan { try Plan(info.dots, place, steps.size) }
}

public enum Format: String, Codable, CaseIterable, Sendable {
    case jpeg, png, heic, tiff
    public var name: String { rawValue.uppercased() }
    public var ending: String { self == .jpeg ? "jpg" : self == .tiff ? "tif" : rawValue }
    var type: UTType { switch self { case .jpeg: .jpeg; case .png: .png; case .heic: .heic; case .tiff: .tiff } }
    public var hasQuality: Bool { self == .jpeg || self == .heic }
    public var hasAlpha: Bool { self != .jpeg }
    public var isDeep: Bool { self == .png || self == .tiff }
}

/// How results are written.
public struct Output: Equatable, Sendable {
    public var format = Format.jpeg
    /// 0.1 to 1.
    public var quality = 0.85
    public var isWeb = false
    /// Off at every start.
    public var withCamera = false, withPlace = false
    public init() {}
}

/// From the bytes of a file to a result.
public struct Maker: Sendable {
    public let assets: Assets
    public init(assets: Assets) { self.assets = assets }

    /// The outline that Vision finds, before any paint.
    public func mask(_ data: Data, _ info: PictureInfo) throws(Trouble) -> Mask { try Cutter.mask(PictureFile.picture(data, info, side: Cutter.side)) }

    private func ingredients(_ job: Job, _ picture: CIImage, _ found: Mask?, _ data: Data, side: Int) throws(Trouble) -> Renderer.Ingredients {
        var i = Renderer.Ingredients(picture: picture)
        if job.steps.cut.isOn {
            let outline: Mask
            if let found { outline = found } else { outline = try mask(data, job.info) }
            let m = outline.painted(job.strokes)
            guard m.hasSubject else { throw .refused("No subject was found in it. Paint over it with the brush, or switch cutting out off.") }
            i.mask = m
            if job.steps.cut.ground == .picture { i.ground = try assets.picture(job.steps.cut.picture, side: side, what: "background") }
        }
        if job.steps.mark.kind == .picture { i.mark = try assets.picture(job.steps.mark.picture, side: side, what: "watermark") }
        return i
    }

    /// The result for the window, not larger than `side`. `found`: the outline, when it is known already.
    public func preview(_ job: Job, _ data: Data, side: Int, found: Mask?) throws(Trouble) -> CGImage {
        let plan = try job.plan(), long = Double(max(plan.result.width, plan.result.height)), part = min(1, Double(side) / long)
        // As many dots of the picture as the result shows, and no more
        let need = Double(max(plan.source.width, plan.source.height)) * min(1, plan.scale * part)
        let picture = try PictureFile.picture(data, job.info, side: part == 1 ? nil : Int(need.rounded(.up)))
        let drawn = Renderer.draw(try ingredients(job, picture, found, data, side: side), job.steps, plan, part: part)
        return try bitmap(drawn, Colours.p3.space, isDeep: false, isOpaque: false)
    }
    /// The upright picture as it is.
    public func original(_ data: Data, _ info: PictureInfo, side: Int) throws(Trouble) -> CGImage { try bitmap(PictureFile.picture(data, info, side: side), Colours.p3.space, isDeep: false, isOpaque: false) }

    /// The upright picture for the brush: what is taken away is dark and red.
    public func outline(_ job: Job, _ data: Data, side: Int, found: Mask) throws(Trouble) -> CGImage {
        try bitmap(Renderer.outline(PictureFile.picture(data, job.info, side: side), found.painted(job.strokes), job.steps.cut), Colours.p3.space, isDeep: false, isOpaque: false)
    }

    /// The result as a file.
    public func make(_ job: Job, _ data: Data, _ out: Output, found: Mask? = nil) throws(Trouble) -> Data {
        let plan = try job.plan(), long = max(plan.result.width, plan.result.height)
        let i = try ingredients(job, PictureFile.picture(data, job.info), found, data, side: long)
        var drawn = Renderer.draw(i, job.steps, plan)
        var isOpaque = Renderer.isOpaque(job.info, job.steps)
        if !out.format.hasAlpha, !isOpaque {
            drawn = drawn.composited(over: CIImage(color: Renderer.colour(.white)).cropped(to: drawn.extent))
            isOpaque = true
        }
        let colours = out.isWeb ? .sRGB : job.info.colours
        let image = try bitmap(drawn, colours.space, isDeep: out.format.isDeep && job.info.isDeep, isOpaque: isOpaque)
        guard image.width == plan.result.width, image.height == plan.result.height else { throw .refused("The result did not get the right size.") }

        var details = PictureFile.details(data, camera: out.withCamera, place: out.withPlace)
        details[kCGImagePropertyDPIWidth] = job.steps.size.kind == .box ? job.steps.size.dpi : 72
        details[kCGImagePropertyDPIHeight] = details[kCGImagePropertyDPIWidth]
        if out.format.hasQuality { details[kCGImageDestinationLossyCompressionQuality] = min(1, max(0.1, out.quality)) }
        if out.format == .tiff {
            var t = details[kCGImagePropertyTIFFDictionary] as? [CFString: Any] ?? [:]
            t[kCGImagePropertyTIFFCompression] = 5
            details[kCGImagePropertyTIFFDictionary] = t
        }
        let file = NSMutableData()
        guard let d = CGImageDestinationCreateWithData(file, out.format.type.identifier as CFString, 1, nil) else { throw .refused("macOS cannot write \(out.format.name) files.") }
        CGImageDestinationAddImage(d, image, details as CFDictionary)
        guard CGImageDestinationFinalize(d) else { throw .refused("macOS could not write this picture as \(out.format.name). Try another format or a smaller size.") }
        // Looked at again before it gets a name
        guard let s = CGImageSourceCreateWithData(file, nil), let p = CGImageSourceCopyPropertiesAtIndex(s, CGImageSourceGetPrimaryImageIndex(s), nil) as? [CFString: Any], p[kCGImagePropertyPixelWidth] as? Int == image.width, p[kCGImagePropertyPixelHeight] as? Int == image.height else { throw .refused("macOS did not write the picture completely.") }
        return file as Data
    }

    private func bitmap(_ i: CIImage, _ space: CGColorSpace, isDeep: Bool, isOpaque: Bool) throws(Trouble) -> CGImage {
        guard let r = Renderer.context.createCGImage(i, from: i.extent, format: isDeep ? .RGBA16 : .RGBA8, colorSpace: space, deferred: false) else { throw .refused("There is not enough memory for this picture.") }
        guard isOpaque else { return r }
        // Nothing is clear in it, so it needs no place for that
        let info = CGBitmapInfo(rawValue: r.bitmapInfo.rawValue & ~CGBitmapInfo.alphaInfoMask.rawValue | CGImageAlphaInfo.noneSkipLast.rawValue)
        guard let p = r.dataProvider, let o = CGImage(width: r.width, height: r.height, bitsPerComponent: r.bitsPerComponent, bitsPerPixel: r.bitsPerPixel, bytesPerRow: r.bytesPerRow, space: space, bitmapInfo: info, provider: p, decode: nil, shouldInterpolate: false, intent: .defaultIntent) else { return r }
        return o
    }
}
