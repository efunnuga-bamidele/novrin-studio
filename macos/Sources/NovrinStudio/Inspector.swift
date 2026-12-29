import NovrinUI
import StudioCore
import SwiftUI

/// The tools at the right: a row of signs, and the chosen tool's settings.
struct Inspector: View {
    @Bindable var model: StudioModel
    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 4) {
                ForEach(StudioModel.Tool.allCases) { t in
                    let on = model.tool == t
                    Button { model.tool = t } label: {
                        VStack(spacing: 4) {
                            Image(systemName: t.symbol).font(.system(size: 16)).frame(height: 20)
                            Text(t.title).font(.system(size: 10, weight: .medium)).lineLimit(1).fixedSize()
                        }
                        .frame(width: 66, height: 52).background(.white.opacity(on ? 0.22 : 0), in: .rect(cornerRadius: 10)).contentShape(Rectangle())
                        .overlay(alignment: .topTrailing) { if isUsed(t) { Circle().fill(Palette.studio.bright).frame(width: 6, height: 6).padding(5) } }
                    }
                    .buttonStyle(.plain).accessibilityLabel(t.title).accessibilityValue(isUsed(t) ? "in use" : "").accessibilityAddTraits(on ? .isSelected : [])
                }
                Spacer(minLength: 0)
            }
            .padding(6)
            Rectangle().fill(Tone.edge).frame(width: 1)
            // A fixed width: a scroll bar must not change the height of what it scrolls
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack {
                            Text(model.tool.title).font(.system(size: 17, weight: .light)).lineLimit(1).fixedSize().accessibilityAddTraits(.isHeader)
                            Spacer(minLength: 0)
                            if model.pictures.count > 1 { Button { Command.stepsForAll.run(model) } label: { Text("Same for All").font(.system(size: 11, weight: .semibold)).padding(.horizontal, 9).frame(height: 24).background(.white.opacity(0.14), in: .rect(cornerRadius: 7)).contentShape(Rectangle()) }.buttonStyle(.plain).help("Gives all steps of this picture to all \(model.pictures.count), except crop, turn and brush (⇧⌘A)") }
                        }
                        .frame(height: 24)
                        if model.editor.picked.count > 1 { note("For the \(model.editor.picked.count) picked pictures") }
                    }
                    if let p = model.picture { panel(p) }
                }
                .frame(width: 208, alignment: .leading).padding(.vertical, 12).padding(.horizontal, 14)
            }
            .frame(width: 236).scrollIndicators(.never)
        }
        .background(.white.opacity(0.07), in: .rect(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Tone.edge))
        .controlSize(.small).font(.system(size: 13))
    }
    private func isUsed(_ t: StudioModel.Tool) -> Bool {
        guard let p = model.picture else { return false }
        return switch t {
        case .background: p.steps.cut.isOn
        case .crop: p.place != Place()
        case .light: p.steps.tone != Steps.Tone()
        case .size: p.steps.size.kind != .own
        case .frame: p.steps.frame.round > 0 || p.steps.frame.width > 0
        case .mark: p.steps.mark.kind != .none
        case .recipes: false
        }
    }
    @ViewBuilder private func panel(_ p: Picture) -> some View {
        switch model.tool {
        case .background: background(p)
        case .crop: crop(p)
        case .light: light(p.steps.tone)
        case .size: size(p)
        case .frame: frame(p.steps.frame)
        case .mark: mark(p.steps.mark)
        case .recipes: RecipesPanel(model: model)
        }
    }

    // MARK: Tools

    @ViewBuilder private func background(_ p: Picture) -> some View {
        let c = p.steps.cut
        Toggle("Take the background away", isOn: set("Cut Out", \.cut.isOn)).toggleStyle(.switch).accessibilityLabel("Take the background away")
        if c.isOn {
            VStack(alignment: .leading, spacing: 6) {
                caption("New background")
                choice([(.clear, "Clear"), (.colour, "Colour"), (.blur, "Blurred"), (.picture, "Picture")], c.ground) { g in
                    if g == .picture, c.picture == nil { choose { n in model.steps("Background") { $0.cut.ground = .picture; $0.cut.picture = n } } } else { model.steps("Background") { $0.cut.ground = g } }
                }
                switch c.ground {
                case .clear: note("PNG, HEIC and TIFF keep it clear. JPEG cannot, and gets white.")
                case .colour: colour("Colour", \.cut.colour)
                case .blur: slider("Blur", \.cut.blur, 0...1)
                case .picture: wide("Choose Another Picture…", "photo") { choose { n in model.steps("Background") { $0.cut.picture = n } } }
                }
            }
            line
            VStack(alignment: .leading, spacing: 8) {
                caption("Edge")
                slider("Soft", \.cut.soft, 0...1)
                slider("Tighter", \.cut.pull, 0...1)
            }
            line
            VStack(alignment: .leading, spacing: 8) {
                Toggle("Correct with the brush", isOn: $model.isPainting).toggleStyle(.switch).accessibilityLabel("Correct with the brush")
                if model.isPainting {
                    choice([(true, "Keep"), (false, "Take Away")], model.brushKeeps) { model.brushKeeps = $0 }
                    HStack {
                        Text("Brush").font(.system(size: 12)).foregroundStyle(Tone.secondary)
                        Slider(value: $model.brushRadius, in: 0.003...0.12) { Text("Brush size") }.labelsHidden()
                    }
                    note("Red is taken away. Pinch to look closer.")
                    if !p.strokes.isEmpty { wide("Remove Brush Marks", "eraser") { model.edit { $0.edit("Remove Brush Marks") { $0.strokes = [] } } } }
                }
            }
            line
            note("Found on this Mac by macOS. Fine hair and glass may need the brush.")
        }
    }
    @ViewBuilder private func crop(_ p: Picture) -> some View {
        HStack(spacing: 6) {
            wide("Left", "rotate.left") { Command.turnLeft.run(model) }
            wide("Right", "rotate.right") { Command.turnRight.run(model) }
            wide("Mirror", "arrow.left.and.right") { Command.mirror.run(model) }
        }
        number("Straighten", value: p.place.tilt, in: -45...45, shown: String(format: "%.1f°", p.place.tilt)) { v in model.place("Straighten", key: "tilt") { $0.tilt = (v * 10).rounded() / 10 } }
        line
        VStack(alignment: .leading, spacing: 6) {
            caption("Shape")
            let own = StudioModel.shape(p)
            let all: [(String, Double?)] = [("Free", nil), ("As it is", own), ("Square", 1), ("4 : 5", 0.8), ("5 : 4", 1.25), ("3 : 4", 0.75), ("4 : 3", 4 / 3.0), ("9 : 16", 9 / 16.0), ("16 : 9", 16 / 9.0)]
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 3), spacing: 6) {
                ForEach(all, id: \.0) { name, r in chip(name, isSame(model.ratio, r)) { model.setRatio(r) } }
            }
        }
        if p.place != Place() { wide("Whole Picture Again", "arrow.counterclockwise") { model.setRatio(nil); model.place("Whole Picture") { $0 = Place() } } }
    }
    private func isSame(_ a: Double?, _ b: Double?) -> Bool { if let a, let b { abs(a - b) < 0.0001 } else { a == nil && b == nil } }
    @ViewBuilder private func light(_ t: Steps.Tone) -> some View {
        slider("Light", \.tone.light, -1...1)
        slider("Contrast", \.tone.contrast, -1...1)
        slider("Colour", \.tone.colour, -1...1)
        slider("Warmth", \.tone.warmth, -1...1)
        line
        slider("Sharper", \.tone.sharp, 0...1)
        slider("Less noise", \.tone.noise, 0...1)
        if t != Steps.Tone() { wide("All Back to 0", "arrow.counterclockwise") { model.steps("Light Back to 0") { $0.tone = .init() } } }
    }
    @ViewBuilder private func size(_ p: Picture) -> some View {
        let s = p.steps.size
        choice([(.own, "As it is"), (.times, "Enlarge"), (.side, "Long side"), (.box, "Exact")], s.kind) { k in model.steps("Size") { $0.size.kind = k } }
        switch s.kind {
        case .own: EmptyView()
        case .times:
            choice([(2, "2×"), (3, "3×"), (4, "4×")], s.times) { n in model.steps("Enlarge") { $0.size.times = n } }
            note("Makes the picture larger and keeps edges clean. It does not add detail that is not there.")
        case .side:
            HStack { Text("At most"); Spacer(); NumberField("Long side", value: whole("Size", \.size.side), in: 1...Double(Limits.side), unit: "dots") }
            note("Smaller pictures stay as they are.")
        case .box:
            HStack(spacing: 6) {
                NumberField("Width", value: whole("Size", \.size.width), in: 1...Double(Limits.side), width: 64)
                Text("×")
                NumberField("Height", value: whole("Size", \.size.height), in: 1...Double(Limits.side), unit: "dots", width: 64)
            }
            Menu("Ready sizes") {
                ForEach(ReadySize.groups, id: \.self) { g in
                    Section(g) { ForEach(ReadySize.all.filter { $0.group == g }) { r in Button("\(r.name)  ·  \(r.width) × \(r.height)") { model.steps(r.name) { $0.size.width = r.width; $0.size.height = r.height; $0.size.dpi = r.dpi } } } }
                }
            }
            .controlSize(.regular)
            choice([(.fill, "Fill"), (.margin, "Margin"), (.inside, "Fit in")], s.how) { h in model.steps("Size") { $0.size.how = h } }
            switch s.how {
            case .fill: note("Fills the size. What sticks out is cut off evenly.")
            case .margin:
                if !p.steps.cut.isOn || p.steps.cut.ground == .blur { colour("Margin", \.size.margin) }
                note("The whole picture, with a margin around it.")
            case .inside: note("The whole picture, never larger than the size.")
            }
        }
        line
        if let plan = p.plan {
            HStack { Text("Result").foregroundStyle(Tone.secondary); Spacer(); Text(plan.result.text).monospacedDigit() }
            if plan.scale > 1.01 { note("\(plan.scale.formatted(.number.precision(.fractionLength(1))))× larger than the original. Larger pictures look softer.") }
        } else { note("This is too large. The most is \(Limits.dots / 1_000_000) million dots.") }
    }
    @ViewBuilder private func frame(_ f: Steps.Frame) -> some View {
        slider("Round corners", \.frame.round, 0...1)
        slider("Frame", \.frame.width, 0...1)
        if f.width > 0 { colour("Frame colour", \.frame.colour) }
        if f.round > 0 { note("Outside the corners it is clear. JPEG gets white there.") }
    }
    @ViewBuilder private func mark(_ m: Steps.Mark) -> some View {
        choice([(.none, "None"), (.text, "Text"), (.picture, "Picture")], m.kind) { k in
            if k == .picture, m.picture == nil { choose { n in model.steps("Watermark") { $0.mark.kind = .picture; $0.mark.picture = n } } } else { model.steps("Watermark") { $0.mark.kind = k; if k == .text, $0.mark.text.isEmpty { $0.mark.text = "© " } } }
        }
        if m.kind == .text {
            TextField("Text", text: Binding { m.text } set: { t in model.steps("Watermark Text", key: "marktext") { $0.mark.text = String(t.prefix(Limits.text)) } }).textFieldStyle(.roundedBorder).controlSize(.regular)
            choice([(.plain, "Plain"), (.serif, "Serif"), (.round, "Round"), (.mono, "Typed")], m.font) { f in model.steps("Watermark") { $0.mark.font = f } }
            colour("Colour", \.mark.colour)
        }
        if m.kind == .picture { wide("Choose Another Picture…", "photo") { choose { n in model.steps("Watermark") { $0.mark.picture = n } } } }
        if m.kind != .none {
            slider("Size", \.mark.size, 0.02...1)
            slider("Strength", \.mark.strength, 0...1)
            number("Tilt", value: m.tilt, in: -90...90, shown: "\(Int(m.tilt))°") { v in model.steps("Watermark", key: "marktilt") { $0.mark.tilt = v.rounded() } }
            VStack(alignment: .leading, spacing: 6) {
                caption("Place")
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(34), spacing: 4), count: 3), alignment: .leading, spacing: 4) {
                    ForEach(0..<9, id: \.self) { n in
                        Button { model.steps("Watermark") { $0.mark.place = n } } label: { RoundedRectangle(cornerRadius: 5).fill(m.place == n ? Palette.studio.bright : .white.opacity(0.14)).frame(width: 34, height: 24).contentShape(Rectangle()) }
                            .buttonStyle(.plain).accessibilityLabel(["top left", "top", "top right", "left", "middle", "right", "bottom left", "bottom", "bottom right"][n]).accessibilityAddTraits(m.place == n ? .isSelected : [])
                    }
                }
            }
        }
    }

    // MARK: Pieces

    private var line: some View { Rectangle().fill(Tone.edge).frame(height: 1) }
    private func note(_ t: String) -> some View { Text(t).font(.system(size: 11)).foregroundStyle(Tone.secondary).fixedSize(horizontal: false, vertical: true) }
    private func caption(_ t: String) -> some View { Text(t).font(.system(size: 12)).foregroundStyle(Tone.secondary) }
    private func set<T>(_ title: String, _ path: WritableKeyPath<Steps, T> & Sendable, key: String? = nil) -> Binding<T> {
        Binding { (model.picture?.steps ?? Steps())[keyPath: path] } set: { v in model.steps(title, key: key) { $0[keyPath: path] = v } }
    }
    private func whole(_ title: String, _ path: WritableKeyPath<Steps, Int> & Sendable) -> Binding<Double> {
        // Written by hand, a size is meant in dots alone
        Binding { Double((model.picture?.steps ?? Steps())[keyPath: path]) } set: { v in model.steps(title, key: "\(path)") { $0[keyPath: path] = Int(v.rounded()); $0.size.dpi = 72 } }
    }
    private func slider(_ name: String, _ path: WritableKeyPath<Steps, Double> & Sendable, _ range: ClosedRange<Double>) -> some View {
        let now = (model.picture?.steps ?? Steps())[keyPath: path]
        return number(name, value: now, in: range, shown: "\(Int((now * 100).rounded()))") { v in model.steps(name, key: name) { $0[keyPath: path] = (v * 100).rounded() / 100 } }
    }
    private func number(_ name: String, value: Double, in range: ClosedRange<Double>, shown: String, _ set: @escaping (Double) -> Void) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(name).font(.system(size: 12)).foregroundStyle(Tone.secondary)
                Spacer()
                Text(shown).font(.system(size: 12)).monospacedDigit()
            }
            Slider(value: Binding { value } set: { set($0) }, in: range) { Text(name) } onEditingChanged: { if !$0 { model.edit { $0.pause() } } }.labelsHidden()
        }
    }
    private func colour(_ name: String, _ path: WritableKeyPath<Steps, Tint> & Sendable) -> some View {
        let t = (model.picture?.steps ?? Steps())[keyPath: path]
        return HStack(spacing: 6) {
            Text(name).font(.system(size: 12)).foregroundStyle(Tone.secondary)
            Spacer()
            ForEach([UInt32(0xFFFFFF), 0xF1ECE4, 0x000000], id: \.self) { h in
                Button { model.steps(name) { $0[keyPath: path] = Tint(h) } } label: { Circle().fill(Color(hex: h)).overlay(Circle().strokeBorder(.white.opacity(0.5))).frame(width: 18, height: 18) }.buttonStyle(.plain).accessibilityLabel(h == 0 ? "Black" : h == 0xFFFFFF ? "White" : "Cream")
            }
            ColorPicker(name, selection: Binding { Color(.sRGB, red: t.red, green: t.green, blue: t.blue) } set: { c in
                guard let n = NSColor(c).usingColorSpace(.sRGB) else { return }
                model.steps(name, key: name) { $0[keyPath: path] = Tint(red: n.redComponent, green: n.greenComponent, blue: n.blueComponent) }
            }, supportsOpacity: false).labelsHidden()
        }
    }
    private func chip(_ name: String, _ on: Bool, _ run: @escaping () -> Void) -> some View {
        Button(action: run) { Text(name).font(.system(size: 12, weight: .medium)).lineLimit(1).minimumScaleFactor(0.8).padding(.horizontal, 3).frame(maxWidth: .infinity).frame(height: 26).background(.white.opacity(on ? 0.3 : 0.1), in: .rect(cornerRadius: 7)).contentShape(Rectangle()) }
            .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
    }
    /// Buttons of which one is on. Four stand in two rows.
    private func choice<T: Hashable>(_ all: [(T, String)], _ now: T, _ run: @escaping (T) -> Void) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: all.count == 4 ? 2 : all.count), spacing: 6) { ForEach(all, id: \.0) { v, name in chip(name, v == now) { run(v) } } }
    }
    private func wide(_ name: String, _ symbol: String, _ run: @escaping () -> Void) -> some View {
        Button(action: run) { Label(name, systemImage: symbol).font(.system(size: 12, weight: .medium)).labelStyle(Tight()).lineLimit(1).minimumScaleFactor(0.8).frame(maxWidth: .infinity).frame(height: 28).background(.white.opacity(0.1), in: .rect(cornerRadius: 8)).contentShape(Rectangle()) }.buttonStyle(.plain)
    }
    private struct Tight: LabelStyle { func makeBody(configuration: Configuration) -> some View { HStack(spacing: 4) { configuration.icon.font(.system(size: 11)); configuration.title } } }
    private func choose(_ done: @escaping @MainActor (String) -> Void) { model.chooseAsset(done) }
}

private struct RecipesPanel: View {
    let model: StudioModel
    @State private var name = ""
    @State private var withPlace = false
    var body: some View {
        let all = model.editor.desk.recipes, there = all.contains { $0.name.compare(name.trimmingCharacters(in: .whitespaces), options: .caseInsensitive) == .orderedSame }
        VStack(alignment: .leading, spacing: 8) {
            Text("Save the steps of this picture").font(.system(size: 12)).foregroundStyle(Tone.secondary)
            TextField("Name", text: $name).textFieldStyle(.roundedBorder).controlSize(.regular).onSubmit(save)
            Toggle("With crop and turn", isOn: $withPlace).accessibilityLabel("With crop and turn")
            Button(there ? "Replace the Recipe" : "Save as Recipe", action: save).buttonStyle(.chip).disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || model.picture?.isPlain == true)
        }
        Rectangle().fill(Tone.edge).frame(height: 1)
        if all.isEmpty { Text("A recipe is a list of steps with a name. Use it on as many pictures as you like, and change it later.").font(.system(size: 11)).foregroundStyle(Tone.secondary).fixedSize(horizontal: false, vertical: true) }
        ForEach(all) { r in
            VStack(alignment: .leading, spacing: 6) {
                Text(r.name).font(.system(size: 13, weight: .medium)).lineLimit(2)
                Text(Self.words(r)).font(.system(size: 11)).foregroundStyle(Tone.secondary).fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 6) {
                    Button("Use…") { model.sheet = .tryOut(r.id) }.buttonStyle(.chip).help("Shows it on your pictures first")
                    Spacer()
                    Button { model.edit { $0.deleteRecipe(r.id) } } label: { Image(systemName: "trash").frame(width: 28, height: 28).contentShape(Rectangle()) }.buttonStyle(.plain).help("Delete this recipe (can be undone)").accessibilityLabel("Delete \(r.name)")
                }
            }
            .padding(10).frame(maxWidth: .infinity, alignment: .leading).background(.white.opacity(0.08), in: .rect(cornerRadius: 10))
        }
    }
    private func save() {
        var fine = false
        model.edit { fine = $0.keep(name, withPlace: withPlace) }
        if fine { name = "" }
    }
    /// What it does, in words.
    static func words(_ r: Recipe) -> String {
        var w: [String] = []
        let s = r.steps
        if s.cut.isOn { w.append(["clear": "cut out", "colour": "cut out on a colour", "blur": "blurred background", "picture": "cut out on a picture"][s.cut.ground.rawValue]!) }
        if r.place != nil { w.append("crop and turn") }
        if s.tone != Steps.Tone() { w.append("light and colour") }
        switch s.size.kind { case .own: break; case .times: w.append("\(s.size.times)× larger"); case .side: w.append("long side \(s.size.side)"); case .box: w.append("\(s.size.width) × \(s.size.height)") }
        if s.frame.round > 0 || s.frame.width > 0 { w.append("frame") }
        if s.mark.kind != .none { w.append("watermark") }
        let t = w.isEmpty ? "no steps" : w.joined(separator: ", ")
        return t.prefix(1).uppercased() + t.dropFirst()
    }
}
