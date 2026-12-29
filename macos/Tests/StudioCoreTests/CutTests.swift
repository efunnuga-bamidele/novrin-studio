import CoreGraphics
import CoreImage
import Foundation
import Testing
@testable import StudioCore

@Suite struct CutTests {
    static func cut(_ body: (inout Steps.Cut) -> Void = { _ in }) -> Steps { steps { $0.cut.isOn = true; $0.cut.soft = 0; $0.cut.pull = 0; body(&$0.cut) } }

    /// The stated error: at least 95% overlap with the true outline, at most 1% of the dots wrong. Also from a turned photo.
    @Test(arguments: Drawings.Thing.allCases) func outlinesAreRight(_ t: Drawings.Thing) throws {
        for (w, h) in [(1200, 900), (3000, 2250)] {
            let p = Pixels(decode(try make(Drawings.file(Drawings.scene(t, width: w, height: h), .jpeg), Self.cut()))), truth = Drawings.truth(t, w, h)
            #expect(p.width == w && p.height == h)
            var both = 0, any = 0, wrong = 0
            for n in 0..<w * h { let a = p.v[n * 4 + 3] > 127, b = truth[n] > 127; if a && b { both += 1 }; if a || b { any += 1 }; if a != b { wrong += 1 } }
            #expect(Double(both) / Double(any) > 0.95, "\(t) \(w): \(Double(both) / Double(any))")
            #expect(Double(wrong) / Double(w * h) < 0.01)
        }
    }

    @Test func whatIsClearKeepsNoColour() throws {
        // Without that, the removed background could be brought back from the file
        // HEIC smears a few dots right at the edge
        for f in [Format.png, .tiff, .heic] {
            let i = decode(try make(Drawings.file(Drawings.scene(.mug), .png), Self.cut(), Place(), output(f, 1)))
            let v = i.dataProvider!.data! as Data, n = i.bitsPerPixel / 8
            var clear = 0, loud = 0
            for y in 0..<i.height { for x in 0..<i.width { let k = y * i.bytesPerRow + x * n; if v[k + 3] == 0 { clear += 1; if max(v[k], v[k + 1], v[k + 2]) > 3 { loud += 1 } } } }
            #expect(clear > i.width * i.height / 2 && loud <= (f == .heic ? clear / 1000 : 0), "\(f): \(loud) of \(clear)")
        }
    }

    @Test func newBackgrounds() throws {
        let d = Drawings.file(Drawings.scene(.duck), .png), before = Pixels(decode(d))
        let c = Pixels(decode(try make(d, Self.cut { $0.ground = .colour; $0.colour = Tint(0x00FF00) })))
        #expect(c[50, 50] == [0, 255, 0, 255] && c.isNear(600, 560, before[600, 560], 2) && c.v.enumerated().allSatisfy { $0.offset % 4 != 3 || $0.element == 255 })
        let f = Folder(), a = Assets(folder: f.sub("Pictures")), name = try a.add(Drawings.file(Drawings.quarters(300, 300), .png))
        let p = Pixels(decode(try make(d, Self.cut { $0.ground = .picture; $0.picture = name }, Place(), output(.png), Maker(assets: a))))
        #expect(p.isNear(20, 20, red) && p.isNear(1180, 880, yellow) && p.isNear(600, 560, before[600, 560], 2))
        let b = Pixels(decode(try make(d, Self.cut { $0.ground = .blur; $0.blur = 1 })))
        #expect(b.isNear(600, 560, before[600, 560], 2))
        // Beside the yellow duck the blurred wall stays a wall: no yellow glow
        #expect(b[640, 330][2] > before[640, 330][2] - 25, "\(b[640, 330]) was \(before[640, 330])")
        // Nor does a white label shine beside the bottle
        let e = Drawings.file(Drawings.scene(.bottle, hue: 1), .png), was = Pixels(decode(e)), h = Pixels(decode(try make(e, Self.cut { $0.ground = .blur; $0.blur = 0.4 })))
        #expect([730, 740, 760, 470, 460, 440].allSatisfy { h.isNear($0, 520, was[$0 + ($0 < 600 ? -40 : 40), 520], 14) }, "\([730, 740, 760, 470, 460, 440].map { h[$0, 520] }) was \(was[770, 520])")
        // The background goes under the margin too, and keeps its colour whatever happens to the light
        let m = Pixels(decode(try make(d, steps { $0.cut.isOn = true; $0.cut.ground = .colour; $0.cut.colour = Tint(0xFFFFFF); $0.size = .init(box: 500, 500, .margin); $0.size.margin = .black; $0.tone.light = -0.8 })))
        #expect(m[5, 5] == [255, 255, 255, 255] && m[5, 250] == [255, 255, 255, 255])
    }

    @Test func theBrushAddsAndTakesAway() throws {
        let d = Drawings.file(Drawings.scene(.duck), .png)
        let add = Stroke(keeps: true, radius: 0.05, points: [0.1, 0.1, 0.2, 0.1]), gone = Stroke(keeps: false, radius: 0.05, points: [0.5, 0.62])
        let p = Pixels(decode(try make(d, Self.cut(), strokes: [add, gone])))
        #expect(p[180, 90][3] == 255 && p[120, 90][3] == 255 && p[180, 160][3] == 0 && p[600, 558][3] == 0 && p[600, 640][3] == 255)
        // Round ends, half a width beyond the last place
        #expect(p[65, 90][3] == 255 && p[55, 90][3] == 0)
        // The strokes stay on the picture when it is turned
        let t = Pixels(decode(try make(d, Self.cut(), place { $0.turn = 1 }, strokes: [add, gone])))
        #expect(t[900 - 1 - 90, 180][3] == 255 && t[900 - 1 - 558, 600][3] == 0)
    }

    @Test func withoutASubjectNothingIsExported() throws {
        let d = Drawings.file(Drawings.plain(400, 300, Tint(0x777777)), .png)
        #expect { try make(d, Self.cut()) } throws: { Trouble.text($0).contains("No subject") }
        let p = Pixels(decode(try make(d, Self.cut(), strokes: [Stroke(keeps: true, radius: 0.1, points: [0.5, 0.5])])))
        #expect(p[200, 150][3] == 255 && p[20, 20][3] == 0, "paint alone is enough")
    }

    @Test func aClearMarginIsPartOfTheResult() throws {
        let p = Pixels(decode(try make(Drawings.file(Drawings.scene(.mug), .png), steps { $0.cut.isOn = true; $0.size = .init(box: 500, 700, .margin) })))
        #expect(p.width == 500 && p.height == 700 && p[250, 10][3] == 0 && p[230, 380][3] == 255)
    }

    @Test func pullingInAndSoftening() throws {
        let m = Mask(width: 400, height: 400, values: (0..<160_000).map { ($0 % 400) >= 200 ? 255 : 0 }, hasSubject: true)
        let i = Renderer.Ingredients(picture: CIImage(cgImage: Drawings.plain(400, 400, .white)), mask: m), plan = try Plan(Dots(400, 400), Place(), .init())
        func row(_ body: (inout Steps.Cut) -> Void) -> [Int] {
            let p = Pixels(Renderer.context.createCGImage(Renderer.draw(i, Self.cut(body), plan), from: CGRect(x: 0, y: 0, width: 400, height: 400), format: .RGBA8, colorSpace: Colours.sRGB.space)!)
            return (0..<400).map { p[$0, 200][3] }
        }
        func edge(_ r: [Int]) -> Int { r.firstIndex { $0 > 127 }! }
        #expect(edge(row { _ in }) == 200)
        #expect((201...203).contains(edge(row { $0.pull = 1 })), "0.5% of 400 is 2")
        let soft = row { $0.soft = 1 }
        #expect(abs(edge(soft) - 200) <= 1 && soft.filter { (10...245).contains($0) }.count >= 8 && soft[399] == 255 && soft[0] == 0)
    }

    @Test func theWindowShowsWhatIsExported() throws {
        let d = Drawings.file(Drawings.scene(.bottle, width: 2400, height: 1800), .png), info = try PictureFile.inspect(d)
        let s = steps { $0.cut.isOn = true; $0.cut.ground = .colour; $0.cut.colour = Tint(0x2244AA); $0.tone.contrast = 0.3; $0.tone.warmth = 0.3; $0.size = .init(box: 1200, 1200, .margin); $0.frame.width = 0.2; $0.frame.round = 0.3; $0.mark.kind = .text; $0.mark.text = "Shop" }
        let pl = place { $0.turn = 1; $0.tilt = 4; $0.crop = Part(x: 0.1, y: 0.05, width: 0.8, height: 0.9) }
        let url = URL(fileURLWithPath: "/"), job = Job(id: "", file: url, stamp: Disk.stamp(url)!, info: info, steps: s, place: pl, strokes: [])
        let small = Pixels(try maker.preview(job, d, side: 300, found: nil)), big = decode(try maker.make(job, d, output(.png)))
        let c = CGContext(data: nil, width: 300, height: 300, bitsPerComponent: 8, bytesPerRow: 0, space: Colours.sRGB.space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        c.interpolationQuality = .high
        c.draw(big, in: CGRect(x: 0, y: 0, width: 300, height: 300))
        let same = Pixels(c.makeImage()!)
        let off = zip(small.v, same.v).reduce(0) { $0 + abs(Int($1.0) - Int($1.1)) }
        #expect(small.width == 300 && Double(off) / Double(small.v.count) < 1.5, "\(Double(off) / Double(small.v.count)) of 255 apart")
    }
}
