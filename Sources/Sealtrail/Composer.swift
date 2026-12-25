import SwiftUI

struct Composer: View {
    let document: Document
    @Environment(Workspace.self) private var workspace
    @Environment(\.dismiss) private var dismiss
    @State private var recipients = ""
    @State private var options = Options()
    @State private var stamp: Stamp?
    @State private var verified: Mark?
    @State private var wording: Wording?
    @State private var reviewWords = false
    @State private var processing = false
    @State private var errorMessage: String?
    @State private var progress = ""
    @FocusState private var typing: Bool
    private var names: [String] {
        recipients.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }
    private var previewMark: Mark? {
        stamp.map { Mark(code: $0.code, recipient: options.named ? (names.first ?? "Recipient") : "", options: options) }
    }

    private var layerHint: String {
        switch document.format {
        case .txt, .md: "Varied spaces can change line breaks and exact searches."
        case .rtf: "Varies spaces and character spacing in prose. Check line breaks and exact searches before sharing."
        case .docx, .pptx: "Adds a file identifier and varies spacing in simple prose. Review text layout before sharing."
        case .xlsx: "Adds an identifier to workbook properties and each worksheet. Cell values and formulas stay intact."
        default: "Repeats faint QR seals across the content for cropped copies and screenshots. The seals may be visible."
        }
    }

    private var layerSwitch: some View {
        let enabled = options.layered == true
        return VStack(alignment: .leading, spacing: 6) {
            Toggle(isOn: Binding(get: { enabled }, set: {
                options.layered = $0 ? true : nil
                if !$0 {
                    options.shuffleList = nil
                    options.printMargin = nil
                    options.printPDF = nil
                    options.glyphWidths = nil
                    wording = nil
                }
            })) {
                Label("Layered recovery", systemImage: "square.3.layers.3d")
                    .font(.label(14)).foregroundStyle(enabled ? Color.sea : Color.ink)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if document.format.text && options.style == .hidden {
                    Text("Required for No label").font(.system(size: 11)).foregroundStyle(Color.muted)
                }
            }
            .toggleStyle(.switch).controlSize(.small)
            .disabled(document.format.text && options.style == .hidden)
            .accessibilityHint(layerHint)
            Text(layerHint).font(.system(size: 12)).lineSpacing(2).foregroundStyle(Color.muted)
                .fixedSize(horizontal: false, vertical: true)
            if enabled && (document.format == .pdf || document.format.image) {
                Divider()
                Toggle("Add a visible print margin", isOn: Binding(
                    get: { options.printMargin == true }, set: { options.printMargin = $0 ? true : nil }
                )).toggleStyle(.checkbox).font(.label(12.5))
                Text("Widens the page with two black and white marks for scans and photos.")
                    .font(.system(size: 12)).foregroundStyle(Color.muted).fixedSize(horizontal: false, vertical: true)
            }
            if enabled && document.format == .txt {
                Divider()
                Toggle("Typeset a print PDF", isOn: Binding(
                    get: { options.printPDF == true }, set: { options.printPDF = $0 ? true : nil }
                )).toggleStyle(.checkbox).font(.label(12.5))
                Text("Reflows up to five pages with varied glyph widths, faint QR seals and a visible scan margin.")
                    .font(.system(size: 12)).foregroundStyle(Color.muted).fixedSize(horizontal: false, vertical: true)
            }
            if enabled && document.format == .docx {
                Divider()
                Toggle("Vary glyph widths", isOn: Binding(
                    get: { options.glyphWidths == true }, set: { options.glyphWidths = $0 ? true : nil }
                )).toggleStyle(.checkbox).font(.label(12.5))
                Text("Adjusts selected word widths by 2%. Check line and page breaks in Word.")
                    .font(.system(size: 12)).foregroundStyle(Color.muted).fixedSize(horizontal: false, vertical: true)
            }
            if enabled && (document.format == .txt || document.format == .md) {
                Divider()
                Toggle("Shuffle the first eligible list", isOn: Binding(
                    get: { options.shuffleList == true }, set: { options.shuffleList = $0 ? true : nil }
                )).toggleStyle(.checkbox).font(.label(12.5))
                Text("Only for 20–512 bullet items whose order has no meaning.")
                    .font(.system(size: 12)).foregroundStyle(Color.muted).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(13).frame(maxWidth: .infinity, alignment: .leading)
        .background(enabled ? Color.foam : Color.paper, in: .rect(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(enabled ? Color.sea.opacity(0.25) : Color.hairline))
    }

    private var note: String {
        if options.printPDF == true {
            return options.style == .hidden ? "No label. The page seals and scan margin are visible."
                : "Prints the label below each page. Check the new line and page breaks before sharing."
        }
        switch options.style {
        case .hidden:
            if options.shuffleList == true {
                return "No footer. The new list order may identify a copy after spacing changes. Review before sharing."
            }
            if document.format.text {
                return "No footer. Use varied prose. Collapsing spaces can remove the spacing pattern."
            }
            if options.layered == true {
                return "No name or footer. The extra recovery marks can change the appearance of your copy."
            }
            if document.format.image {
                return "A metadata tag plus subtle pixel changes on larger images. Resizing or heavy compression can remove them."
            }
            return "A hidden identifier leaves the layout unchanged. Screenshots and printouts usually lose it."
        case .footer:
            switch document.format {
            case .xlsx: return "Adds a print footer to each worksheet. It appears in page layout and on paper."
            case .docx: return "Adds a small line to the footer. Check pagination and existing footers before sending."
            case .pptx: return "Adds small text along the bottom of each slide. Check for overlap before sending."
            case .txt, .md, .rtf: return "Adds a final line with the trace code. Layered recovery can also identify an excerpt."
            default: return "Adds a compact code below the content. Type it into Trace a copy if a scan misses it."
            }
        case .qr: return "Adds a scannable footer for printouts and screenshots. The QR contains only the trace code."
        case .tiled: return "Repeats the mark across the content and adds a QR footer. Easier to spot on cropped screenshots."
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Create copies").font(.display(28)).tracking(-0.65)
                Spacer()
                Button("Cancel") { dismiss() }.buttonStyle(.plain).foregroundStyle(Color.muted)
                    .keyboardShortcut(.cancelAction).disabled(processing)
            }.padding(.horizontal, 27).padding(.vertical, 21)
            Divider()
            HStack(alignment: .top, spacing: 25) {
                VStack(alignment: .leading, spacing: 12) {
                    PreviewPane(document: document, mark: previewMark, stamp: stamp, wording: wording) { verified = $0 }
                        .id(wording?.rules)
                    HStack(spacing: 10) {
                        Text(document.name).font(.label(14)).lineLimit(1).truncationMode(.middle)
                        Spacer(minLength: 0)
                        Text(options.output(for: document.format).rawValue.uppercased() +
                            (names.count > 1 ? "  ·  First copy" : ""))
                            .font(.system(size: 12)).foregroundStyle(Color.muted).fixedSize()
                    }
                    layerSwitch
                }.frame(maxWidth: .infinity)
                VStack(alignment: .leading, spacing: 12) {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("Recipients").font(.label(15))
                            Spacer()
                            Text("One per line").foregroundStyle(Color.muted).font(.system(size: 12))
                        }
                        TextEditor(text: $recipients).scrollContentBackground(.hidden)
                            .font(.system(size: 14)).focused($typing).padding(7).frame(height: 70).panel(10)
                            .overlay(alignment: .topLeading) {
                                if recipients.isEmpty {
                                    Text("Name, email or alias").font(.system(size: 14)).foregroundStyle(Color.muted)
                                        .padding(.leading, 12).padding(.top, 8).allowsHitTesting(false)
                                }
                            }
                            .accessibilityLabel("Recipient names, one per line")
                            .overlay { if typing { RoundedRectangle(cornerRadius: 10).stroke(Color.sea, lineWidth: 1.35) } }
                    }
                    VStack(alignment: .leading, spacing: 9) {
                        Text("Marking style").font(.label(15))
                        HStack(spacing: 7) {
                            ForEach(document.format.styles) { style in
                                let active = options.style == style
                                Button {
                                    options.style = style
                                    if style == .hidden {
                                        options.named = false
                                        if document.format.text { options.layered = true }
                                    }
                                } label: {
                                    VStack(spacing: 7) {
                                        Image(systemName: style.symbol).font(.system(size: 17))
                                        Text(style == .hidden && (document.format.text || options.layered == true)
                                             ? "No label" : style.title).font(.label(12))
                                    }
                                    .foregroundStyle(active ? Color.sea : .muted)
                                    .frame(maxWidth: .infinity, minHeight: 63)
                                    .background(active ? Color.foam : .paper, in: .rect(cornerRadius: 10))
                                    .overlay(RoundedRectangle(cornerRadius: 10)
                                        .strokeBorder(active ? Color.sea : .hairline, lineWidth: active ? 1.5 : 1))
                                    .contentShape(.rect)
                                }.buttonStyle(.plain).accessibilityAddTraits(active ? .isSelected : [])
                            }
                        }
                        Text(note).font(.system(size: 12.5)).foregroundStyle(Color.muted).lineSpacing(2)
                            .frame(height: document.format.supportsWording ? 36 : 48, alignment: .topLeading)
                        Toggle("Print the recipient’s name on the copy", isOn: $options.named)
                            .disabled(options.style == .hidden).toggleStyle(.checkbox).font(.system(size: 13))
                    }
                    if options.layered == true && document.format.supportsWording {
                        Button { reviewWords = true } label: {
                            HStack {
                                Label("Approved wording", systemImage: "text.magnifyingglass")
                                Spacer()
                                Text(wording.map { "\($0.choices.count) contexts" } ?? "Review pairs")
                                Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold))
                            }.font(.label(12.5)).foregroundStyle(Color.sea).padding(.horizontal, 12).frame(height: 36).panel(10).contentShape(.rect)
                        }.buttonStyle(.plain)
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Kicker("Trace code").foregroundStyle(Color.sea)
                            Spacer()
                            Button("Regenerate", systemImage: "arrow.triangle.2.circlepath") { Task { await generate() } }
                                .buttonStyle(.plain).foregroundStyle(Color.sea).font(.label(12))
                        }
                        CodeStrip(code: stamp?.code ?? "").foregroundStyle(Color.sea).frame(height: 24)
                        Text(stamp?.code ?? "Generating…").font(.mono(14)).textSelection(.enabled)
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel(stamp?.code ?? "Generating trace code").id(stamp?.code)
                        Text("ML-KEM-1024   ·   256 fresh random bits per copy")
                            .font(.system(size: 12)).foregroundStyle(Color.muted)
                    }.padding(14).panel(12)
                    Spacer(minLength: 0)
                }.frame(width: 409)
            }
            .padding(25).disabled(processing)
            Divider()
            HStack(spacing: 16) {
                if processing { ProgressView().controlSize(.small) }
                Text(processing ? progress : (errorMessage ?? (workspace.demo
                    ? "Sample vault. Trace records disappear when you leave."
                    : "One unique, readable file per recipient.")))
                    .font(.system(size: 13)).foregroundStyle(errorMessage == nil ? Color.muted : .amber).lineLimit(3)
                Spacer()
                Button(names.count > 1 ? "Export \(names.count) copies…" : "Export copy…",
                       systemImage: "square.and.arrow.down") { export() }
                    .buttonStyle(.action).disabled(processing || names.isEmpty || stamp == nil ||
                        (options.layered == true && verified != previewMark))
            }.padding(.horizontal, 26).frame(height: 76)
        }
        .frame(width: 915, height: 660)
        .background(Color.canvas).foregroundStyle(Color.ink).tint(Color.sea)
        .interactiveDismissDisabled(processing)
        .sheet(isPresented: $reviewWords) { WordingSheet(document: document, approved: $wording) }
        .onChange(of: wording) { verified = nil }
        .task {
            if workspace.demo && recipients.isEmpty && document.name == "Northline · Field report.pdf" {
                recipients = "Harbor East\nHarbor West"
                options = Options(style: .tiled, named: true, layered: true)
            }
            typing = true
            await generate()
        }
    }

    private func generate() async {
        do { stamp = try await workspace.vault?.stamp() }
        catch { errorMessage = error.localizedDescription }
    }

    private func export() {
        guard let vault = workspace.vault, let stamp else { return }
        let batch = names
        do {
            for name in batch { _ = try checkedName(name) }
            guard Set(batch).count == batch.count else { throw Problem("Remove repeated names before exporting.") }
        } catch { errorMessage = error.localizedDescription; return }
        guard let folder = workspace.chooseFolder() else { return }
        errorMessage = nil
        processing = true
        Task {
            defer { processing = false }
            var issued = 0
            do {
                for (index, name) in batch.enumerated() {
                    progress = "Creating copy \(index + 1) of \(batch.count)…"
                    let receipt = try await vault.issue(document, to: name, options: options,
                                                        stamp: index == 0 ? stamp : nil, wording: wording)
                    issued += 1
                    let url = folder.appending(path: receipt.filename)
                    try await vault.export(receipt, to: url)
                    workspace.exports[receipt.id] = url
                }
                workspace.library = try await vault.library()
                workspace.navigate(.issued)
                dismiss()
            } catch {
                if issued > 0 {
                    if let updated = try? await vault.library() { workspace.library = updated }
                    workspace.navigate(.issued)
                    dismiss()
                    workspace.failure = "\(issued) copies saved in Issued copies. Export stopped. " + error.localizedDescription
                } else {
                    errorMessage = error.localizedDescription
                    await generate()
                }
            }
        }
    }
}
