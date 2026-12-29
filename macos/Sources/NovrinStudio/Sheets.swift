import NovrinUI
import StudioCore
import SwiftUI

/// A recipe on some pictures, before it is used.
struct TryOutView: View {
    let model: StudioModel, id: String
    @State private var forAll = false
    @Environment(\.dismiss) private var dismiss
    private var targets: [Picture] { forAll ? model.pictures : model.pictures.filter { model.editor.picked.contains($0.id) } }
    var body: some View {
        if let r = model.editor.desk.recipes.first(where: { $0.id == id }) {
            let all = targets, some = Array(all.prefix(6))
            VStack(alignment: .leading, spacing: 14) {
                Text("Use “\(r.name)”").font(.system(size: 22, weight: .light)).lineLimit(1).accessibilityAddTraits(.isHeader)
                if model.pictures.count > model.editor.picked.count {
                    Picker("For", selection: $forAll) { Text(model.editor.picked.count == 1 ? "This picture" : "\(model.editor.picked.count) picked").tag(false); Text("All \(model.pictures.count)").tag(true) }.pickerStyle(.segmented).labelsHidden().frame(width: 260)
                }
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 3), spacing: 12) {
                    ForEach(some) { p in
                        let q = applied(r, p)
                        VStack(spacing: 5) {
                            HStack(spacing: 6) {
                                Small(model: model, job: p.job)
                                Image(systemName: "arrow.right").font(.system(size: 11)).accessibilityHidden(true)
                                Small(model: model, job: q.job, key: "try " + p.id)
                            }
                            .frame(height: 100)
                            Text(p.title).font(.system(size: 11)).lineLimit(1).truncationMode(.middle)
                            Text(q.plan?.result.text ?? "too large").font(.system(size: 11)).monospacedDigit().foregroundStyle(q.plan == nil ? Tone.warning : Tone.secondary)
                        }
                        .padding(8).background(.white.opacity(0.07), in: .rect(cornerRadius: 10))
                    }
                }
                Text((all.count > some.count ? "The first \(some.count) of \(all.count). " : "") + "The steps a picture has now are replaced. Brush marks stay\(r.place == nil ? ", and so do crop and turn" : ""). You can undo this.").font(.system(size: 12)).foregroundStyle(Tone.secondary).fixedSize(horizontal: false, vertical: true)
                HStack {
                    Spacer()
                    Button("Cancel") { dismiss() }.buttonStyle(.chip).keyboardShortcut(.cancelAction)
                    Button(all.count == 1 ? "Use on This Picture" : "Use on \(all.count) Pictures") { use(r) }.buttonStyle(.chip).keyboardShortcut(.defaultAction)
                }
            }
            .padding(22).frame(width: 660).background(Backdrop(.studio)).studioLook()
        }
    }
    private func applied(_ r: Recipe, _ p: Picture) -> Picture { var q = p; q.steps = r.steps; if let x = r.place { q.place = x }; return q }
    private func use(_ r: Recipe) { model.edit { if forAll { $0.pickAll() }; $0.use(r) }; dismiss() }
}

/// How and under which names the results are written.
struct ExportView: View {
    @Bindable var model: StudioModel
    @Environment(\.dismiss) private var dismiss
    @State private var size: (bytes: Int, isExact: Bool)?
    @State private var isWeighing = false
    private struct Ask: Equatable { let output: Output, jobs: [Job] }

    var body: some View {
        let all = model.chosen, names = model.names(all)
        VStack(alignment: .leading, spacing: 14) {
            Text(all.count == 1 ? "Export one picture" : "Export \(all.count) pictures").font(.system(size: 22, weight: .light)).accessibilityAddTraits(.isHeader)
            if model.pictures.count > 1 {
                let picked = model.editor.picked.count
                Picker("Which", selection: $model.extent) {
                    Text("This one").tag(StudioModel.Extent.shown)
                    if picked > 1, picked < model.pictures.count { Text("\(picked) picked").tag(StudioModel.Extent.picked) }
                    Text("All \(model.pictures.count)").tag(StudioModel.Extent.all)
                }
                .pickerStyle(.segmented).labelsHidden()
            }
            row("Format") { Picker("Format", selection: $model.output.format) { ForEach(Format.allCases, id: \.self) { Text($0.name).tag($0) } }.pickerStyle(.segmented).labelsHidden() }
            if model.output.format.hasQuality {
                row("Quality") {
                    Slider(value: $model.output.quality, in: 0.1...1) { Text("Quality") }.labelsHidden()
                    Text("\(Int((model.output.quality * 100).rounded()))").monospacedDigit().frame(width: 30, alignment: .trailing)
                }
            }
            row("File size") {
                Text(size.map { ($0.isExact ? "" : "about ") + ByteCountFormatter.string(fromByteCount: Int64($0.bytes), countStyle: .file) + ($0.isExact ? "" : " in all") } ?? (isWeighing ? "…" : "not known")).monospacedDigit().opacity(isWeighing ? 0.6 : 1)
                if isWeighing { ProgressView().controlSize(.mini) }
            }
            if !model.output.format.hasAlpha, all.contains(where: { $0.steps.cut.isOn && $0.steps.cut.ground == .clear || $0.steps.frame.round > 0 || $0.info.hasAlpha }) { note("JPEG cannot be clear: clear parts become white. PNG keeps them clear.") }
            row("Colours") { Picker("Colours", selection: $model.output.isWeb) { Text("As the original").tag(false); Text("For the web (sRGB)").tag(true) }.pickerStyle(.segmented).labelsHidden() }
            row("Photo data") {
                Toggle("Camera and time", isOn: $model.output.withCamera).accessibilityLabel("Camera and time")
                Toggle("Place", isOn: $model.output.withPlace).accessibilityLabel("Place")
            }
            if model.output.withPlace { note("Whoever gets the files can see where the photos were taken.") } else if !model.output.withCamera { note("Left out: nobody can see where, when or with what the photos were taken.") }
            Rectangle().fill(Tone.edge).frame(height: 1)
            row("Names") { TextField("Names", text: $model.pattern).textFieldStyle(.roundedBorder).labelsHidden() }
            HStack(spacing: 6) {
                ForEach(Array(zip(Names.parts, ["Name", "Number", "Date", "Width", "Height"])), id: \.0) { p, t in Button("+ \(t)") { model.pattern += (model.pattern.isEmpty || model.pattern.hasSuffix(" ") || model.pattern.hasSuffix("-") ? "" : " ") + p }.buttonStyle(.chip).controlSize(.small) }
            }
            List(Array(zip(all, names)), id: \.0.id) { p, n in
                HStack(spacing: 10) {
                    Small(model: model, job: p.job).frame(width: 40, height: 32)
                    Text(p.file.lastPathComponent == p.title || p.isOwn ? p.title : p.file.lastPathComponent).lineLimit(1).truncationMode(.middle).foregroundStyle(Tone.secondary).frame(width: 150, alignment: .leading)
                    Image(systemName: "arrow.right").font(.system(size: 10)).accessibilityHidden(true)
                    Text("\(n).\(model.output.format.ending)").lineLimit(1).truncationMode(.middle)
                    Spacer(minLength: 0)
                    if let r = p.plan?.result { Text(r.text).monospacedDigit().foregroundStyle(Tone.secondary) } else { Label("Too large", systemImage: "exclamationmark.triangle").foregroundStyle(Tone.warning) }
                }
                .font(.system(size: 12)).listRowBackground(Color.clear).listRowSeparator(.hidden)
            }
            .listStyle(.plain).scrollContentBackground(.hidden).frame(height: all.count == 1 ? 48 : 162).background(.black.opacity(0.18), in: .rect(cornerRadius: 10))
            HStack {
                note("New files are written. The originals stay as they are.")
                Spacer()
                Button("Cancel") { dismiss() }.buttonStyle(.chip).keyboardShortcut(.cancelAction)
                Button(all.count == 1 ? "Save As…" : "Choose Folder…") { model.export() }.buttonStyle(.chip).keyboardShortcut(.defaultAction).disabled(all.isEmpty)
            }
        }
        .font(.system(size: 13)).padding(22).frame(width: 600).background(Backdrop(.studio)).studioLook()
        .onAppear {
            let n = model.editor.picked.count
            model.extent = model.pictures.count == 1 ? .shown : n > 1 && n < model.pictures.count ? .picked : .all
        }
        .task(id: Ask(output: model.output, jobs: all.count > 3 ? [all[0], all[all.count / 2], all[all.count - 1]].map(\.job) : all.map(\.job))) {
            isWeighing = true
            // Not for every step of a slider
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }
            let s = await model.weigh(all)
            guard !Task.isCancelled else { return }
            size = s
            isWeighing = false
        }
    }
    private func row(_ name: String, @ViewBuilder _ control: () -> some View) -> some View {
        HStack(spacing: 12) { Text(name).foregroundStyle(Tone.secondary).frame(width: 72, alignment: .leading); control(); Spacer(minLength: 0) }
    }
    private func note(_ t: String) -> some View { Text(t).font(.system(size: 12)).foregroundStyle(Tone.secondary).fixedSize(horizontal: false, vertical: true) }
}

/// What went wrong in the last export, picture by picture.
struct ReportView: View {
    let model: StudioModel
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        let r = model.report
        VStack(alignment: .leading, spacing: 14) {
            Text("What went wrong").font(.system(size: 22, weight: .light)).accessibilityAddTraits(.isHeader)
            Text("\(r?.saved.count ?? 0) exported, \(r?.failed.count ?? 0) not. Nothing was written for these:").foregroundStyle(Tone.secondary)
            List(r?.failed ?? []) { f in
                VStack(alignment: .leading, spacing: 2) { Text(f.name).fontWeight(.medium); Text(f.why).font(.system(size: 12)).foregroundStyle(Tone.secondary) }
                    .textSelection(.enabled).listRowBackground(Color.clear).listRowSeparator(.hidden).padding(.vertical, 3)
            }
            .listStyle(.plain).scrollContentBackground(.hidden).frame(height: 260).background(.black.opacity(0.18), in: .rect(cornerRadius: 10))
            HStack {
                Spacer()
                Button("Pick These Pictures") { let ids = Set(r?.failed.map(\.id) ?? []); model.edit { $0.pick(ids) }; dismiss() }.buttonStyle(.chip)
                Button("OK") { dismiss() }.buttonStyle(.chip).keyboardShortcut(.defaultAction)
            }
        }
        .font(.system(size: 13)).padding(22).frame(width: 520).background(Backdrop(.studio)).studioLook()
    }
}
