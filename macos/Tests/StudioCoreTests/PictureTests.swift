import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import StudioCore

@Suite struct PictureTests {
    @Test func aPictureWithoutStepsKeepsEveryDot() throws {
        let i = Drawings.scene(.duck, width: 301, height: 223), back = Pixels(decode(try make(Drawings.file(i, .png))))
        let a = Pixels(i)
        #expect(back.width == 301 && back.height == 223)
        #expect(zip(a.v, back.v).allSatisfy { abs(Int($0) - Int($1)) <= 1 })
    }

    /// What is stored so that, with the noted turn, it shows red, green, blue, yellow.
    @Test(arguments: 1...8) func allEightOrientations(_ o: Int) throws {
        let shown: [Int: [String]] = [1: ["R", "G", "B", "Y"], 2: ["G", "R", "Y", "B"], 3: ["Y", "B", "G", "R"], 4: ["B", "Y", "R", "G"], 5: ["R", "B", "G", "Y"], 6: ["B", "R", "Y", "G"], 7: ["Y", "G", "B", "R"], 8: ["G", "Y", "R", "B"]]
        for type in [UTType.jpeg, .png, .tiff, .heic] {
            let d = Drawings.file(Drawings.quarters(120, 80), type, orientation: o), info = try PictureFile.inspect(d)
            #expect(info.dots == (o >= 5 ? Dots(80, 120) : Dots(120, 80)) && info.orientation == o)
            let r = try make(d), p = Pixels(decode(r))
            #expect(Dots(p.width, p.height) == info.dots)
            #expect(corners(p) == shown[o]!, "\(type.identifier) \(o)")
            #expect((properties(r)[kCGImagePropertyOrientation] as? Int ?? 1) == 1)
            // The small picture for the window is turned the same way
            let small = try maker.preview(Job(id: "", file: URL(fileURLWithPath: "/"), stamp: Disk.stamp(URL(fileURLWithPath: "/"))!, info: info, steps: Steps(), place: Place(), strokes: []), d, side: 40, found: nil)
            #expect(max(small.width, small.height) == 40 && corners(Pixels(small)) == shown[o]!, "small \(type.identifier) \(o)")
        }
    }

    @Test func turningMirroringAndCropping() throws {
        let d = Drawings.file(Drawings.quarters(120, 80), .png)
        func look(_ p: Place) throws -> [String] { corners(Pixels(decode(try make(d, Steps(), p)))) }
        #expect(try look(place { $0.turn = 1 }) == ["B", "R", "Y", "G"])
        #expect(try look(place { $0.turn = 2 }) == ["Y", "B", "G", "R"])
        #expect(try look(place { $0.turn = 3 }) == ["G", "Y", "R", "B"])
        #expect(try look(place { $0.isMirrored = true }) == ["G", "R", "Y", "B"])
        #expect(try look(place { $0.turn = 1; $0.isMirrored = true }) == ["R", "B", "G", "Y"])
        let c = Pixels(decode(try make(d, Steps(), place { $0.crop = Part(x: 0.5, y: 0, width: 0.5, height: 0.5) })))
        #expect(c.width == 60 && c.height == 40)
        #expect([(0, 0), (59, 0), (0, 39), (59, 39)].allSatisfy { c.isNear($0.0, $0.1, green) }, "only green, up to the edge")
    }

    @Test func straighteningTurnsClockwiseWithoutEmptyCorners() throws {
        // A line that rises to the right by 5° gets level when the picture is turned clockwise by 5°
        let c = Drawings.canvas(600, 400)
        c.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1)); c.fill(CGRect(x: 0, y: 0, width: 600, height: 400))
        c.translateBy(x: 300, y: 200); c.rotate(by: 5 * .pi / 180)
        c.setFillColor(CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 1)); c.fill(CGRect(x: -500, y: -4, width: 1000, height: 8))
        let p = Pixels(decode(try make(Drawings.file(c.makeImage()!, .png), Steps(), place { $0.tilt = 5 })))
        #expect(p.width < 600 && abs(Double(p.width) / Double(p.height) - 1.5) < 0.01)
        // The centre of the darkness, finer than a dot
        func middle(_ x: Int) -> Double { let d = (0..<p.height).map { Double(255 - p[x, $0][0]) }; return d.enumerated().reduce(0) { $0 + (Double($1.offset) + 0.5) * $1.element } / d.reduce(0, +) }
        #expect(abs(middle(10) - middle(p.width - 10)) < 0.3 && abs(middle(10) - Double(p.height) / 2) < 0.6, "\(middle(10)) \(middle(p.width - 10)) of \(p.height)")
        for (x, y) in [(0, 0), (p.width - 1, 0), (0, p.height - 1), (p.width - 1, p.height - 1)] { #expect(p[x, y] == [255, 255, 255, 255]) }
        for tilt in [-45.0, -10, 0.3, 30, 45] {
            let q = Pixels(decode(try make(Drawings.file(Drawings.plain(301, 200, Tint(0x336699)), .png), Steps(), place { $0.tilt = tilt })))
            #expect(q.v.enumerated().allSatisfy { $0.offset % 4 != 3 || $0.element == 255 }, "no clear dot at \(tilt)°")
        }
    }

    @Test func sizesAreExact() throws {
        let d = Drawings.file(Drawings.quarters(301, 200), .png)
        func dots(_ s: Steps, _ p: Place = Place()) throws -> Dots { let i = decode(try make(d, s, p)); return Dots(i.width, i.height) }
        for n in 2...4 { #expect(try dots(steps { $0.size.kind = .times; $0.size.times = n }) == Dots(301 * n, 200 * n)) }
        #expect(try dots(steps { $0.size.kind = .side; $0.size.side = 100 }) == Dots(100, 66))
        #expect(try dots(steps { $0.size.kind = .side; $0.size.side = 5000 }) == Dots(301, 200), "a longest side never enlarges")
        #expect(try dots(size(100, 100, .inside)) == Dots(100, 66))
        for how in [Steps.Size.How.fill, .margin] { for (w, h) in [(100, 100), (77, 211), (1080, 1350), (1, 1)] { #expect(try dots(size(w, h, how)) == Dots(w, h)) } }
        #expect(try dots(size(333, 555, .fill), place { $0.turn = 1; $0.tilt = 7; $0.crop = Part(x: 0.1, y: 0.2, width: 0.33, height: 0.41) }) == Dots(333, 555))
        for r in ReadySize.all { #expect(try Plan(Dots(4000, 3000), Place(), .init(box: r.width, r.height, .fill)).result == Dots(r.width, r.height)) }
        #expect(ReadySize.all.first { $0.name.contains("35 × 45") }.map { [$0.width, $0.height, $0.dpi] } == [413, 531, 300])
        #expect(ReadySize.all.first { $0.name.contains("A4") }.map { [$0.width, $0.height] } == [2480, 3508])
        #expect(properties(try make(d, steps { $0.size = .init(box: 413, 531, .fill, dpi: 300) }, Place(), output(.jpeg)))[kCGImagePropertyDPIWidth] as? Double == 300)
    }

    @Test func enlargingStaysInPlace() throws {
        // Quarters stay quarters: nothing is moved by half a dot
        for n in [2, 3, 4] {
            let p = Pixels(decode(try make(Drawings.file(Drawings.quarters(40, 40), .png), steps { $0.size.kind = .times; $0.size.times = n })))
            let row = (0..<p.width).map { p[$0, 4][0] }, edge = row.firstIndex { $0 < (red[0] + green[0]) / 2 }!
            #expect(abs(edge - 20 * n) <= 1)
            #expect(corners(p) == ["R", "G", "B", "Y"])
        }
    }

    @Test func marginAndFill() throws {
        let d = Drawings.file(Drawings.quarters(200, 100), .png)
        let m = Pixels(decode(try make(d, steps { $0.size = .init(box: 200, 200, .margin); $0.size.margin = Tint(0x123456) })))
        #expect(m.isNear(5, 5, [0x12, 0x34, 0x56, 255]) && m.isNear(5, 194, [0x12, 0x34, 0x56, 255]) && m.isNear(50, 55, red) && m.isNear(150, 145, yellow))
        let f = Pixels(decode(try make(d, size(100, 100, .fill))))
        #expect(corners(f) == ["R", "G", "B", "Y"] && f.isNear(45, 5, red, 4) && f.isNear(54, 5, green, 4))
    }

    @Test func framesAndCorners() throws {
        let d = Drawings.file(Drawings.plain(200, 100, Tint(0x336699)), .png)
        let p = Pixels(decode(try make(d, steps { $0.frame.round = 1; $0.frame.width = 0.5; $0.frame.colour = Tint(0xFF0000) })))
        #expect(p.width == 200 && p.height == 100)
        #expect(p[0, 0][3] == 0 && p[199, 99][3] == 0, "round corners are clear")
        #expect(p.isNear(100, 4, [255, 0, 0, 255]) && p.isNear(100, 50, [0x33, 0x66, 0x99, 255]) && p.isNear(100, 12, [0x33, 0x66, 0x99, 255]))
        let j = Pixels(decode(try make(d, steps { $0.frame.round = 1 }, Place(), output(.jpeg))))
        #expect(j.isNear(0, 0, [255, 255, 255, 255], 6), "white in a JPEG, not black")
    }

    @Test func aWatermarkStaysInsideTheFrame() throws {
        // Black words on a white frame would show at once
        let d = Drawings.file(Drawings.plain(800, 600, Tint(0x3377AA)), .png)
        for place in [0, 2, 5, 6, 8] {
            let p = Pixels(decode(try make(d, steps { $0.frame.width = 0.5; $0.frame.round = 0.4; $0.mark.kind = .text; $0.mark.text = "Novrin"; $0.mark.size = 0.4; $0.mark.strength = 1; $0.mark.colour = .black; $0.mark.place = place })))
            var inside = 0, outside = 0
            for y in 0..<600 { for x in 0..<800 where p[x, y][3] > 250 && p[x, y][0] + p[x, y][1] + p[x, y][2] < 60 { if (60..<740).contains(x), (60..<540).contains(y) { inside += 1 } else { outside += 1 } } }
            #expect(inside > 500 && outside == 0)
        }
    }
    @Test func cuttingCanBePulled() {
        let a = Part(x: 0.2, y: 0.2, width: 0.4, height: 0.4)
        #expect(a.pulled(0, 0, by: 5, -5) == Part(x: 0.6, y: 0, width: 0.4, height: 0.4))
        let thin = a.pulled(-1, 0, by: 5, 0), large = a.pulled(1, 1, by: 9, 9)
        #expect(abs(thin.width - 0.02) < 1e-9 && abs(thin.x - 0.58) < 1e-9 && abs(large.x - 0.2) < 1e-9 && abs(large.width - 0.8) < 1e-9 && abs(large.height - 0.8) < 1e-9)
        for (x, y) in [(-1, -1), (0, -1), (1, -1), (-1, 0), (1, 0), (-1, 1), (0, 1), (1, 1)] { for d in [-0.9, -0.1, 0.05, 0.7] { for shape in [0.4, 1, 2.5] {
            let p = a.shaped(shape).pulled(x, y, by: d, d, shape: shape)
            #expect(p == p.proper && p.width > 0 && (abs(p.width / p.height - shape) < 0.001 || p.width <= 0.011 || p.height <= 0.011))
        } } }
        #expect(Part.whole.shaped(0.5) == Part(x: 0.25, y: 0, width: 0.5, height: 1))
    }
    @Test func watermarksSitWhereTheyShould() throws {
        let d = Drawings.file(Drawings.plain(600, 400, .black), .png)
        for place in 0..<9 {
            let p = Pixels(decode(try make(d, steps { $0.mark.kind = .text; $0.mark.text = "Novrin"; $0.mark.size = 0.2; $0.mark.strength = 1; $0.mark.place = place })))
            var x = 0, y = 0, n = 0
            for b in 0..<400 { for a in 0..<600 where p[a, b][0] > 100 { x += a; y += b; n += 1 } }
            #expect(n > 200 && x / n / 200 == place % 3 && y / n * 3 / 400 == place / 3, "place \(place)")
        }
        let f = Folder(), a = Assets(folder: f.sub("Pictures")), name = try a.add(Drawings.file(Drawings.plain(50, 50, Tint(0x00FF00)), .png))
        let s = steps { $0.mark.kind = .picture; $0.mark.picture = name; $0.mark.size = 0.1; $0.mark.strength = 0.5; $0.mark.place = 0 }
        let p = Pixels(decode(try make(d, s, Place(), output(.png), Maker(assets: a))))
        #expect(p[40, 40][1] > 100 && p[40, 40][0] < 5 && p[300, 200] == [0, 0, 0, 255])
        try FileManager.default.removeItem(at: f.url.appendingPathComponent("Pictures/\(name)"))
        #expect(throws: Trouble.self) { try make(d, s, Place(), output(.png), Maker(assets: a)) }
    }

    @Test func toneGoesTheRightWay() throws {
        let d = Drawings.file(Drawings.plain(64, 64, Tint(0x808080)), .png), c = Drawings.file(Drawings.plain(64, 64, Tint(0xA06040)), .png)
        func dot(_ d: Data, _ body: (inout Steps.Tone) -> Void) throws -> [Int] { Pixels(decode(try make(d, steps { body(&$0.tone) })))[32, 32] }
        #expect(try dot(d) { $0.light = 0.5 }[0] > 160 && dot(d) { $0.light = -0.5 }[0] < 100)
        #expect(try dot(d) { $0.warmth = 0.5 }.enumerated().allSatisfy { [$0.element > 128, true, $0.element < 128, true][$0.offset] })
        #expect(try dot(d) { $0.warmth = -0.5 }[2] > 128)
        let grey = try dot(c) { $0.colour = -1 }
        #expect(abs(grey[0] - grey[1]) <= 1 && abs(grey[1] - grey[2]) <= 1)
        let more = try dot(c) { $0.colour = 0.5 }
        #expect(more[0] - more[2] > 0x60)
        #expect(try dot(c) { $0.contrast = 0.5 }[0] > 0xA0 && dot(c) { $0.contrast = 0.5 }[2] < 0x40)
        let flat = try dot(d) { $0.contrast = 0.8; $0.sharp = 1; $0.noise = 1 }
        #expect(abs(flat[0] - 128) <= 3 && abs(flat[2] - 128) <= 3, "nothing to do on an even grey")
        // Noise gets less, an edge gets steeper
        let n = Drawings.canvas(200, 200)
        var seed: UInt64 = 5
        for y in 0..<200 { for x in 0..<200 { seed = seed &* 6364136223846793005 &+ 1442695040888963407; let v = 0.5 + (Double(seed >> 40 & 0xFF) / 255 - 0.5) * 0.1; n.setFillColor(CGColor(srgbRed: v, green: v, blue: v, alpha: 1)); n.fill(CGRect(x: x, y: y, width: 1, height: 1)) } }
        func spread(_ d: Data) -> Double { let p = Pixels(decode(d)), v = (0..<10_000).map { Double(p[50 + $0 % 100, 50 + $0 / 100][0]) }, m = v.reduce(0, +) / 1e4; return (v.reduce(0) { $0 + ($1 - m) * ($1 - m) } / 1e4).squareRoot() }
        let noisy = Drawings.file(n.makeImage()!, .png)
        #expect(spread(try make(noisy, steps { $0.tone.noise = 1 })) < spread(noisy) * 0.6)
        #expect(spread(try make(noisy, steps { $0.tone.sharp = 1 })) > spread(noisy) * 1.2)
    }
}

@Suite struct ColourTests {
    @Test(arguments: [Colours.sRGB, .p3, .adobe, .proPhoto, .rec2020]) func ownColoursStay(_ c: Colours) throws {
        for f in [Format.png, .tiff, .jpeg, .heic] {
            let i = Drawings.quarters(64, 64, c.space), d = Drawings.file(i, .png)
            #expect(try PictureFile.inspect(d).colours == c)
            let r = decode(try make(d, Steps(), Place(), output(f, 1)))
            #expect(Colours(r.colorSpace) == c, "\(f) \(c)")
            // Compared in its own space, so that nothing outside sRGB is cut off unseen
            let a = Pixels(i, c.space), b = Pixels(r, c.space)
            for (x, y) in [(10, 10), (50, 10), (10, 50), (50, 50)] { #expect(b.isNear(x, y, a[x, y], f.hasQuality ? 6 : 1), "\(f) \(c) \(a[x, y]) \(b[x, y])") }
        }
    }
    @Test func wideColourSurvivesTheSteps() throws {
        // The strongest red of P3 is outside sRGB
        let c = Drawings.canvas(64, 64, Colours.p3.space)
        c.setFillColor(CGColor(colorSpace: Colours.p3.space, components: [1, 0, 0, 1])!); c.fill(CGRect(x: 0, y: 0, width: 64, height: 64))
        let d = Drawings.file(c.makeImage()!, .png)
        for s in [steps { $0.size.kind = .times }, size(20, 20, .fill), size(100, 90, .margin), steps { $0.frame.width = 0.1 }, steps { $0.tone.sharp = 0.5 }] {
            let r = decode(try make(d, s)), p = Pixels(r, Colours.p3.space)
            #expect(Colours(r.colorSpace) == .p3 && p.isNear(p.width / 2, p.height / 2, [255, 0, 0, 255], 2))
        }
        var web = output(.png)
        web.isWeb = true
        let r = decode(try make(d, Steps(), Place(), web))
        #expect(r.colorSpace?.name == CGColorSpace.sRGB && Pixels(r)[32, 32] == [255, 0, 0, 255])
    }
    @Test func deepPicturesStayDeep() throws {
        // 16 bits: steps that are finer than 8 bits can hold
        let c = Drawings.canvas(512, 8, deep: true)
        for x in 0..<512 { let v = 0.25 + Double(x) / 512 / 64; c.setFillColor(CGColor(srgbRed: v, green: v, blue: v, alpha: 1)); c.fill(CGRect(x: x, y: 0, width: 1, height: 8)) }
        let d = Drawings.file(c.makeImage()!, .png)
        #expect(try PictureFile.inspect(d).isDeep)
        for f in [Format.png, .tiff] {
            let i = decode(try make(d, Steps(), Place(), output(f)))
            #expect(i.bitsPerComponent == 16)
            let v = i.dataProvider!.data! as Data, n = i.bitsPerPixel / 16
            #expect(Set((0..<512).map { x in v.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: x * n * 2, as: UInt16.self) } }).count > 200)
        }
        #expect(decode(try make(d, Steps(), Place(), output(.jpeg))).bitsPerComponent == 8)
    }
    @Test func greyIndexedAndCMYK() throws {
        let g = CGContext(data: nil, width: 40, height: 40, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.genericGrayGamma2_2)!, bitmapInfo: 0)!
        g.setFillColor(gray: 0.5, alpha: 1); g.fill(CGRect(x: 0, y: 0, width: 40, height: 40))
        let k = CGContext(data: nil, width: 40, height: 40, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.genericCMYK)!, bitmapInfo: CGImageAlphaInfo.none.rawValue)!
        k.setFillColor(CGColor(genericCMYKCyan: 0, magenta: 1, yellow: 1, black: 0, alpha: 1)); k.fill(CGRect(x: 0, y: 0, width: 40, height: 40))
        let table: [UInt8] = [255, 0, 0, 0, 0, 255]
        let x = CGImage(width: 40, height: 40, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: 40, space: CGColorSpace(indexedBaseSpace: Colours.sRGB.space, last: 1, colorTable: table)!, bitmapInfo: [], provider: CGDataProvider(data: Data(repeating: 1, count: 1600) as CFData)!, decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
        let a = Pixels(decode(try make(Drawings.file(g.makeImage()!, .png))))
        #expect(abs(a[20, 20][0] - 128) < 4 && a[20, 20][0] == a[20, 20][2])
        let b = Pixels(decode(try make(Drawings.file(k.makeImage()!, .tiff))))
        #expect(b[20, 20][0] > 200 && b[20, 20][1] < 80)
        #expect(Pixels(decode(try make(Drawings.file(x, .png)))).isNear(20, 20, [0, 0, 255, 255]))
    }
    @Test func transparencyIsKeptOrFilled() throws {
        let d = Drawings.file(Drawings.plain(80, 80, Tint(0x336699), halfClear: true), .png)
        #expect(try PictureFile.inspect(d).hasAlpha)
        for f in [Format.png, .heic, .tiff] {
            let p = Pixels(decode(try make(d, Steps(), Place(), output(f, 1))))
            #expect(p[40, 10][3] == 255 && p[40, 70][3] == 0 && p.isNear(40, 10, [0x33, 0x66, 0x99, 255], 4), "\(f)")
        }
        let j = Pixels(decode(try make(d, Steps(), Place(), output(.jpeg))))
        #expect(j.isNear(40, 70, [255, 255, 255, 255], 3))
        let opaque = decode(try make(Drawings.file(Drawings.plain(8, 8, .black), .png)))
        #expect([.none, .noneSkipLast, .noneSkipFirst].contains(opaque.alphaInfo) || Pixels(opaque)[4, 4][3] == 255)
    }
}
