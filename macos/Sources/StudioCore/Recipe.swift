import Foundation

/// A colour in sRGB, written as `RRGGBB`.
public struct Tint: Codable, Hashable, Sendable {
    public var red, green, blue: Double
    public init(_ hex: UInt32) { red = Double(hex >> 16 & 0xFF) / 255; green = Double(hex >> 8 & 0xFF) / 255; blue = Double(hex & 0xFF) / 255 }
    public init(red: Double, green: Double, blue: Double) {
        func fit(_ x: Double) -> Double { x.isFinite ? (min(1, max(0, x)) * 255).rounded() / 255 : 0 }
        self.red = fit(red); self.green = fit(green); self.blue = fit(blue)
    }
    public static let white = Tint(0xFFFFFF), black = Tint(0)
    public var hex: String { String(format: "%02X%02X%02X", Int((red * 255).rounded()), Int((green * 255).rounded()), Int((blue * 255).rounded())) }
    public init(from d: any Decoder) throws {
        let s = try d.singleValueContainer().decode(String.self)
        guard s.utf8.count == 6, let n = UInt32(s, radix: 16) else { throw DecodingError.dataCorrupted(.init(codingPath: d.codingPath, debugDescription: "Not a colour: \(s.prefix(20))")) }
        self.init(n)
    }
    public func encode(to e: any Encoder) throws { var c = e.singleValueContainer(); try c.encode(hex) }
}

/// Everything that can be done to a picture, except brush strokes and its place. The order of the steps is fixed; see the design.
public struct Steps: Equatable, Hashable, Sendable {
    public struct Cut: Equatable, Hashable, Sendable {
        public enum Ground: String, Codable, CaseIterable, Sendable { case clear, colour, blur, picture }
        public var isOn = false
        public var soft = 0.1, pull = 0.1
        public var ground = Ground.clear
        public var colour = Tint.white
        public var blur = 0.4
        /// The name of a picture in the app's folder.
        public var picture: String?
        public init() {}
    }
    public struct Tone: Equatable, Hashable, Sendable {
        /// −1 to 1, except `noise` and `sharp`: 0 to 1.
        public var light = 0.0, contrast = 0.0, colour = 0.0, warmth = 0.0, noise = 0.0, sharp = 0.0
        public init() {}
    }
    public struct Size: Equatable, Hashable, Sendable {
        public enum Kind: String, Codable, CaseIterable, Sendable { case own, times, side, box }
        /// Whole picture inside, filled and cut off, or whole with a margin.
        public enum How: String, Codable, CaseIterable, Sendable { case inside, fill, margin }
        public var kind = Kind.own
        public var times = 2
        public var side = 2048
        public var width = 1080, height = 1080
        public var how = How.fill
        public var margin = Tint.white
        public var dpi = 72
        public init() {}
        public init(box w: Int, _ h: Int, _ how: How, dpi: Int = 72) { kind = .box; width = w; height = h; self.how = how; self.dpi = dpi }
    }
    public struct Frame: Equatable, Hashable, Sendable {
        /// 0 to 1: up to half of the short side, and up to a fifth of it.
        public var round = 0.0, width = 0.0
        public var colour = Tint.white
        public init() {}
    }
    public struct Mark: Equatable, Hashable, Sendable {
        public enum Kind: String, Codable, CaseIterable, Sendable { case none, text, picture }
        public enum Font: String, Codable, CaseIterable, Sendable { case plain, serif, round, mono }
        public var kind = Kind.none
        public var text = ""
        public var font = Font.plain
        public var colour = Tint.white
        public var picture: String?
        /// Its width as a part of the result's.
        public var size = 0.3
        public var strength = 0.6
        /// 0 to 8, row by row from the upper left.
        public var place = 8
        /// Degrees, up to the right.
        public var tilt = 0.0
        public init() {}
    }
    public var cut = Cut(), tone = Tone(), size = Size(), frame = Frame(), mark = Mark()
    public init() {}

    /// The pictures it needs from the app's folder.
    public var assets: [String] { [cut.isOn && cut.ground == .picture ? cut.picture : nil, mark.kind == .picture ? mark.picture : nil].compactMap { $0 } }
}

/// Where the picture is looked at from.
public struct Place: Equatable, Hashable, Sendable {
    /// Quarters clockwise.
    public var turn = 0
    /// Left and right swapped, after turning.
    public var isMirrored = false
    /// Degrees clockwise, −45 to 45.
    public var tilt = 0.0
    /// Parts of the straightened frame, y going down.
    public var crop = Part.whole
    public init() {}
}

public struct Part: Equatable, Hashable, Sendable {
    public var x, y, width, height: Double
    public init(x: Double, y: Double, width: Double, height: Double) { self.x = x; self.y = y; self.width = width; self.height = height }
    public static let whole = Part(x: 0, y: 0, width: 1, height: 1)
    /// Inside 0 to 1, and never nothing.
    public var proper: Part {
        guard [x, y, width, height].allSatisfy(\.isFinite) else { return .whole }
        let w = min(1, max(0.01, width)), h = min(1, max(0.01, height))
        return Part(x: min(1 - w, max(0, x)), y: min(1 - h, max(0, y)), width: w, height: h)
    }
}

public extension Part {
    /// One side or corner pulled by a part of the frame. `across` and `down` name it: −1 left or top, 1 right or bottom, 0 neither; both 0 moves the whole.
    /// `shape`: width by height, both as parts of the frame, that is kept.
    func pulled(_ across: Int, _ down: Int, by dx: Double, _ dy: Double, shape: Double? = nil) -> Part {
        guard dx.isFinite, dy.isFinite else { return self }
        let least = 0.02
        if across == 0, down == 0 { return Part(x: min(1 - width, max(0, x + dx)), y: min(1 - height, max(0, y + dy)), width: width, height: height) }
        var l = x, t = y, r = x + width, b = y + height
        if across < 0 { l = min(r - least, max(0, l + dx)) } else if across > 0 { r = max(l + least, min(1, r + dx)) }
        if down < 0 { t = min(b - least, max(0, t + dy)) } else if down > 0 { b = max(t + least, min(1, b + dy)) }
        guard let shape, shape.isFinite, shape > 0 else { return Part(x: l, y: t, width: r - l, height: b - t).proper }
        // The side across stays where it is; without one, the middle does
        var w = across == 0 ? (b - t) * shape : r - l, h = across == 0 ? b - t : (r - l) / shape
        let mx = x + width / 2, my = y + height / 2
        let roomX = across < 0 ? x + width : across > 0 ? 1 - x : 2 * min(mx, 1 - mx), roomY = down < 0 ? y + height : down > 0 ? 1 - y : 2 * min(my, 1 - my)
        let k = min(1, roomX / w, roomY / h)
        w *= k; h *= k
        return Part(x: across < 0 ? x + width - w : across > 0 ? x : mx - w / 2, y: down < 0 ? y + height - h : down > 0 ? y : my - h / 2, width: w, height: h).proper
    }
    /// The largest of this shape inside it, in its middle.
    func shaped(_ shape: Double) -> Part {
        guard shape.isFinite, shape > 0 else { return self }
        let w = min(width, height * shape), h = w / shape
        return Part(x: x + (width - w) / 2, y: y + (height - h) / 2, width: w, height: h).proper
    }
}

/// One line of the brush.
public struct Stroke: Codable, Equatable, Hashable, Sendable {
    /// True keeps what is under it, false takes it away.
    public var keeps: Bool
    /// Half its width, as a part of the picture's long side.
    public var radius: Double
    /// x and y in turn, 0 to 1 of the upright picture, y going down.
    public var points: [Float]
    public init(keeps: Bool, radius: Double, points: [Float]) { self.keeps = keeps; self.radius = radius; self.points = points }
    var isProper: Bool { radius.isFinite && radius > 0 && radius <= 0.5 && points.count >= 2 && points.count % 2 == 0 && points.count <= Limits.strokePoints * 2 && points.allSatisfy { $0.isFinite && abs($0) <= 4 } }
}

public struct Recipe: Equatable, Identifiable, Sendable {
    public var id: String
    public var name: String
    public var steps: Steps
    /// Nil: every picture keeps its own.
    public var place: Place?
    public init(id: String = UUID().uuidString, name: String, steps: Steps, place: Place? = nil) { self.id = id; self.name = name; self.steps = steps; self.place = place }
}

// MARK: Files. A missing field gets its standard, every number is brought into its range.

private extension KeyedDecodingContainer {
    func number(_ k: Key, _ standard: Double, _ range: ClosedRange<Double>) throws -> Double {
        let x = try decodeIfPresent(Double.self, forKey: k) ?? standard
        return x.isFinite ? min(range.upperBound, max(range.lowerBound, x)) : standard
    }
    func whole(_ k: Key, _ standard: Int, _ range: ClosedRange<Int>) throws -> Int { min(range.upperBound, max(range.lowerBound, try decodeIfPresent(Int.self, forKey: k) ?? standard)) }
    func value<T: Decodable>(_ k: Key, _ standard: T) throws -> T { try decodeIfPresent(T.self, forKey: k) ?? standard }
    /// Only names that the app itself gives, so that no path leads out of its folder.
    func asset(_ k: Key) throws -> String? { try decodeIfPresent(String.self, forKey: k).flatMap { Assets.isName($0) ? $0 : nil } }
}
extension Steps.Cut: Codable {
    enum CodingKeys: String, CodingKey { case isOn, soft, pull, ground, colour, blur, picture }
    public init(from d: any Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self), s = Self()
        isOn = try c.value(.isOn, false); soft = try c.number(.soft, s.soft, 0...1); pull = try c.number(.pull, s.pull, 0...1)
        ground = try c.value(.ground, s.ground); colour = try c.value(.colour, s.colour); blur = try c.number(.blur, s.blur, 0...1); picture = try c.asset(.picture)
    }
}
extension Steps.Tone: Codable {
    enum CodingKeys: String, CodingKey { case light, contrast, colour, warmth, noise, sharp }
    public init(from d: any Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        light = try c.number(.light, 0, -1...1); contrast = try c.number(.contrast, 0, -1...1); colour = try c.number(.colour, 0, -1...1)
        warmth = try c.number(.warmth, 0, -1...1); noise = try c.number(.noise, 0, 0...1); sharp = try c.number(.sharp, 0, 0...1)
    }
}
extension Steps.Size: Codable {
    enum CodingKeys: String, CodingKey { case kind, times, side, width, height, how, margin, dpi }
    public init(from d: any Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self), s = Self()
        kind = try c.value(.kind, s.kind); times = try c.whole(.times, s.times, 2...4); side = try c.whole(.side, s.side, 1...Limits.side)
        width = try c.whole(.width, s.width, 1...Limits.side); height = try c.whole(.height, s.height, 1...Limits.side)
        how = try c.value(.how, s.how); margin = try c.value(.margin, s.margin); dpi = try c.whole(.dpi, s.dpi, 36...1200)
    }
}
extension Steps.Frame: Codable {
    enum CodingKeys: String, CodingKey { case round, width, colour }
    public init(from d: any Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        round = try c.number(.round, 0, 0...1); width = try c.number(.width, 0, 0...1); colour = try c.value(.colour, .white)
    }
}
extension Steps.Mark: Codable {
    enum CodingKeys: String, CodingKey { case kind, text, font, colour, picture, size, strength, place, tilt }
    public init(from d: any Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self), s = Self()
        kind = try c.value(.kind, s.kind); text = String(try c.value(.text, "").prefix(Limits.text)); font = try c.value(.font, s.font); colour = try c.value(.colour, s.colour)
        picture = try c.asset(.picture); size = try c.number(.size, s.size, 0.02...1); strength = try c.number(.strength, s.strength, 0...1)
        place = try c.whole(.place, s.place, 0...8); tilt = try c.number(.tilt, 0, -90...90)
    }
}
extension Steps: Codable {
    enum CodingKeys: String, CodingKey { case cut, tone, size, frame, mark }
    public init(from d: any Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        cut = try c.value(.cut, .init()); tone = try c.value(.tone, .init()); size = try c.value(.size, .init()); frame = try c.value(.frame, .init()); mark = try c.value(.mark, .init())
    }
}
extension Part: Codable {}
extension Place: Codable {
    enum CodingKeys: String, CodingKey { case turn, isMirrored, tilt, crop }
    public init(from d: any Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        turn = try c.whole(.turn, 0, 0...3); isMirrored = try c.value(.isMirrored, false); tilt = try c.number(.tilt, 0, -45...45); crop = try c.value(.crop, Part.whole).proper
    }
}
extension Recipe: Codable {
    enum CodingKeys: String, CodingKey { case id, name, steps, place }
    public init(from d: any Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id); name = String(try c.decode(String.self, forKey: .name).prefix(100)); steps = try c.value(.steps, .init()); place = try c.decodeIfPresent(Place.self, forKey: .place)
    }
}
