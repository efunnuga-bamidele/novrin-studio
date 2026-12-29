import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import StudioCore

@Suite struct FileTests {
    @Test func photoDataStaysOut() throws {
        for type in [UTType.jpeg, .png, .tiff, .heic] {
            let d = Drawings.file(Drawings.quarters(64, 48), type, orientation: 6, withSecrets: true)
            #expect(d.range(of: Data("SECRETCAM".utf8)) != nil, "the test picture has them")
            for f in Format.allCases {
                let r = try make(d, Steps(), Place(), output(f)), p = properties(r)
                #expect(Drawings.secrets.allSatisfy { r.range(of: Data($0.utf8)) == nil }, "\(type.identifier) to \(f)")
                #expect(p[kCGImagePropertyGPSDictionary] == nil)
                #expect(((p[kCGImagePropertyExifDictionary] as? [CFString: Any]) ?? [:]).keys.allSatisfy { [kCGImagePropertyExifPixelXDimension, kCGImagePropertyExifPixelYDimension, kCGImagePropertyExifColorSpace, kCGImagePropertyExifVersion, kCGImagePropertyExifComponentsConfiguration, kCGImagePropertyExifFlashPixVersion, kCGImagePropertyExifSceneCaptureType].contains($0) }, "\(p)")
            }
        }
    }
    @Test func photoDataWhenAskedForWithoutNames() throws {
        let d = Drawings.file(Drawings.quarters(64, 48), .jpeg, orientation: 6, withSecrets: true)
        var o = output(.jpeg)
        o.withCamera = true
        var r = try make(d, Steps(), Place(), o), p = properties(r)
        #expect((p[kCGImagePropertyTIFFDictionary] as? [CFString: Any])?[kCGImagePropertyTIFFModel] as? String == "SECRETCAM 9")
        #expect((p[kCGImagePropertyExifDictionary] as? [CFString: Any])?[kCGImagePropertyExifDateTimeOriginal] as? String == "2026:03:14 15:09:26")
        #expect(p[kCGImagePropertyGPSDictionary] == nil && (p[kCGImagePropertyOrientation] as? Int ?? 1) == 1)
        #expect(["SERIAL-778899", "Owner Invented", "Private comment"].allSatisfy { r.range(of: Data($0.utf8)) == nil })
        o.withCamera = false
        o.withPlace = true
        r = try make(d, Steps(), Place(), o)
        p = properties(r)
        #expect(abs(((p[kCGImagePropertyGPSDictionary] as? [CFString: Any])?[kCGImagePropertyGPSLatitude] as? Double ?? 0) - 12.345678) < 0.001)
        #expect(Drawings.secrets.allSatisfy { r.range(of: Data($0.utf8)) == nil })
    }
    @Test func aForeignProfileDoesNotGetOut() throws {
        // A profile with somebody's name in it, as screenshots have
        var icc = Colours.p3.space.copyICCData()! as Data
        let from = Data("Display P3".unicodeScalars.flatMap { [UInt8(0), UInt8($0.value)] }), to = Data("Eva Secret".unicodeScalars.flatMap { [UInt8(0), UInt8($0.value)] })
        while let r = icc.range(of: from) { icc.replaceSubrange(r, with: to) }
        let space = try #require(CGColorSpace(iccData: icc as CFData))
        let d = Drawings.file(Drawings.quarters(32, 32, space), .tiff)
        #expect(d.range(of: to) != nil)
        for f in Format.allCases { #expect(try make(d, Steps(), Place(), output(f)).range(of: to) == nil) }
        #expect(try PictureFile.inspect(d).colours == .p3)
    }

    @Test func brokenAndStrangeFilesAreRefused() throws {
        let good = Drawings.file(Drawings.scene(.mug, width: 600, height: 450), .jpeg)
        for d in [Data(), Data("Not a picture at all".utf8), Data([0xFF, 0xD8, 0xFF]), Data("%PDF-1.4".utf8), Data("<svg xmlns='http://www.w3.org/2000/svg'/>".utf8), Drawings.file(Drawings.plain(9, 9, .black), .gif)] { #expect(throws: Trouble.self) { try PictureFile.inspect(d) } }
        for type in [UTType.jpeg, .png, .heic, .tiff] {
            let d = Drawings.file(Drawings.scene(.mug, width: 600, height: 450), type)
            #expect(throws: Trouble.self, "half a \(type.identifier)") { try make(d.prefix(d.count / 2)) }
        }
        // A PNG that says it is huge must not be unpacked
        var huge = Drawings.file(Drawings.plain(9, 9, .black), .png)
        huge.replaceSubrange(16..<24, with: [0, 0, 0xFF, 0, 0, 0, 0xFF, 0])
        #expect(throws: Trouble.self) { try PictureFile.inspect(huge) }
        // Rubbish in the middle of the dots of a PNG
        var bad = Drawings.file(Drawings.scene(.mug, width: 600, height: 450), .png)
        let at = bad.count / 2
        bad.replaceSubrange(at..<at + 2000, with: Data(repeating: 0xAA, count: 2000))
        #expect(throws: Trouble.self) { try make(bad) }
        #expect(throws: Trouble.self) { try make(good, steps { $0.size = .init(box: 30_000, 30_000, .fill) }) }
    }
    /// macOS reads WebP but cannot write it: the smallest one there is, one dot.
    @Test func webPIsRead() throws {
        let d = try #require(Data(base64Encoded: "UklGRiQAAABXRUJQVlA4IBgAAAAwAQCdASoBAAEAAwA0JaQAA3AA/vuUAAA="))
        #expect(try PictureFile.inspect(d).kind == "webp")
        let r = decode(try make(d, size(10, 10, .fill)))
        #expect(r.width == 10 && r.height == 10)
        #expect(throws: Trouble.self) { try make(d.prefix(30)) }
    }
    @Test func aPipeOrAFolderDoesNotHoldUp() throws {
        let f = Folder(), pipe = f.url.appendingPathComponent("pipe.jpg")
        mkfifo(pipe.path, 0o600)
        #expect(throws: Trouble.self) { try PictureFile.read(pipe) }
        #expect(throws: Trouble.self) { try PictureFile.read(f.url) }
        #expect(throws: Trouble.missing) { try PictureFile.read(f.url.appendingPathComponent("no.jpg")) }
    }
    @Test func filesComeInTheOrderOfTheFinder() {
        let f = Folder()
        for n in ["Picture 10.jpg", "Picture 2.JPG", "note.txt", ".hidden.png", "a.webp"] { f.put(Data(), n) }
        #expect(Gather.files([f.url]).map(\.lastPathComponent) == ["a.webp", "Picture 2.JPG", "Picture 10.jpg"])
    }

    @Test func names() {
        let day = Date(timeIntervalSince1970: 1_773_500_000)
        #expect(Names.all("{name} {number}", [("Cat", nil), ("Dog", nil)]) == ["Cat 01", "Dog 02"])
        #expect(Names.all("{date} {width}x{height}", [("a", Dots(3, 4))], date: day)[0].hasSuffix(" 3x4"))
        #expect(Names.all("{name}", [("IMG", nil), ("img", nil), ("IMG 2", nil), ("Img", nil)]) == ["IMG", "img 2", "IMG 2 2", "Img 3"])
        #expect(Names.all("{name}", [("{number}", nil)]) == ["{number}"])
        #expect(Names.all("../../{name}", [("a/b:c", nil)]) == ["-..-a-b-c"])
        #expect(Names.all("", [("a", nil), ("b", nil)]) == ["Picture", "Picture 2"])
        #expect(Names.all("{name}", [("a\u{202E}gpj.exe\n", nil)])[0].unicodeScalars.allSatisfy { $0.value != 0x202E && $0.value != 10 })
        #expect(Names.all("{name}", [(String(repeating: "ü🎈", count: 200), nil)])[0].utf8.count <= 200)
        #expect(Set(Names.all("same", Array(repeating: ("x", nil), count: 500)).map(Names.key)).count == 500)
    }

    @Test func recipesAreKeptAndCheckedWhenRead() throws {
        let f = Folder(), l = Library(folder: f.url)
        guard case .none = try l.recipes() else { Issue.record("empty"); return }
        var s = steps { $0.cut.isOn = true; $0.cut.ground = .colour; $0.cut.colour = Tint(0x12AB34); $0.size = ReadySize.all.first.map { .init(box: $0.width, $0.height, .margin) }!; $0.mark.kind = .text; $0.mark.text = "© Öä" }
        s.tone.light = 0.25
        let all = [Recipe(name: "Shop", steps: s), Recipe(name: "Turned", steps: Steps(), place: place { $0.turn = 3; $0.crop = Part(x: 0.1, y: 0.2, width: 0.3, height: 0.4) })]
        try l.save(all)
        guard case .value(let back) = try l.recipes() else { Issue.record("not read"); return }
        #expect(back == all)
        let file = f.url.appendingPathComponent("recipes.json")
        #expect(try FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] as? Int == 0o600)
        // Out of range, paths out of the folder, and fields that are missing
        f.put(Data(#"{"format":"novrin-studio-recipes","version":1,"recipes":[{"id":"a","name":"x","steps":{"tone":{"light":99},"size":{"times":900,"width":-5},"cut":{"ground":"picture","picture":"../../../etc/passwd"},"mark":{"place":77}}},{"id":"a","name":"y"}]}"#.utf8), "recipes.json")
        guard case .value(let odd) = try l.recipes() else { Issue.record("not read"); return }
        #expect(odd[0].steps.tone.light == 1 && odd[0].steps.size.times == 4 && odd[0].steps.size.width == 1 && odd[0].steps.cut.picture == nil && odd[0].steps.mark.place == 8 && odd[1].steps == Steps() && odd[0].id != odd[1].id)
        let newer = Data(#"{"format":"novrin-studio-recipes","version":2,"recipes":7}"#.utf8)
        f.put(newer, "recipes.json")
        guard case .newer = try l.recipes() else { Issue.record("newer"); return }
        #expect(try Data(contentsOf: file) == newer)
        f.put(Data("{broken".utf8), "recipes.json")
        guard case .damaged(let aside) = try l.recipes() else { Issue.record("damaged"); return }
        #expect(try Data(contentsOf: aside) == Data("{broken".utf8) && !FileManager.default.fileExists(atPath: file.path))
    }

    @Test func undoTakesEverythingBack() throws {
        let f = Folder(), files = (0..<4).map { f.put(Drawings.file(Drawings.plain(20 + $0, 20, .black), .png), "\($0).png") }
        var e = Editor()
        e.add(try files.map { try Picture.open($0) })
        let ids = e.desk.pictures.map(\.id), start = e.desk
        #expect(e.current == ids[0] && e.picked == [ids[0]])
        for n in 1...20 { e.edit("Light", key: "light") { $0.steps.tone.light = Double(n) / 20 } }
        #expect(e.undos.count == 2, "pulling a slider is one step")
        e.pause()
        e.edit("Light", key: "light") { $0.steps.tone.light = 0.1 }
        #expect(e.undos.count == 3 && e.desk.pictures[1] == start.pictures[1])
        e.useForAll()
        #expect(e.desk.pictures.allSatisfy { $0.steps.tone.light == 0.1 })
        e.pick([ids[1], ids[2]])
        e.edit("Turn") { $0.place.turn = 1 }
        #expect(e.desk.pictures.map(\.place.turn) == [0, 1, 1, 0])
        #expect(e.keep(" Dark ", withPlace: false) && e.desk.recipes[0].name == "Dark" && e.desk.recipes[0].place == nil)
        #expect(e.keep("dark", withPlace: true) && e.desk.recipes.count == 1 && e.desk.recipes[0].place?.turn == 1)
        let full = e.desk
        e.remove()
        #expect(e.desk.pictures.map(\.id) == [ids[0], ids[3]] && e.current == ids[3])
        e.deleteRecipe(e.desk.recipes[0].id)
        e.undo(); e.undo()
        #expect(e.desk == full)
        while !e.undos.isEmpty { e.undo() }
        #expect(e.desk == Desk() && e.current == nil)
        while !e.redos.isEmpty { e.redo() }
        #expect(e.desk.pictures.count == 2 && e.desk.recipes.isEmpty)
        // A recipe leaves the place and the strokes of each picture alone, unless it has a place
        e.edit("Paint") { $0.strokes = [Stroke(keeps: true, radius: 0.1, points: [0, 0])]; $0.place.turn = 2 }
        e.use(Recipe(name: "a", steps: steps { $0.tone.sharp = 1 }))
        #expect(e.picture?.strokes.count == 1 && e.picture?.place.turn == 2 && e.picture?.steps.tone.sharp == 1)
    }
    @Test func openPicturesComeBackAfterACrash() throws {
        let f = Folder(), l = Library(folder: f.sub("app")), url = f.put(Drawings.file(Drawings.plain(20, 20, .black), .png), "a.png")
        var a = try Picture.open(url)
        a.steps.tone.light = 0.5
        a.strokes = [Stroke(keeps: false, radius: 0.1, points: [0.1, 0.2, 0.3, 0.4])]
        let b = try l.keep(Drawings.file(Drawings.plain(30, 30, .white), .png), title: "Pasted 1")
        try l.save(open: [a, b])
        l.tidy(keeping: [a, b])
        guard case .value(let back) = try l.open() else { Issue.record("not read"); return }
        #expect(back == [a, b] && FileManager.default.fileExists(atPath: b.file.path))
        try l.forgetOpen()
        guard case .none = try l.open() else { Issue.record("still there"); return }
        #expect(!FileManager.default.fileExists(atPath: b.file.path) && FileManager.default.fileExists(atPath: url.path))
    }
    @Test func picturesOnADiskThatIsNotThereAreKept() async throws {
        let f = Folder(), l = Library(folder: f.sub("app")), url = f.put(Drawings.file(Drawings.plain(20, 20, .black), .png), "a.png"), away = f.url.appendingPathComponent("away.png")
        var a = try Picture.open(url)
        a.steps.tone.light = 0.5
        let b = try l.keep(Drawings.file(Drawings.plain(30, 30, .white), .png), title: "Pasted 1")
        try FileManager.default.moveItem(at: url, to: away)
        var found = await l.look([a, b])
        #expect(found.here == [b] && found.absent == [a])
        // The app ends without a question; next time the disk is there again
        try l.forgetOpen(but: found.absent)
        guard case .value(let kept) = try l.open() else { Issue.record("forgotten"); return }
        try FileManager.default.moveItem(at: away, to: url)
        found = await l.look(kept)
        #expect(found.here == [a] && found.absent.isEmpty)
        // A server gave the same file another number
        let copy = f.url.appendingPathComponent("copy.png")
        try FileManager.default.copyItem(at: url, to: copy)
        try FileManager.default.removeItem(at: url)
        try FileManager.default.moveItem(at: copy, to: url)
        found = await l.look([a])
        #expect(found.here.first?.steps == a.steps && found.here.first?.id == a.id && found.here.first?.stamp == Disk.stamp(url) && a.stamp != Disk.stamp(url))
        // And another picture under the name is another picture
        try Drawings.file(Drawings.plain(21, 20, .black), .png).write(to: url)
        #expect(await l.look([a]).absent == [a])
    }
    @Test func aDiskThatFallsSilentLosesOnlyWhatItDidNotSay() async throws {
        let f = Folder(), l = Library(folder: f.sub("app")), one = try Picture.open(f.put(Drawings.file(Drawings.plain(20, 20, .black), .png), "a.png"))
        let all = (0..<12).map { Picture(file: URL(fileURLWithPath: ($0 < 8 ? "/Volumes/Slow/" : "/Volumes/Good/") + "\($0).png"), stamp: one.stamp, info: one.info) }
        let start = Date()
        // Each answer takes long, all together longer than the limit; the seventh never comes
        let r = await l.look(all, within: 1.5) { u in
            if u.path.contains("Slow") { Thread.sleep(forTimeInterval: u.lastPathComponent == "6.png" ? 30 : 0.3) }
            return one.stamp
        }
        #expect(r.here.map(\.id) == (all[0..<6] + all[8...]).map(\.id) && r.absent.map(\.id) == all[6..<8].map(\.id))
        #expect(Date().timeIntervalSince(start) < 15)
    }
    /// macOS numbers a disk anew each time it is connected.
    @Test func aStampDoesNotKnowTheDisk() throws {
        var s = stat()
        #expect(stat("/", &s) == 0)
        let one = Stamp(s)
        s.st_dev += 2
        #expect(Stamp(s) == one)
    }
    @Test func nothingOfADamagedListIsThrownAway() throws {
        let f = Folder(), l = Library(folder: f.sub("app"))
        let b = try l.keep(Drawings.file(Drawings.plain(30, 30, .white), .png), title: "Pasted 1"), name = try l.assets.add(b.file), asset = l.assets.folder.appendingPathComponent(name)
        try l.save(open: [b])
        try Data("{".utf8).write(to: l.folder.appendingPathComponent("open.json"))
        guard case .damaged = try l.open() else { Issue.record("not seen"); return }
        // The next start finds a clean folder
        guard case .none = try l.open() else { Issue.record("still there"); return }
        l.tidy(keeping: [])
        l.tidy(assets: [])
        #expect(FileManager.default.fileExists(atPath: b.file.path) && FileManager.default.fileExists(atPath: asset.path))
    }
    @Test func manyEqualNamesAreQuick() {
        let start = Date(), all = Names.all("Shop", (0..<2000).map { _ in ("a", nil) })
        #expect(Set(all).count == 2000 && all[1999] == "Shop 2000" && Date().timeIntervalSince(start) < 0.3)
    }
}
