import AppKit
import StudioCore

/// The picture in the middle, with zoom, small squares where it is clear, and the brush.
@MainActor final class SheetView: NSScrollView {
    private let sheet = Sheet()
    /// The size of the result in dots: for its real size on the screen.
    private var dots = CGSize.zero, isActual = false, id = ""
    var image: CGImage? { sheet.image }
    /// The brush: half its width as a part of the long side, and where its line goes.
    var brush: (keeps: Bool, radius: Double, done: ([Float]) -> Void)? {
        didSet { sheet.brush = brush; if brush == nil { sheet.leave() } }
    }

    init() {
        super.init(frame: .zero)
        contentView = Middle()
        documentView = sheet
        drawsBackground = false
        hasVerticalScroller = true
        hasHorizontalScroller = true
        scrollerStyle = .overlay
        autohidesScrollers = true
        allowsMagnification = true
        minMagnification = 1
        maxMagnification = 12
        setAccessibilityLabel("The picture")
    }
    required init?(coder: NSCoder) { fatalError("not used") }

    func show(_ image: CGImage?, id: String, dots: CGSize, isActual: Bool) {
        if id != self.id || isActual != self.isActual { magnification = 1 }
        // A line that is just being painted belongs to the picture before
        if id != self.id { sheet.leave() }
        self.id = id
        self.dots = dots
        self.isActual = isActual
        if sheet.image !== image { sheet.image = image }
        place()
    }
    override func layout() { super.layout(); place() }
    private func place() {
        guard sheet.image != nil, dots.width > 0, dots.height > 0, frame.width > 60, frame.height > 60 else { if sheet.frame.size != .zero { sheet.setFrameSize(.zero) }; return }
        // A small picture is not blown up beyond four times: every dot can be seen then
        let real = 1 / (window?.backingScaleFactor ?? 2), k = isActual ? real : min((frame.width - 36) / dots.width, (frame.height - 36) / dots.height, 4 * real)
        let size = NSSize(width: max(1, dots.width * k), height: max(1, dots.height * k))
        if sheet.frame.size != size {
            let was = sheet.frame.size, seen = contentView.bounds
            sheet.setFrameSize(size)
            // What was in the middle stays there
            if was.width > 1, was.height > 1 { contentView.scroll(to: NSPoint(x: seen.midX / was.width * size.width - seen.width / 2, y: seen.midY / was.height * size.height - seen.height / 2)); reflectScrolledClipView(contentView) }
        }
    }

    final class Sheet: NSView {
        var image: CGImage? { didSet { needsDisplay = true } }
        var brush: (keeps: Bool, radius: Double, done: ([Float]) -> Void)? { didSet { if (oldValue == nil) != (brush == nil) { updateTrackingAreas(); needsDisplay = true } } }
        private var line: [CGPoint] = [], mouse: CGPoint?
        /// Plain squares: a pattern colour is painted dot by dot and takes half a second for a large window.
        private func squares(_ r: NSRect) {
            NSColor(white: 0.93, alpha: 1).setFill()
            r.fill()
            NSColor(white: 0.78, alpha: 1).setFill()
            var all: [NSRect] = []
            for y in Int(r.minY / 8)...max(Int(r.minY / 8), Int(r.maxY / 8)) {
                for x in Int(r.minX / 8)...max(Int(r.minX / 8), Int(r.maxX / 8)) where (x + y) % 2 == 0 { all.append(NSRect(x: x * 8, y: y * 8, width: 8, height: 8).intersection(r)) }
            }
            all.fill()
        }
        override var isFlipped: Bool { true }
        override var acceptsFirstResponder: Bool { true }
        override func acceptsFirstMouse(for e: NSEvent?) -> Bool { false }

        private var width: Double { (brush?.radius ?? 0) * 2 * max(bounds.width, bounds.height) }
        override func draw(_ dirty: NSRect) {
            guard let image, let c = NSGraphicsContext.current?.cgContext else { return }
            squares(bounds.intersection(dirty))
            c.saveGState()
            c.interpolationQuality = .high
            c.translateBy(x: 0, y: bounds.height)
            c.scaleBy(x: 1, y: -1)
            c.draw(image, in: bounds)
            c.restoreGState()
            guard let brush else { return }
            let colour = brush.keeps ? NSColor(red: 0.35, green: 0.95, blue: 0.55, alpha: 0.5) : NSColor(red: 1, green: 0.3, blue: 0.35, alpha: 0.5)
            if let first = line.first {
                let p = NSBezierPath()
                p.move(to: first)
                line.dropFirst().forEach { p.line(to: $0) }
                if line.count == 1 { p.line(to: first) }
                p.lineWidth = width
                p.lineCapStyle = .round
                p.lineJoinStyle = .round
                colour.setStroke()
                p.stroke()
            }
            if let m = mouse {
                let ring = NSBezierPath(ovalIn: NSRect(x: m.x - width / 2, y: m.y - width / 2, width: width, height: width))
                ring.lineWidth = 3; NSColor.black.withAlphaComponent(0.6).setStroke(); ring.stroke()
                ring.lineWidth = 1.5; NSColor.white.setStroke(); ring.stroke()
            }
        }
        override func updateTrackingAreas() {
            trackingAreas.forEach(removeTrackingArea)
            if brush != nil { addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self)) }
            super.updateTrackingAreas()
        }
        func leave() { line = []; mouse = nil; needsDisplay = true }
        private func at(_ e: NSEvent) -> CGPoint { convert(e.locationInWindow, from: nil) }
        override func mouseMoved(with e: NSEvent) { guard brush != nil else { return }; mouse = at(e); needsDisplay = true }
        override func mouseExited(with e: NSEvent) { mouse = nil; needsDisplay = true }
        override func mouseDown(with e: NSEvent) {
            window?.makeFirstResponder(self)
            guard brush != nil, image != nil else { return super.mouseDown(with: e) }
            line = [at(e)]
            mouse = at(e)
            needsDisplay = true
        }
        override func mouseDragged(with e: NSEvent) {
            guard brush != nil, let last = line.last else { return super.mouseDragged(with: e) }
            let p = at(e)
            mouse = p
            if hypot(p.x - last.x, p.y - last.y) > 0.7 { line.append(p) }
            // A very long line goes on as a new one
            if line.count >= Limits.strokePoints { finish(); line = [p] }
            needsDisplay = true
        }
        override func mouseUp(with e: NSEvent) { guard brush != nil, !line.isEmpty else { return super.mouseUp(with: e) }; finish() }
        private func finish() {
            let w = Double(bounds.width), h = Double(bounds.height), all = line
            line = []
            needsDisplay = true
            guard w > 0, h > 0 else { return }
            // Pulled far outside the window it still is a line in the picture
            brush?.done(all.flatMap { [Float(min(3, max(-3, Double($0.x) / w))), Float(min(3, max(-3, Double($0.y) / h)))] })
        }
    }
    /// Keeps a picture that is smaller than the window in the middle.
    private final class Middle: NSClipView {
        override func constrainBoundsRect(_ proposed: NSRect) -> NSRect {
            var r = super.constrainBoundsRect(proposed)
            guard let d = documentView else { return r }
            if r.width > d.frame.width { r.origin.x = (d.frame.width - r.width) / 2 }
            if r.height > d.frame.height { r.origin.y = (d.frame.height - r.height) / 2 }
            return r
        }
    }
}
