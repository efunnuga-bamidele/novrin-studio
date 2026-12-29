import CoreGraphics
import CoreImage
import CoreImage.CIFilterBuiltins
import CoreText
import Foundation

/// Draws a result from a picture and its steps. The same for the window, the list and the export; only the size differs.
enum Renderer {
    /// Wide enough for all usual photo colours, linear as light is.
    static let context = CIContext(options: [
        .workingColorSpace: CGColorSpace(name: CGColorSpace.extendedLinearITUR_2020)!, .workingFormat: CIFormat.RGBAh, .cacheIntermediates: false, .highQualityDownsample: true, .name: "Novrin Studio",
    ])

    struct Ingredients {
        /// Upright, lower left corner at 0. May be smaller than the real one.
        var picture: CIImage
        var mask: Mask?
        var ground: CIImage?
        var mark: CIImage?
    }

    /// `part`: 1 draws the result in its real size, 0.5 in half.
    static func draw(_ i: Ingredients, _ steps: Steps, _ plan: Plan, part: Double = 1) -> CIImage {
        let k = i.picture.extent.width / Double(plan.source.width)
        var p = toned(i.picture, steps.tone, k)
        if steps.cut.isOn, let m = i.mask { p = cut(p, m, steps.cut) }
        p = placed(p, plan, k, part)
        // Larger dots need a wider step to look equally sharp
        p = sharpened(p, steps.tone.sharp, radius: 1.2 * min(4, max(1, plan.scale)) * part)
        let sheet = CGRect(x: 0, y: 0, width: max(1, (Double(plan.result.width) * part).rounded()), height: max(1, (Double(plan.result.height) * part).rounded()))
        // Also when it is clear, the sheet has its full size
        p = p.composited(over: ground(steps, i.ground, sheet) ?? CIImage(color: .clear).cropped(to: sheet))
        p = framed(p, steps.frame, sheet)
        if let m = mark(steps.mark, i.mark, steps.frame, sheet) { p = m.composited(over: p) }
        return p.cropped(to: sheet)
    }
    /// Whether every dot of the result is there, so that the file needs no transparency.
    static func isOpaque(_ info: PictureInfo, _ s: Steps) -> Bool {
        guard s.frame.round == 0 else { return false }
        if s.cut.isOn, s.cut.ground == .colour { return true }
        let isWhole = !info.hasAlpha && (!s.cut.isOn || s.cut.ground == .blur)
        return isWhole || (s.size.kind == .box && s.size.how == .margin && !s.cut.isOn)
    }

    // MARK: Colour

    private static func toned(_ i: CIImage, _ t: Steps.Tone, _ k: Double) -> CIImage {
        let e = i.extent
        var p = i
        if t.noise > 0 {
            let f = CIFilter.noiseReduction()
            f.inputImage = p.clampedToExtent()
            f.noiseLevel = Float(t.noise * 0.08)
            f.sharpness = 0
            p = f.outputImage!.cropped(to: e)
        }
        if t.warmth != 0 {
            let f = CIFilter.temperatureAndTint()
            f.inputImage = p
            f.neutral = CIVector(x: 6500, y: 0)
            f.targetNeutral = CIVector(x: 6500 - t.warmth * (t.warmth > 0 ? 2000 : 3500), y: 0)
            p = f.outputImage!
        }
        if t.light != 0 {
            let f = CIFilter.exposureAdjust()
            f.inputImage = p
            f.ev = Float(t.light * 2)
            p = f.outputImage!
        }
        if t.contrast != 0 {
            // On the eye's scale, where the middle is the middle
            p = eyes(p) { x in
                let f = CIFilter.colorControls()
                f.inputImage = x
                f.contrast = Float(t.contrast > 0 ? 1 + t.contrast : 1 + t.contrast * 0.7)
                f.saturation = 1
                f.brightness = 0
                return f.outputImage!
            }
        }
        if t.colour != 0 {
            let f = CIFilter.colorControls()
            f.inputImage = p
            f.contrast = 1
            f.brightness = 0
            f.saturation = Float(1 + t.colour)
            p = f.outputImage!
        }
        return p
    }
    private static func eyes(_ i: CIImage, _ body: (CIImage) -> CIImage) -> CIImage {
        let a = CIFilter.linearToSRGBToneCurve()
        a.inputImage = i
        let b = CIFilter.sRGBToneCurveToLinear()
        b.inputImage = body(a.outputImage!)
        return b.outputImage!
    }
    private static func sharpened(_ i: CIImage, _ x: Double, radius: Double) -> CIImage {
        guard x > 0 else { return i }
        let e = i.extent, f = CIFilter.unsharpMask()
        f.inputImage = i.clampedToExtent()
        f.radius = Float(radius)
        f.intensity = Float(x * 1.2)
        // Sharpening may not make clear parts visible
        return f.outputImage!.cropped(to: e).applyingFilter("CISourceInCompositing", parameters: [kCIInputBackgroundImageKey: i])
    }

    // MARK: Cutting out

    /// Pulled in and softened, in the size of the picture.
    private static func shaped(_ m: Mask, _ c: Steps.Cut, to e: CGRect) -> CIImage {
        let long = Double(max(m.width, m.height)), all = m.image.extent
        var i = m.image
        if c.pull > 0 {
            // After blurring by d, the place d inside the edge has the value 0.84: made steep again there
            let g = CIFilter.gaussianBlur()
            g.inputImage = i.clampedToExtent()
            g.radius = Float(max(0.5, c.pull * 0.005 * long))
            i = ramp(g.outputImage!, 0.72, 0.96).cropped(to: all)
        }
        if c.soft > 0 {
            let g = CIFilter.gaussianBlur()
            g.inputImage = i.clampedToExtent()
            g.radius = Float(c.soft * 0.01 * long)
            i = g.outputImage!.cropped(to: all)
        }
        return i.clampedToExtent().transformed(by: CGAffineTransform(scaleX: e.width / all.width, y: e.height / all.height)).cropped(to: e)
    }
    private static func ramp(_ i: CIImage, _ low: Double, _ high: Double) -> CIImage {
        let k = 1 / (high - low), f = CIFilter.colorMatrix(), v = CIVector(x: k, y: 0, z: 0, w: 0)
        f.inputImage = i
        f.rVector = v; f.gVector = v; f.bVector = v
        f.aVector = CIVector(x: 0, y: 0, z: 0, w: 1)
        f.biasVector = CIVector(x: -low * k, y: -low * k, z: -low * k, w: 0)
        let c = CIFilter.colorClamp()
        c.inputImage = f.outputImage!
        return c.outputImage!
    }
    private static func cut(_ p: CIImage, _ m: Mask, _ c: Steps.Cut) -> CIImage {
        let e = p.extent, shape = shaped(m, c, to: e), nothing = CIImage(color: .clear).cropped(to: e)
        func blend(_ i: CIImage, over b: CIImage, _ s: CIImage) -> CIImage {
            let f = CIFilter.blendWithMask()
            f.inputImage = i
            f.backgroundImage = b
            f.maskImage = s
            return f.outputImage!.cropped(to: e)
        }
        guard c.ground == .blur else { return blend(p, over: nothing, shape) }
        let long = max(e.width, e.height), radius = Float(max(0.5, (0.002 + c.blur * 0.05) * long))
        func blurred(_ i: CIImage) -> CIImage {
            let g = CIFilter.gaussianBlur()
            g.inputImage = i.clampedToExtent()
            g.radius = radius
            return g.outputImage!.cropped(to: e)
        }
        // Only the background is blurred: the subject would leave a glow around itself. Where nothing of it is near, the whole picture has to do.
        let alone = blurred(blend(nothing, over: p, shape))
        let f = CIFilter.colorMatrix(), clamp = CIFilter.colorClamp()
        f.inputImage = alone
        f.aVector = CIVector(x: 0, y: 0, z: 0, w: 40)
        clamp.inputImage = f.outputImage!
        return blend(p, over: clamp.outputImage!.composited(over: blurred(p)), shape)
    }

    static func outline(_ p: CIImage, _ m: Mask, _ c: Steps.Cut) -> CIImage {
        let f = CIFilter.blendWithMask(), dark = CIImage(color: colour(Tint(0x5A0A1E), 0.8)).cropped(to: p.extent)
        f.inputImage = p
        f.backgroundImage = dark.composited(over: p)
        f.maskImage = shaped(m, c, to: p.extent)
        return f.outputImage!.cropped(to: p.extent)
    }

    // MARK: Place and size

    /// Turned, mirrored, straightened, cropped and in its size, at its place on the sheet.
    private static func placed(_ i: CIImage, _ plan: Plan, _ k: Double, _ part: Double) -> CIImage {
        var p = i.clampedToExtent(), e = i.extent
        func move(_ t: CGAffineTransform) {
            // Always back to the corner, so that quarters and mirrors land on whole dots
            let r = e.applying(t)
            p = p.transformed(by: t.concatenating(CGAffineTransform(translationX: -r.minX, y: -r.minY)))
            e = CGRect(origin: .zero, size: r.size)
        }
        switch plan.place.turn {
        case 1: move(CGAffineTransform(a: 0, b: -1, c: 1, d: 0, tx: 0, ty: 0))
        case 2: move(CGAffineTransform(a: -1, b: 0, c: 0, d: -1, tx: 0, ty: 0))
        case 3: move(CGAffineTransform(a: 0, b: 1, c: -1, d: 0, tx: 0, ty: 0))
        default: break
        }
        if plan.place.isMirrored { move(CGAffineTransform(a: -1, b: 0, c: 0, d: 1, tx: 0, ty: 0)) }
        if plan.place.tilt != 0 {
            // Clockwise, while y goes up here
            let t = CGAffineTransform(translationX: e.midX, y: e.midY).rotated(by: -plan.place.tilt * .pi / 180).translatedBy(x: -e.midX, y: -e.midY)
            p = p.transformed(by: t)
        }
        let c = plan.crop, fx = (e.width - plan.frame.width * k) / 2, fy = (e.height - plan.frame.height * k) / 2
        // The lower left corner of what is used
        let x = fx + c.minX * k, y = fy + (plan.frame.height - c.maxY) * k
        let to = plan.inner, sheet = Double(plan.result.height) * part
        let left = (to.minX * part).rounded(), low = (sheet.rounded() - (to.maxY * part).rounded()), w = max(1, (to.width * part).rounded()), h = max(1, (to.height * part).rounded())
        let sx = w / (c.width * k), sy = h / (c.height * k)
        p = p.transformed(by: CGAffineTransform(translationX: -x, y: -y))
        if abs(sx - 1) > 1e-9 || abs(sy - 1) > 1e-9 {
            let scale = { (i: CIImage) -> CIImage in
                let f = CIFilter.lanczosScaleTransform()
                f.inputImage = i
                f.scale = Float(sy)
                f.aspectRatio = Float(sx / sy)
                return f.outputImage!
            }
            // Smaller: light is added up as it is. Larger: on the eye's scale, which leaves no dark rims
            p = sy > 1 ? eyes(p, scale) : scale(p)
        }
        return p.cropped(to: CGRect(x: 0, y: 0, width: w, height: h)).transformed(by: CGAffineTransform(translationX: left, y: low))
    }

    // MARK: The sheet

    static func colour(_ t: Tint, _ alpha: Double = 1) -> CIColor { CIColor(red: t.red, green: t.green, blue: t.blue, alpha: alpha, colorSpace: Colours.sRGB.space)! }
    private static func ground(_ s: Steps, _ picture: CIImage?, _ sheet: CGRect) -> CIImage? {
        let hasMargin = s.size.kind == .box && s.size.how == .margin
        switch s.cut.isOn ? s.cut.ground : nil {
        case .clear?: return nil
        case .colour?: return CIImage(color: colour(s.cut.colour)).cropped(to: sheet)
        case .picture?: return picture.map { filling($0, sheet) }
        case .blur?, nil: return hasMargin ? CIImage(color: colour(s.size.margin)).cropped(to: sheet) : nil
        }
    }
    private static func filling(_ i: CIImage, _ r: CGRect) -> CIImage {
        let k = max(r.width / i.extent.width, r.height / i.extent.height), f = CIFilter.lanczosScaleTransform()
        f.inputImage = i.clampedToExtent()
        f.scale = Float(k)
        return f.outputImage!.transformed(by: CGAffineTransform(translationX: (r.width - i.extent.width * k) / 2, y: (r.height - i.extent.height * k) / 2)).cropped(to: r)
    }
    private static func rounded(_ r: CGRect, _ radius: Double, _ c: CIColor) -> CIImage {
        guard radius > 0 else { return CIImage(color: c).cropped(to: r) }
        let f = CIFilter.roundedRectangleGenerator()
        f.extent = r
        f.radius = Float(radius)
        f.color = c
        return f.outputImage!
    }
    private static func frame(_ f: Steps.Frame, _ sheet: CGRect) -> (radius: Double, width: Double) {
        let short = min(sheet.width, sheet.height)
        return (f.round * short / 2, (f.width * short / 5).rounded())
    }
    private static func framed(_ i: CIImage, _ f: Steps.Frame, _ sheet: CGRect) -> CIImage {
        let (radius, width) = frame(f, sheet)
        var p = i
        if width >= 1 {
            let ring = CIImage(color: colour(f.colour)).cropped(to: sheet).applyingFilter("CISourceOutCompositing", parameters: [kCIInputBackgroundImageKey: rounded(sheet.insetBy(dx: width, dy: width), max(0, radius - width), .white)])
            p = ring.composited(over: p)
        }
        if radius > 0 { p = p.applyingFilter("CISourceInCompositing", parameters: [kCIInputBackgroundImageKey: rounded(sheet, radius, .white)]) }
        return p
    }

    // MARK: Watermark

    private static func mark(_ m: Steps.Mark, _ picture: CIImage?, _ f: Steps.Frame, _ all: CGRect) -> CIImage? {
        var i: CIImage
        // Inside the frame, and at a corner clear of its rounding
        let border = frame(f, all), sheet = all.insetBy(dx: border.width, dy: border.width)
        let width = max(4, m.size * sheet.width)
        switch m.kind {
        case .none: return nil
        case .text: guard let t = text(m, width: width, most: sheet.height * 0.9) else { return nil }; i = t
        case .picture:
            guard let picture else { return nil }
            let k = min(width / picture.extent.width, sheet.height * 0.9 / picture.extent.height), f = CIFilter.lanczosScaleTransform()
            f.inputImage = picture
            f.scale = Float(k)
            i = f.outputImage!
        }
        let fade = CIFilter.colorMatrix()
        fade.inputImage = i
        fade.aVector = CIVector(x: 0, y: 0, z: 0, w: m.strength)
        i = fade.outputImage!
        if m.tilt != 0 { i = i.transformed(by: CGAffineTransform(rotationAngle: m.tilt * .pi / 180)) }
        let e = i.extent, column = Double(m.place % 3), row = Double(m.place / 3), isCorner = column != 1 && row != 1
        let edge = 0.03 * min(all.width, all.height) + (isCorner ? max(0, border.radius - border.width) * 0.3 : 0)
        let x = sheet.minX + edge + (sheet.width - 2 * edge - e.width) * column / 2, y = sheet.minY + edge + (sheet.height - 2 * edge - e.height) * (2 - row) / 2
        return i.transformed(by: CGAffineTransform(translationX: (x - e.minX).rounded(), y: (y - e.minY).rounded())).cropped(to: sheet)
    }
    private static func text(_ m: Steps.Mark, width: Double, most: Double) -> CIImage? {
        let words = m.text.components(separatedBy: .newlines).joined(separator: " ").trimmingCharacters(in: .whitespaces)
        guard !words.isEmpty else { return nil }
        let base = CTFontCreateUIFontForLanguage(.emphasizedSystem, 100, nil)!
        let font: CTFont = switch m.font {
        case .plain: base
        case .serif: CTFontCreateWithName("Georgia-Bold" as CFString, 100, nil)
        case .round: CTFontCreateWithName("ArialRoundedMTBold" as CFString, 100, nil)
        case .mono: CTFontCreateWithName("Menlo-Bold" as CFString, 100, nil)
        }
        let c = CGColor(srgbRed: m.colour.red, green: m.colour.green, blue: m.colour.blue, alpha: 1)
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: words, attributes: [.init(kCTFontAttributeName as String): font, .init(kCTForegroundColorAttributeName as String): c]))
        var up: CGFloat = 0, down: CGFloat = 0
        let long = CTLineGetTypographicBounds(line, &up, &down, nil), high = up + down
        guard long > 0, high > 0 else { return nil }
        let k = min(width / long, most / high)
        let w = Int((long * k).rounded(.up)) + 2, h = Int((high * k).rounded(.up)) + 2
        guard let g = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: Colours.sRGB.space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        g.translateBy(x: 1, y: 1)
        g.scaleBy(x: k, y: k)
        g.textPosition = CGPoint(x: 0, y: down)
        CTLineDraw(line, g)
        return g.makeImage().map { CIImage(cgImage: $0) }
    }
}
