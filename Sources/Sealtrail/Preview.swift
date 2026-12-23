import SwiftUI

extension Vault {
    func preview(_ document: Document, mark: Mark?) throws -> CGImage? {
        let source = try original(document)
        guard document.format == .pdf || document.format.image else { return nil }
        let bytes = try mark.map { try source.marked($0) } ?? source.data
        return try document.format == .pdf ? Paper(bytes).raster(longest: 1250) : Picture(bytes).image
    }
}

struct PreviewPane: View {
    let document: Document
    var mark: Mark?
    @Environment(Workspace.self) private var workspace
    @State private var image: CGImage?
    @State private var failure: String?
    @State private var zoomed = false
    @State private var pending = false

    private var visual: Bool { document.format.image || document.format == .pdf }
    private var title: String {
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
            } else if !visual {
                VStack(spacing: 14) {
                    FileGlyph(format: document.format).scaleEffect(1.45).padding(13)
                    Text(document.name).font(.label(14)).lineLimit(2).multilineTextAlignment(.center)
                    if let mark {
                        if mark.options.style == .hidden {
                            Label("No visible text added", systemImage: "eye.slash").font(.label(12))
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
        .overlay(alignment: .bottomTrailing) {
            if image != nil {
                Button("Enlarge", systemImage: "arrow.up.left.and.arrow.down.right") { zoomed = true }
                    .labelStyle(.iconOnly).font(.system(size: 12, weight: .semibold)).buttonStyle(.plain)
                    .padding(8).background(Color.paper.opacity(0.96), in: .circle).padding(9)
                    .help("Enlarge first page")
            }
        }
        .task(id: mark) {
            guard visual, let vault = workspace.vault else { return }
            pending = true
            failure = nil
            do {
                if mark != nil { try await Task.sleep(for: .milliseconds(170)) }
                let preview = try await vault.preview(document, mark: mark)
                try Task.checkCancellation()
                image = preview
            } catch is CancellationError { return }
            catch { if !Task.isCancelled { failure = error.localizedDescription; image = nil } }
            pending = false
        }
        .sheet(isPresented: $zoomed) {
            if let image {
                VStack {
                    Image(decorative: image, scale: 1).resizable().scaledToFit()
                    Button("Done") { zoomed = false }.buttonStyle(.small).keyboardShortcut(.defaultAction)
                }.padding(20).frame(width: 770, height: 650).background(Color.canvas)
            }
        }
    }
}
