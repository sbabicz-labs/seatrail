import SwiftUI

extension Vault {
    func preview(_ document: Document, mark: Mark?, stamp: Stamp?, wording: Wording? = nil) throws -> (CGImage?, String?, RecoveryReport?) {
        let source: Codec
        var report: RecoveryReport?
        var order = [Data]()
        if let mark, let stamp {
            let (copy, _, evidence) = try render(document, mark: mark, stamp: stamp, wording: wording)
            source = copy
            report = evidence.map { $0.compare($0) }
            order = evidence?.order ?? []
            if let wording, document.format == .docx, let choices = evidence?.wording {
                let changed = Set(choices.filter(\.changed).map(\.original))
                let lines = wording.sites.filter { changed.contains($0.choice.original) }
                    .map { "\($0.left) \($0.replacement) \($0.right)" }
                return (nil, lines.joined(separator: "\n\n"), report)
            }
        } else {
            source = try original(document)
        }
        var image: CGImage?
        if source.format == .pdf { image = try Paper(source.data).raster(longest: 1250) }
        else if source.format.image { image = try Picture(source.data).image }
        return (image, try source.excerpt(order: order), report)
    }
}

struct PreviewPane: View {
    let document: Document
    var mark: Mark?
    var stamp: Stamp?
    var wording: Wording?
    var onVerified: ((Mark) -> Void)?
    @Environment(Workspace.self) private var workspace
    @State private var image: CGImage?
    @State private var excerpt: String?
    @State private var report: RecoveryReport?
    @State private var failure: String?
    @State private var zoomed = false
    @State private var pending = false

    private var visual: Bool { document.format.image || document.format == .pdf || mark?.options.printPDF == true }
    private var title: String {
        if mark?.options.printPDF == true { return "Print PDF · first page" }
        if document.format == .docx && wording != nil { return "New wording · first copy" }
        if mark?.options.shuffleList == true { return "Shuffled list" }
        if document.format.text { return mark == nil ? "Text excerpt" : "Copy excerpt" }
        if !visual { return mark == nil ? document.format.rawValue.uppercased() : "Mark preview" }
        return mark == nil ? "Original" : "Copy preview"
    }

    var body: some View {
        ZStack {
            Color(day: 0xE8ECE8, night: 0x111C1D)
            if let failure {
                Label(failure, systemImage: "info.circle").font(.system(size: 13))
                    .foregroundStyle(Color.muted).padding(25)
            } else if let image {
                Image(decorative: image, scale: 1).resizable().scaledToFit()
                    .shadow(color: .black.opacity(0.19), radius: 8, y: 4).padding(27)
                    .accessibilityLabel(document.name)
            } else if let excerpt {
                ScrollView {
                    Text(verbatim: excerpt).font(.system(size: 14, design: .serif)).lineSpacing(4)
                        .frame(maxWidth: .infinity, alignment: .topLeading)
                }
                .id(mark?.code).scrollBounceBehavior(.basedOnSize)
                .padding(.horizontal, 20).padding(.top, 38).padding(.bottom, report == nil ? 14 : 56)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .background(Color.paper, in: .rect(cornerRadius: 6)).padding(11)
            } else if !visual {
                VStack(spacing: 14) {
                    FileGlyph(format: document.format).scaleEffect(1.45).padding(13)
                    Text(document.name).font(.label(14)).lineLimit(2).multilineTextAlignment(.center)
                    if let mark {
                        if mark.options.style == .hidden {
                            Label("No recipient label", systemImage: "eye.slash").font(.label(12))
                        } else {
                            Text(mark.label).font(.mono(11)).lineLimit(3).multilineTextAlignment(.center)
                                .foregroundStyle(Color.ink).padding(10).panel(8)
                        }
                    }
                }.padding(18)
            }
            if pending { ProgressView().controlSize(.small).padding(10).background(.regularMaterial, in: .circle) }
        }
        .clipShape(.rect(cornerRadius: 11))
        .overlay(alignment: .topLeading) {
            Text(title).font(.label(11)).foregroundStyle(Color.ink).padding(.horizontal, 9).padding(.vertical, 5)
                .background(Color.paper.opacity(0.96), in: .capsule).padding(10)
        }
        .overlay(alignment: .bottomLeading) {
            if let report, !pending, failure == nil {
                Label(mark?.options.printPDF == true ? "Print layers verified" : report.description,
                      systemImage: "checkmark.circle.fill")
                    .font(.label(11)).foregroundStyle(Color.sea).lineLimit(2)
                    .padding(.horizontal, 10).padding(.vertical, 6)
                    .background(Color.paper.opacity(0.96), in: .rect(cornerRadius: 10))
                    .padding(10).padding(.trailing, 35)
                    .help(report.description).accessibilityLabel("Verified marks. \(report.description)")
            }
        }
        .overlay(alignment: .bottomTrailing) {
            if image != nil {
                Button("Enlarge", systemImage: "arrow.up.left.and.arrow.down.right") { zoomed = true }
                    .labelStyle(.iconOnly).font(.system(size: 12, weight: .semibold)).buttonStyle(.plain)
                    .padding(8).background(Color.paper.opacity(0.96), in: .circle).padding(9)
                    .help("Enlarge first page")
            }
        }
        .task(id: mark) {
            guard let vault = workspace.vault else { return }
            guard visual || document.format.text || mark?.options.layered == true else {
                pending = false
                failure = nil
                report = nil
                return
            }
            pending = true
            failure = nil
            do {
                if mark != nil { try await Task.sleep(for: .milliseconds(170)) }
                let preview = try await vault.preview(document, mark: mark, stamp: stamp, wording: wording)
                try Task.checkCancellation()
                (image, excerpt, report) = preview
                if let mark, report != nil { onVerified?(mark) }
            } catch is CancellationError { return }
            catch { if !Task.isCancelled { failure = error.localizedDescription; image = nil } }
            pending = false
        }
        .sheet(isPresented: $zoomed) {
            if let image {
                VStack {
                    Image(decorative: image, scale: 1).resizable().scaledToFit()
                    if let report { Text(report.description).font(.label(12)).foregroundStyle(Color.sea) }
                    Button("Done") { zoomed = false }.buttonStyle(.small).keyboardShortcut(.defaultAction)
                }.padding(20).frame(width: 770, height: 650).background(Color.canvas)
            }
        }
    }
}
