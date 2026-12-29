import CoreGraphics
import CoreImage
import CryptoKit
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// The colours a result is written in. Only the Mac's own profiles: one from a file may carry the name of a display or a person.
public enum Colours: String, Codable, Sendable {
    case sRGB, p3, adobe, proPhoto, rec2020
    public var space: CGColorSpace {
        let name = switch self {
        case .sRGB: CGColorSpace.sRGB
        case .p3: CGColorSpace.displayP3
        case .adobe: CGColorSpace.adobeRGB1998
        case .proPhoto: CGColorSpace.rommrgb
        case .rec2020: CGColorSpace.itur_2020
        }
        return CGColorSpace(name: name)!
    }
    public var name: String {
        switch self {
        case .sRGB: "sRGB"
        case .p3: "Display P3"
        case .adobe: "Adobe RGB"
        case .proPhoto: "ProPhoto RGB"
        case .rec2020: "ITU-R 2020"
        }
    }
    init(_ s: CGColorSpace?) {
        guard let s, s.model == .rgb else { self = .sRGB; return }
        // Bright (HDR) pictures are read in their normal form
        let isHDR = CGColorSpaceUsesITUR_2100TF(s)
        let name = (s.name as String? ?? "") + " " + Self.title(s)
        func has(_ t: String...) -> Bool { t.contains { name.localizedCaseInsensitiveContains($0) } }
        self = isHDR ? .p3 : has("AdobeRGB", "Adobe RGB") ? .adobe : has("ROMM", "ProPhoto") ? .proPhoto : has("ITUR_2020", "BT.2020", "BT2020", "Rec2020", "Rec. 2020", "ITU-R 2020") ? .rec2020 : has("sRGB") ? .sRGB : s.isWideGamutRGB || has("P3") ? .p3 : .sRGB
    }
    /// The name inside an ICC profile.
    private static func title(_ s: CGColorSpace) -> String {
        guard let d = s.copyICCData() as Data?, d.count > 132 else { return "" }
        func n(_ i: Int) -> Int { i + 4 <= d.count ? (0..<4).reduce(0) { $0 << 8 | Int(d[i + $1]) } : 0 }
        for k in 0..<min(100, n(128)) where 132 + k * 12 + 12 <= d.count && d[(132 + k * 12)..<(136 + k * 12)] == Data("desc".utf8) {
            let at = n(136 + k * 12), size = min(400, n(140 + k * 12))
            guard at >= 0, at + size <= d.count else { return "" }
            // Plain or two bytes for each letter; either way the letters are what is not a control character
            return String(decoding: d[at..<(at + size)].filter { $0 >= 32 && $0 < 127 }, as: UTF8.self)
        }
        return ""
    }
}

/// What is known about a file from looking at it once.
public struct PictureInfo: Codable, Equatable, Sendable {
    /// `jpg`, `png`, `heic`, `tif` or `webp`: what it really is, whatever it is called.
    public var kind: String
    /// Upright.
    public var dots: Dots
    public var orientation: Int
    public var isDeep: Bool
    public var hasAlpha: Bool
    public var colours: Colours
    /// Pictures in the file; only the first is used.
    public var count: Int
    public var bytes: Int
}

/// A picture file that somebody gave us.
public enum PictureFile {
    public static let types: [UTType] = [.jpeg, .png, .heic, .heif, .tiff, .webP]

    /// Reads it, and makes sure it is still the one that was opened.
    static func read(_ url: URL, expecting: Stamp? = nil) throws(Trouble) -> (Data, Stamp) {
        if let expecting {
            guard let now = Disk.stamp(url) else { throw .missing }
            guard now == expecting else { throw .changed }
        }
        let r = try Disk.read(url, most: Limits.fileBytes)
        if let expecting, r.1 != expecting { throw .changed }
        return r
    }

    /// Looks at the contents, not at the name, before anything is unpacked.
    public static func inspect(_ data: Data) throws(Trouble) -> PictureInfo {
        guard data.count <= Limits.fileBytes else { throw .refused("It is larger than \(Limits.fileBytes >> 20) MB.") }
        let s = try open(data), kind: String
        switch CGImageSourceGetType(s).flatMap({ UTType($0 as String) }) {
        case .jpeg?: kind = "jpg"
        case .png?: kind = "png"
        case .tiff?: kind = "tif"
        case .webP?: kind = "webp"
        case .heic?, .heif?, UTType("public.heics")?, UTType("public.heifs")?: kind = "heic"
        default: throw .refused("It is not a JPEG, PNG, HEIC, TIFF or WebP picture.")
        }
        let n = index(s), p = CGImageSourceCopyPropertiesAtIndex(s, n, nil) as? [CFString: Any] ?? [:]
        guard let w = p[kCGImagePropertyPixelWidth] as? Int, let h = p[kCGImagePropertyPixelHeight] as? Int, w > 0, h > 0 else { throw .damaged("The picture in it cannot be read.") }
        guard w <= Limits.side, h <= Limits.side, w * h <= Limits.dots else { throw .refused("The picture is too large: \(w) × \(h) dots. The most is \(Limits.dots / 1_000_000) million, and \(Limits.side) on a side.") }
        guard Whole.isWhole(data, kind) else { throw .damaged("A part of the picture is missing. It was probably not copied completely.") }
        guard let image = CGImageSourceCreateImageAtIndex(s, n, [kCGImageSourceShouldCache: false] as CFDictionary) else { throw .damaged("The picture in it cannot be read.") }
        let o = p[kCGImagePropertyOrientation] as? Int ?? 1, turn = (1...8).contains(o) ? o : 1
        let alpha = ![.none, .noneSkipFirst, .noneSkipLast].contains(image.alphaInfo)
        return PictureInfo(kind: kind, dots: turn >= 5 ? Dots(h, w) : Dots(w, h), orientation: turn, isDeep: image.bitsPerComponent > 8, hasAlpha: alpha, colours: Colours(image.colorSpace), count: max(1, CGImageSourceGetCount(s)), bytes: data.count)
    }

    private static func open(_ data: Data) throws(Trouble) -> CGImageSource {
        guard let s = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary), CGImageSourceGetCount(s) > 0 else { throw .refused("It is not a picture that this app can read.") }
        return s
    }
    private static func index(_ s: CGImageSource) -> Int { let n = CGImageSourceGetPrimaryImageIndex(s); return n < CGImageSourceGetCount(s) ? n : 0 }

    /// The picture, upright, with its lower left corner at 0. With `side`, not larger than that on its long side; without, every dot of it.
    static func picture(_ data: Data, _ info: PictureInfo, side: Int? = nil) throws(Trouble) -> CIImage {
        let s = try open(data), n = index(s), long = max(info.dots.width, info.dots.height)
        if let side, side < long {
            let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceShouldCacheImmediately: true, kCGImageSourceThumbnailMaxPixelSize: max(16, side)]
            guard let i = CGImageSourceCreateThumbnailAtIndex(s, n, options as CFDictionary) else { throw .damaged("The picture cannot be unpacked.") }
            return CIImage(cgImage: try plain(i))
        }
        // Unpacked here and now: later nobody would hear of an error
        guard let i = CGImageSourceCreateImageAtIndex(s, n, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary), CGImageSourceGetStatusAtIndex(s, n) == .statusComplete else { throw .damaged("The picture cannot be unpacked.") }
        let c = CIImage(cgImage: try plain(i)).oriented(forExifOrientation: Int32(info.orientation))
        return c.transformed(by: CGAffineTransform(translationX: -c.extent.minX, y: -c.extent.minY))
    }
    /// Grey, indexed and CMYK pictures become sRGB; the others stay as they are.
    private static func plain(_ i: CGImage) throws(Trouble) -> CGImage {
        if i.colorSpace?.model == .rgb, [8, 16, 32].contains(i.bitsPerComponent), i.bitsPerPixel >= 24 { return i }
        let isDeep = i.bitsPerComponent > 8
        guard let c = CGContext(data: nil, width: i.width, height: i.height, bitsPerComponent: isDeep ? 16 : 8, bytesPerRow: 0, space: Colours.sRGB.space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | (isDeep ? CGBitmapInfo.byteOrder16Little.rawValue : 0)) else { throw .refused("There is not enough memory for this picture.") }
        c.draw(i, in: CGRect(x: 0, y: 0, width: i.width, height: i.height))
        guard let r = c.makeImage() else { throw .refused("There is not enough memory for this picture.") }
        return r
    }

    /// Only known fields, and only what was asked for. Never serial numbers, names, comments or the maker's own notes.
    static func details(_ data: Data, camera: Bool, place: Bool) -> [CFString: Any] {
        guard camera || place, let s = try? open(data), let p = CGImageSourceCopyPropertiesAtIndex(s, index(s), nil) as? [CFString: Any] else { return [:] }
        func pick(_ d: CFString, _ keys: [CFString]) -> [CFString: Any]? {
            guard let all = p[d] as? [CFString: Any] else { return nil }
            let r = all.filter { keys.contains($0.key) }
            return r.isEmpty ? nil : r
        }
        var r: [CFString: Any] = [:]
        if camera {
            r[kCGImagePropertyTIFFDictionary] = pick(kCGImagePropertyTIFFDictionary, [kCGImagePropertyTIFFMake, kCGImagePropertyTIFFModel, kCGImagePropertyTIFFDateTime])
            r[kCGImagePropertyExifDictionary] = pick(kCGImagePropertyExifDictionary, [
                kCGImagePropertyExifDateTimeOriginal, kCGImagePropertyExifDateTimeDigitized, kCGImagePropertyExifOffsetTimeOriginal, kCGImagePropertyExifExposureTime, kCGImagePropertyExifFNumber, kCGImagePropertyExifISOSpeedRatings,
                kCGImagePropertyExifFocalLength, kCGImagePropertyExifFocalLenIn35mmFilm, kCGImagePropertyExifLensModel, kCGImagePropertyExifFlash, kCGImagePropertyExifExposureBiasValue, kCGImagePropertyExifExposureProgram,
            ])
        }
        if place {
            r[kCGImagePropertyGPSDictionary] = pick(kCGImagePropertyGPSDictionary, [kCGImagePropertyGPSLatitude, kCGImagePropertyGPSLatitudeRef, kCGImagePropertyGPSLongitude, kCGImagePropertyGPSLongitudeRef, kCGImagePropertyGPSAltitude, kCGImagePropertyGPSAltitudeRef])
        }
        return r
    }
}

/// Pictures that recipes need for backgrounds and watermarks, kept in the app's folder under what is in them.
public struct Assets: Sendable {
    public let folder: URL
    public init(folder: URL) { self.folder = folder }

    static func isName(_ s: String) -> Bool {
        let p = s.split(separator: ".", omittingEmptySubsequences: false)
        return p.count == 2 && p[0].utf8.count == 64 && p[0].utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) } && ["jpg", "png", "heic", "tif", "webp"].contains(p[1])
    }
    public func add(_ url: URL) throws -> String { try add(PictureFile.read(url).0) }
    public func add(_ data: Data) throws -> String {
        let info = try PictureFile.inspect(data)
        let name = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() + "." + info.kind
        let place = folder.appendingPathComponent(name)
        if (try? Data(contentsOf: place)) == data { return name }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let part = folder.appendingPathComponent(Disk.partial + UUID().uuidString)
        try Disk.write(data, to: part, mode: 0o600)
        guard rename(part.path, place.path) == 0 else { let why = Disk.reason(); unlink(part.path); throw Trouble.refused(why) }
        return name
    }
    func picture(_ name: String?, side: Int, what: String) throws(Trouble) -> CIImage {
        guard let name, Self.isName(name) else { throw .refused("No picture was chosen for the \(what).") }
        let data: Data
        do { data = try PictureFile.read(folder.appendingPathComponent(name)).0 } catch { throw .refused("The picture for the \(what) is missing. Choose it again.") }
        return try PictureFile.picture(data, PictureFile.inspect(data), side: side)
    }
}
