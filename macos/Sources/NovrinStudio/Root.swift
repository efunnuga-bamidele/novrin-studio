import NovrinUI
import StudioCore
import SwiftUI

struct RootView: View {
    @Bindable var model: StudioModel

    var body: some View {
        ZStack(alignment: .top) {
            Backdrop(.studio)
            VStack(spacing: 10) {
                ForEach(model.notices) { n in NoticeView(notice: n) { model.notices.removeAll { $0.id == n.id } } }
                if model.pictures.isEmpty { StartView(model: model); Going(model: model) } else { working }
            }
            .padding(EdgeInsets(top: 44, leading: 14, bottom: 12, trailing: 14))
            if model.isTargeted {
                RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Palette.studio.bright, style: StrokeStyle(lineWidth: 3, dash: [10, 7])).padding(8).allowsHitTesting(false)
            }
        }
        .ignoresSafeArea()
        .studioLook()
        .sheet(item: $model.sheet) { s in
            switch s {
            case .export: ExportView(model: model)
            case .report: ReportView(model: model)
            case .tryOut(let id): TryOutView(model: model, id: id)
            }
        }
    }
    private var working: some View {
        HStack(spacing: 12) {
            PictureList(model: model).frame(width: 178)
            VStack(spacing: 10) {
                Toolbar(model: model)
                Stage(model: model)
                Going(model: model)
            }
            Inspector(model: model).frame(width: 316)
        }
    }
}

extension View {
    func studioLook() -> some View { foregroundStyle(.white).tint(Palette.studio.bright).environment(\.palette, .studio).environment(\.colorScheme, .dark) }
}

private struct NoticeView: View {
    let notice: Notice
    let dismiss: () -> Void
    var body: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 3) {
                Text(notice.title).font(.system(size: 13, weight: .semibold))
                Text(notice.text).font(.system(size: 12)).foregroundStyle(.white.opacity(0.85)).textSelection(.enabled)
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            ForEach(notice.actions) { a in Button(a.title, action: a.run).buttonStyle(.chip) }
            Button("OK", action: dismiss).buttonStyle(.chip)
        }
        .padding(.horizontal, 14).padding(.vertical, 9)
        .background(Palette.studio.dark.opacity(0.75), in: .rect(cornerRadius: 12))
    }
}

private struct StartView: View {
    let model: StudioModel
    var body: some View {
        VStack(spacing: 28) {
            Spacer(minLength: 0)
            HStack(spacing: 22) {
                EmblemView(.studio, moving: true).frame(width: 104, height: 104)
                VStack(alignment: .leading, spacing: 6) {
                    Text("Studio").font(.system(size: 40, weight: .light)).accessibilityAddTraits(.isHeader)
                    Text("Cut out, tidy up and resize pictures. One, or hundreds at once.").font(.system(size: 16, weight: .light)).foregroundStyle(Tone.secondary)
                }
            }
            Button { Command.open.run(model) } label: {
                VStack(spacing: 10) {
                    Image(systemName: "photo.on.rectangle.angled").font(.system(size: 34, weight: .light)).foregroundStyle(Palette.studio.bright).accessibilityHidden(true)
                    Text("Drop pictures or a folder here").font(.system(size: 20, weight: .light))
                    Text("or click to choose them. You can also paste one.").font(.system(size: 13)).foregroundStyle(Tone.secondary)
                }
                .frame(width: 620, height: 190)
                .background(.white.opacity(0.08), in: .rect(cornerRadius: 20))
                .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(.white.opacity(0.35), style: StrokeStyle(lineWidth: 1.5, dash: [8, 6])))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityLabel("Choose pictures")
            Text("Your pictures stay on this Mac, and the originals are never changed.").font(.system(size: 13)).foregroundStyle(Tone.secondary)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: The list

/// A small picture that follows its steps.
struct Small: View {
    let model: StudioModel, job: Job
    var key: String? = nil
    var kind = Box.Kind.result
    var side = 240
    var body: some View {
        let box = model.views.small(key ?? job.id), wish = Box.Wish(job: job, kind: kind, side: side)
        ZStack {
            if let i = box.image {
                Image(decorative: i, scale: 1).resizable().scaledToFit().background(Color(white: 0.86)).shadow(color: .black.opacity(0.35), radius: 4, y: 2)
            } else if let t = box.trouble {
                Image(systemName: "exclamationmark.triangle").foregroundStyle(Tone.warning).help(t)
            } else { RoundedRectangle(cornerRadius: 4).fill(.white.opacity(0.1)).padding(12) }
        }
        .onChange(of: wish, initial: true) { box.want(wish) }
    }
}

private struct PictureList: View {
    let model: StudioModel
    var body: some View {
        let all = model.pictures, picked = model.editor.picked
        VStack(spacing: 8) {
            List(selection: Binding { model.editor.picked } set: { ids in model.edit { $0.pick(ids) } }) {
                ForEach(all) { p in
                    row(p).listRowSeparator(.hidden).listRowBackground(Color.clear).listRowInsets(EdgeInsets(top: 3, leading: 0, bottom: 3, trailing: 0)).tag(p.id)
                }
            }
            .listStyle(.plain).scrollContentBackground(.hidden).scrollIndicators(.never)
            .contextMenu(forSelectionType: String.self) { ids in
                if !ids.isEmpty {
                    ForEach([Command.turnLeft, .turnRight, .mirror, .clear, .remove], id: \.self) { c in
                        // The right click may be on a picture that is not picked
                        Button(c.title) { model.edit { $0.pick(ids) }; c.run(model) }
                    }
                }
            }
            HStack {
                Text(picked.count > 1 ? "\(picked.count) of \(all.count) picked" : "\(all.count) picture\(all.count == 1 ? "" : "s")").font(.system(size: 12)).foregroundStyle(Tone.secondary).lineLimit(1).minimumScaleFactor(0.8)
                Spacer(minLength: 0)
                Button { Command.open.run(model) } label: { Label("Add", systemImage: "plus") }.buttonStyle(.chip).help("Add pictures (⌘O)")
            }
            .padding(.horizontal, 8).padding(.bottom, 8)
        }
        .background(.white.opacity(0.07), in: .rect(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Tone.edge))
        .accessibilityElement(children: .contain).accessibilityLabel("Pictures")
    }
    private func row(_ p: Picture) -> some View {
        let on = model.editor.picked.contains(p.id), isCurrent = model.editor.current == p.id
        return VStack(spacing: 5) {
            Small(model: model, job: p.job).frame(height: 96)
            Text(p.title).font(.system(size: 11, weight: isCurrent ? .semibold : .regular)).lineLimit(1).truncationMode(.middle).padding(.horizontal, 8)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 8)
        .background(.white.opacity(on ? 0.22 : 0), in: .rect(cornerRadius: 11))
        .overlay(RoundedRectangle(cornerRadius: 11).strokeBorder(.white.opacity(isCurrent ? 0.55 : 0), lineWidth: 1.5))
        .padding(.horizontal, 6)
        .background(NoHighlight())
        .contentShape(Rectangle())
        .help(p.title)
        .accessibilityElement(children: .ignore).accessibilityLabel(p.title).accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// The rows show by themselves what is picked; the list's own grey block goes.
struct NoHighlight: NSViewRepresentable {
    final class Finder: NSView {
        override func viewDidMoveToWindow() { find(); DispatchQueue.main.async { [weak self] in self?.find() } }
        func find() {
            var v: NSView? = self
            while let x = v { if let t = x as? NSTableView { t.selectionHighlightStyle = .none; t.enumerateAvailableRowViews { r, _ in r.selectionHighlightStyle = .none }; return }; v = x.superview }
        }
    }
    func makeNSView(context: Context) -> Finder { Finder() }
    func updateNSView(_ v: Finder, context: Context) { v.find() }
}

// MARK: Above and below the picture

private struct Toolbar: View {
    let model: StudioModel
    var body: some View {
        HStack(spacing: 8) {
            if let p = model.picture {
                VStack(alignment: .leading, spacing: 1) {
                    Text(p.title).font(.system(size: 14, weight: .semibold)).lineLimit(1).truncationMode(.middle)
                    Text(p.plan.map { $0.result == p.info.dots ? p.info.dots.text : "\(p.info.dots.text)  →  \($0.result.text)" } ?? "\(p.info.dots.text)  →  too large").font(.system(size: 11)).monospacedDigit().foregroundStyle(Tone.secondary).lineLimit(1)
                }
                .frame(minWidth: 60, maxWidth: 260, alignment: .leading)
            }
            Spacer(minLength: 0)
            group {
                symbol("circle.lefthalf.filled", "Show the original", "⌘B", on: model.showsBefore) { Command.before.run(model) }
            }
            group {
                word("Fit", "Show the whole picture (⌘0)", !model.isActual) { Command.fit.run(model) }
                word("100%", "Show it in real size (⌘1)", model.isActual) { Command.actual.run(model) }
            }
            group {
                symbol("arrow.uturn.backward", "Undo", "⌘Z") { model.undo() }.disabled(model.editor.undos.isEmpty)
                symbol("arrow.uturn.forward", "Redo", "⇧⌘Z") { model.redo() }.disabled(model.editor.redos.isEmpty)
            }
            Button { Command.export.run(model) } label: { Label("Export", systemImage: "square.and.arrow.up").fixedSize() }.buttonStyle(.chip).disabled(model.isExporting).help("Save the results as new files (⌘E)")
        }
        .frame(height: 34)
    }
    private func group(@ViewBuilder _ content: () -> some View) -> some View {
        HStack(spacing: 0, content: content).buttonStyle(.plain).background(.white.opacity(0.14), in: .rect(cornerRadius: 9)).overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(Tone.edge))
    }
    private func symbol(_ s: String, _ name: String, _ key: String, on: Bool = false, _ run: @escaping () -> Void) -> some View {
        Button(action: run) { Image(systemName: s).font(.system(size: 13, weight: .medium)).frame(width: 32, height: 30).background(.white.opacity(on ? 0.28 : 0), in: .rect(cornerRadius: 8)).contentShape(Rectangle()) }
            .help("\(name) (\(key))").accessibilityLabel(name).accessibilityAddTraits(on ? .isSelected : [])
    }
    private func word(_ t: String, _ help: String, _ on: Bool, _ run: @escaping () -> Void) -> some View {
        Button(action: run) { Text(t).font(.system(size: 12, weight: .medium)).frame(width: 46, height: 30).background(.white.opacity(on ? 0.28 : 0), in: .rect(cornerRadius: 8)).contentShape(Rectangle()) }.help(help).accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// What goes on beside the window, with a Stop for each.
private struct Going: View {
    let model: StudioModel
    var body: some View {
        ForEach(model.running) { r in
            HStack(spacing: 12) {
                Text("\(r.title): \(r.done) of \(r.total)").font(.system(size: 12)).monospacedDigit().fixedSize()
                GeometryReader { g in Capsule().fill(.white.opacity(0.15)).overlay(alignment: .leading) { Capsule().fill(Palette.studio.bright).frame(width: g.size.width * min(1, Double(r.done) / Double(max(1, r.total)))) } }.frame(height: 5).accessibilityHidden(true)
                Button("Stop") { r.stop() }.buttonStyle(.chip)
            }
            .padding(.leading, 12).padding(.trailing, 4).padding(.vertical, 3)
            .background(.white.opacity(0.07), in: .rect(cornerRadius: 10))
        }
    }
}

// MARK: The middle

private struct Stage: View {
    let model: StudioModel
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 14, style: .continuous).fill(model.isLight ? Color(hex: 0xE3D8DE) : Color(hex: 0x150A1A))
            if let p = model.picture {
                GeometryReader { g in
                    let wish = self.wish(p, g.size), box = model.views.stage
                    ZStack {
                        if wish.kind == .frame { CropView(model: model, picture: p, image: box.image) } else { Holder(model: model, picture: p, image: box.image, kind: wish.kind) }
                        if let t = box.trouble {
                            Label(t, systemImage: "exclamationmark.triangle").font(.system(size: 13)).padding(12).background(.black.opacity(0.7), in: .rect(cornerRadius: 10)).frame(maxWidth: 380)
                        } else if box.isWorking {
                            ProgressView().controlSize(.small).padding(8).background(.black.opacity(0.4), in: .circle).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing).padding(12)
                        }
                    }
                    .onChange(of: wish, initial: true) { box.want(wish) }
                }
                .overlay(alignment: .bottom) { if let h = hint { Text(h).font(.system(size: 12)).padding(.horizontal, 12).padding(.vertical, 5).background(.black.opacity(0.55), in: .capsule).padding(6).allowsHitTesting(false) } }
            }
        }
        .clipShape(.rect(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Tone.edge))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    private var hint: String? {
        if model.showsBefore { return "The original" }
        if model.tool == .crop { return "Pull the sides or corners. Pull the middle to move." }
        return model.isPainting ? (model.brushKeeps ? "Paint over what should stay." : "Paint over what should go.") : nil
    }
    private func wish(_ p: Picture, _ size: CGSize) -> Box.Wish {
        let scale = Double(NSScreen.main?.backingScaleFactor ?? 2), fit = Int((max(size.width, size.height) * scale / 256).rounded(.up)) * 256, most = 8192
        if model.showsBefore { return .init(job: p.job, kind: .original, side: model.isActual ? min(most, max(p.info.dots.width, p.info.dots.height)) : min(4096, fit)) }
        if model.tool == .crop {
            var q = p
            q.steps = Steps()
            q.steps.tone = p.steps.tone
            q.place.crop = .whole
            return .init(job: q.job, kind: .frame, side: min(4096, fit))
        }
        if model.isPainting, p.steps.cut.isOn { return .init(job: p.job, kind: .outline, side: model.isActual ? min(most, max(p.info.dots.width, p.info.dots.height)) : min(4096, fit)) }
        let r = p.plan?.result ?? p.info.dots
        return .init(job: p.job, kind: .result, side: model.isActual ? min(most, max(r.width, r.height)) : min(4096, fit))
    }

    private struct Holder: NSViewRepresentable {
        let model: StudioModel, picture: Picture, image: CGImage?, kind: Box.Kind
        func makeNSView(context: Context) -> SheetView { SheetView() }
        func updateNSView(_ v: SheetView, context: Context) {
            let d = kind == .result ? picture.plan?.result ?? picture.info.dots : picture.info.dots
            v.show(image, id: picture.id + "\(kind)", dots: CGSize(width: d.width, height: d.height), isActual: model.isActual)
            v.brush = kind == .outline ? (model.brushKeeps, model.brushRadius, { model.paint($0) }) : nil
        }
    }
}

/// The straightened picture with the part that stays.
private struct CropView: View {
    let model: StudioModel, picture: Picture, image: CGImage?
    @State private var start: Part?
    private static let handles = [(-1, -1), (0, -1), (1, -1), (-1, 0), (1, 0), (-1, 1), (0, 1), (1, 1)]
    var body: some View {
        GeometryReader { g in
            let shape = StudioModel.shape(picture), h = min(g.size.height - 70, (g.size.width - 60) / shape), size = CGSize(width: max(1, h * shape), height: max(1, h))
            let r = CGRect(x: (g.size.width - size.width) / 2, y: (g.size.height - size.height) / 2, width: size.width, height: size.height), c = picture.place.crop
            let part = CGRect(x: r.minX + c.x * r.width, y: r.minY + c.y * r.height, width: c.width * r.width, height: c.height * r.height)
            ZStack(alignment: .topLeading) {
                if let image { Image(decorative: image, scale: 1).resizable().frame(width: r.width, height: r.height).offset(x: r.minX, y: r.minY) }
                Canvas { x, _ in
                    var shade = Path(r)
                    shade.addRect(part)
                    x.fill(shade, with: .color(.black.opacity(0.55)), style: FillStyle(eoFill: true))
                    var thirds = Path()
                    for i in 1...2 {
                        let k = Double(i) / 3
                        thirds.move(to: CGPoint(x: part.minX + part.width * k, y: part.minY)); thirds.addLine(to: CGPoint(x: part.minX + part.width * k, y: part.maxY))
                        thirds.move(to: CGPoint(x: part.minX, y: part.minY + part.height * k)); thirds.addLine(to: CGPoint(x: part.maxX, y: part.minY + part.height * k))
                    }
                    x.stroke(thirds, with: .color(.white.opacity(0.4)), lineWidth: 1)
                    x.stroke(Path(part), with: .color(.white), lineWidth: 1.5)
                }
                .allowsHitTesting(false).accessibilityHidden(true)
                Color.clear.contentShape(Rectangle()).frame(width: part.width, height: part.height).offset(x: part.minX, y: part.minY).gesture(pull(0, 0, r, shape))
                ForEach(0..<8, id: \.self) { n in
                    let (a, d) = Self.handles[n]
                    RoundedRectangle(cornerRadius: 3).fill(.white).overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(.black.opacity(0.4)))
                        .frame(width: a == 0 ? 26 : 12, height: d == 0 ? 26 : 12).frame(width: 34, height: 34).contentShape(Rectangle())
                        .position(x: part.midX + Double(a) * part.width / 2, y: part.midY + Double(d) * part.height / 2)
                        .gesture(pull(a, d, r, shape)).accessibilityHidden(true)
                }
            }
            .coordinateSpace(name: "crop")
        }
    }
    private func pull(_ a: Int, _ d: Int, _ r: CGRect, _ shape: Double) -> some Gesture {
        DragGesture(minimumDistance: 1, coordinateSpace: .named("crop")).onChanged { g in
            let from = start ?? picture.place.crop
            start = from
            model.crop(from.pulled(a, d, by: g.translation.width / r.width, g.translation.height / r.height, shape: model.ratio.map { $0 / shape }), key: "crop")
        }
        .onEnded { _ in start = nil; model.edit { $0.pause() } }
    }
}
