import SwiftUI

struct FileGlyph: View {
    let format: Format
    private var accent: Color {
        switch format {
        case .pdf: Color(rgb: 0xC44B3E)
        case .docx: Color(rgb: 0x315FAF)
        case .pptx: Color(rgb: 0xBF611F)
        case .xlsx: Color(rgb: 0x08765A)
        case .txt, .md, .rtf: Color(rgb: 0x5C6D7B)
        default: Color(rgb: 0x7158BC)
        }
    }
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 10).fill(accent.opacity(0.12))
            if format.image {
                Image(systemName: "photo").font(.system(size: 19)).foregroundStyle(accent)
            } else {
                Image(systemName: "doc").font(.system(size: 23)).foregroundStyle(accent)
                Text(format.rawValue.uppercased()).font(.system(size: 8, weight: .bold))
                    .padding(.horizontal, 3).padding(.vertical, 1).foregroundStyle(.white)
                    .background(accent, in: .rect(cornerRadius: 2)).offset(y: 4)
            }
        }.frame(width: 40, height: 43).accessibilityHidden(true)
    }
}

struct SearchBox: View {
    let hint: String
    @Environment(Workspace.self) private var workspace
    @FocusState private var focus: Bool
    var body: some View {
        @Bindable var workspace = workspace
        HStack(spacing: 9) {
            Image(systemName: "magnifyingglass").foregroundStyle(Color.muted)
            TextField(hint, text: $workspace.query).textFieldStyle(.plain).font(.system(size: 14)).focused($focus)
            if !workspace.query.isEmpty {
                Button("Clear search", systemImage: "xmark.circle.fill") { workspace.query = "" }
                    .buttonStyle(.plain).labelStyle(.iconOnly).foregroundStyle(Color.muted)
            }
        }
        .padding(.horizontal, 14).frame(height: 41).panel(11)
        .overlay { if focus { RoundedRectangle(cornerRadius: 11).stroke(Color.sea, lineWidth: 1.5) } }
        .background {
            Button("Find") { focus = true }.keyboardShortcut("f").hidden()
        }
    }
}

struct DropPanel: View {
    var tracing = false
    @Environment(Workspace.self) private var workspace
    @State private var targeted = false

    var body: some View {
        VStack(spacing: 16) {
            ZStack {
                Circle().fill(Color.foam).frame(width: 86, height: 86)
                Image(systemName: tracing ? "viewfinder" : "doc.badge.plus")
                    .font(.system(size: 34, weight: .medium)).foregroundStyle(Color.sea)
            }
            Text(tracing ? "Drop a recovered file" : "Drop your documents here")
                .font(.display(25)).tracking(-0.55)
            Text(tracing ? "Try a document, image or screenshot.\nThe file stays on this Mac."
                         : "PDF, Word, Excel, PowerPoint, images and text.\nOriginal files stay untouched.")
                .font(.system(size: 14)).multilineTextAlignment(.center).lineSpacing(4).foregroundStyle(Color.muted)
            Button(tracing ? "Choose a file" : "Choose documents", systemImage: "folder") {
                workspace.choose(tracing: tracing)
            }.buttonStyle(.action).padding(.top, 4)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(targeted ? Color.foam : .paper, in: .rect(cornerRadius: 18))
        .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(targeted ? Color.sea : Color.muted.opacity(0.42),
            style: StrokeStyle(lineWidth: targeted ? 2 : 1.3, dash: [6, 5])))
        .dropDestination(for: URL.self) { urls, _ in
            workspace.accept(urls, tracing: tracing)
            return !urls.isEmpty
        } isTargeted: { targeted = $0 }
    }
}

struct DocumentsView: View {
    let library: Library
    @Environment(Workspace.self) private var workspace
    @State private var targeted = false
    private var documents: [Document] {
        library.documents.filter { workspace.query.isEmpty || $0.name.localizedCaseInsensitiveContains(workspace.query) }
    }

    var body: some View {
        if library.documents.isEmpty {
            DropPanel()
        } else {
            HStack(alignment: .top, spacing: 21) {
                VStack(spacing: 15) {
                    SearchBox(hint: "Search documents")
                    if documents.isEmpty {
                        ContentUnavailableView.search(text: workspace.query)
                    } else {
                        ScrollView {
                            LazyVStack(spacing: 8) {
                                ForEach(documents) { document in row(document) }
                            }
                        }
                        .scrollBounceBehavior(.basedOnSize)
                    }
                    HStack(spacing: 7) {
                        Image(systemName: "arrow.down.doc")
                        Text("Drop files here to add them")
                    }.font(.system(size: 12)).foregroundStyle(Color.muted).padding(.bottom, 6)
                }.frame(minWidth: 285, maxWidth: 440)
                if let doc = current {
                    Inspector(document: doc, issued: library.receipts.filter { $0.document.id == doc.id })
                        .id(doc.id)
                }
            }
            .frame(maxHeight: .infinity)
            .overlay {
                if targeted {
                    RoundedRectangle(cornerRadius: 15).fill(Color.foam.opacity(0.86))
                        .overlay(Text("Add to library").font(.display(25))).allowsHitTesting(false)
                }
            }
            .dropDestination(for: URL.self) { urls, _ in
                workspace.accept(urls)
                return !urls.isEmpty
            } isTargeted: { targeted = $0 }
        }
    }

    private var current: Document? {
        documents.first { $0.id == workspace.selectedID } ?? documents.first
    }

    private func row(_ document: Document) -> some View {
        let active = current?.id == document.id
        let count = library.receipts.filter { $0.document.id == document.id }.count
        return Button { workspace.selectedID = document.id } label: {
            HStack(spacing: 12) {
                FileGlyph(format: document.format)
                VStack(alignment: .leading, spacing: 6) {
                    Text(document.name).font(.label(14)).lineLimit(1).truncationMode(.middle)
                    Text(document.size.formatted(.byteCount(style: .file)) + "   ·   " +
                        (count == 1 ? "1 copy" : "\(count) copies"))
                        .foregroundStyle(Color.muted).font(.system(size: 12.5))
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(active ? Color.sea : .muted)
            }
            .padding(14).frame(maxWidth: .infinity, alignment: .leading)
            .background(active ? Color.foam : .paper, in: .rect(cornerRadius: 13))
            .overlay(RoundedRectangle(cornerRadius: 13)
                .strokeBorder(active ? Color.sea : .hairline, lineWidth: active ? 1.35 : 1))
            .contentShape(.rect)
        }
        .buttonStyle(.plain).accessibilityAddTraits(active ? .isSelected : [])
        .help(document.name)
        .contextMenu { Button("Create copies…") { workspace.compose = document } }
    }
}

struct Inspector: View {
    let document: Document
    let issued: [Receipt]
    @Environment(Workspace.self) private var workspace
    @State private var confirming = false

    var body: some View {
        VStack(alignment: .leading, spacing: 17) {
            PreviewPane(document: document)
                .frame(maxWidth: .infinity, maxHeight: .infinity).layoutPriority(1)
            HStack {
                VStack(alignment: .leading, spacing: 7) {
                    Text(document.name).font(.label(18)).lineLimit(1).truncationMode(.middle)
                    Text("Added " + document.added.formatted(date: .abbreviated, time: .omitted)
                        + "   ·   " + document.size.formatted(.byteCount(style: .file)))
                        .foregroundStyle(Color.muted).font(.system(size: 13))
                }
                Spacer()
                Menu {
                    Button("Copy SHA-256") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(document.digest.hex, forType: .string)
                    }
                    Button("Remove original…", role: .destructive) { confirming = true }
                } label: { Image(systemName: "ellipsis.circle") }
                    .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().accessibilityLabel("Document actions")
            }
            Button { workspace.compose = document } label: {
                Label("Create copies", systemImage: "plus.square.on.square").frame(maxWidth: .infinity)
            }
            .buttonStyle(.action).keyboardShortcut("n")
            Divider()
            HStack {
                Kicker("Issued copies").foregroundStyle(Color.muted)
                Spacer()
                if !issued.isEmpty {
                    Button("View all") { workspace.navigate(.issued); workspace.query = document.name }
                        .buttonStyle(.plain).font(.label(12)).foregroundStyle(Color.sea)
                }
            }
            if issued.isEmpty {
                Text("No copies issued yet.").foregroundStyle(Color.muted)
            } else {
                ForEach(issued.prefix(2)) { copy in
                    HStack {
                        Image(systemName: "person.crop.circle").foregroundStyle(Color.sea)
                        Text(copy.mark.recipient).font(.label(13)).lineLimit(1)
                        Spacer()
                        Text(copy.mark.options.style.title).font(.system(size: 12.5)).foregroundStyle(Color.muted)
                    }
                }
            }
        }.padding(21).frame(minWidth: 326, maxWidth: .infinity, maxHeight: .infinity).panel()
            .alert("Remove this original?", isPresented: $confirming) {
                Button("Cancel", role: .cancel) {}
                Button("Remove", role: .destructive) { workspace.remove(document) }
            } message: {
                Text("This removes the library original. Issued copies and their trace records remain available.")
            }
    }
}
