import SwiftUI

struct CopiesView: View {
    let library: Library
    @Environment(Workspace.self) private var workspace
    @State private var removing: Receipt?
    private var results: [Receipt] {
        let search = workspace.query
        return library.receipts.filter {
            search.isEmpty || $0.document.name.localizedCaseInsensitiveContains(search)
                || $0.mark.recipient.localizedCaseInsensitiveContains(search)
                || $0.id.localizedCaseInsensitiveContains(search)
        }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            SearchBox(hint: "Search by recipient, document or code")
            if library.receipts.isEmpty {
                ContentUnavailableView {
                    Label("No copies yet", systemImage: "doc.on.doc")
                } description: {
                    Text("Pick a document, then choose Create copies.")
                } actions: {
                    Button("Go to documents") { workspace.navigate(.library) }.buttonStyle(.action)
                }
            } else if results.isEmpty {
                ContentUnavailableView.search(text: workspace.query)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 10) {
                        ForEach(results) { receipt in
                            HStack(spacing: 15) {
                                FileGlyph(format: receipt.document.format.output)
                                VStack(alignment: .leading, spacing: 6) {
                                    Text(receipt.mark.recipient).font(.label(15)).lineLimit(1)
                                    Text(receipt.document.name).font(.system(size: 13))
                                        .foregroundStyle(Color.muted).truncationMode(.middle).lineLimit(1)
                                }.frame(maxWidth: .infinity, alignment: .leading)
                                VStack(alignment: .leading, spacing: 6) {
                                    Text(receipt.id).font(.mono(11.5)).textSelection(.enabled)
                                    Text(receipt.mark.options.caption + "  ·  " +
                                         receipt.issued.formatted(date: .abbreviated, time: .shortened))
                                        .font(.system(size: 12)).foregroundStyle(Color.muted)
                                        .help(receipt.recovery?.description ?? receipt.mark.options.caption)
                                }.frame(width: 240, alignment: .leading)
                                if let saved = workspace.exports[receipt.id] {
                                    ShareLink(item: saved) {
                                        Label("Share", systemImage: "square.and.arrow.up")
                                    }.buttonStyle(.small).frame(width: 96)
                                } else {
                                    Button("Export", systemImage: "arrow.down.to.line") { workspace.export(receipt) }
                                        .buttonStyle(.small).frame(width: 96)
                                }
                                Menu {
                                    if let saved = workspace.exports[receipt.id] {
                                        Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([saved]) }
                                        Button("Export again…") { workspace.export(receipt) }
                                    }
                                    Button("Look up trace") { workspace.trace(receipt.id) }
                                    Button("Copy trace code") {
                                        NSPasteboard.general.clearContents()
                                        NSPasteboard.general.setString(receipt.id, forType: .string)
                                    }
                                    Divider()
                                    Button("Forget this copy…", role: .destructive) { removing = receipt }
                                } label: { Image(systemName: "ellipsis") }
                                    .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                                    .accessibilityLabel("Copy actions")
                            }.padding(17).panel(13)
                        }
                    }
                }.scrollBounceBehavior(.basedOnSize)
            }
        }
        .alert("Forget this copy?", isPresented: Binding(get: { removing != nil },
                set: { if !$0 { removing = nil } }), presenting: removing) { receipt in
            Button("Cancel", role: .cancel) {}
            Button("Forget copy", role: .destructive) {
                guard let vault = workspace.vault else { return }
                workspace.perform("Removing record") {
                    try await vault.remove(receipt)
                    workspace.exports[receipt.id] = nil
                    workspace.finding = nil
                    workspace.library = try await vault.library()
                }
            }
        } message: { _ in
            Text("This deletes the local copy and its signed trace record. You’ll lose the recipient match. Files already exported stay where they are.")
        }
    }
}

struct TraceView: View {
    @Environment(Workspace.self) private var workspace
    @State private var code = ""

    var body: some View {
        HStack(alignment: .top, spacing: 20) {
            VStack(spacing: 15) {
                DropPanel(tracing: true)
                VStack(alignment: .leading, spacing: 12) {
                    Button("Trace copied text", systemImage: "doc.on.clipboard") {
                        workspace.traceCopiedText()
                    }.buttonStyle(.small).help("Check the text on the clipboard once. Nothing is saved.")
                    Text("Or enter a code or page seal").font(.label(14))
                    HStack(spacing: 8) {
                        TextField("ST-… or SLV1-…", text: $code)
                            .font(.mono(12.5)).textFieldStyle(.plain).padding(9)
                            .background(Color.canvas, in: .rect(cornerRadius: 8))
                            .onSubmit { workspace.trace(code) }
                        Button("Look up") { workspace.trace(code) }.buttonStyle(.small).disabled(code.isEmpty)
                    }
                }.padding(18).panel()
            }
            .frame(maxWidth: .infinity)
            .frame(minWidth: 330)
            if let finding = workspace.finding {
                ResultPane(finding: finding, filename: workspace.tracedName)
            } else {
                VStack(alignment: .leading, spacing: 14) {
                    Kicker("How to read a trace").foregroundStyle(Color.sea)
                    TraceLegend(symbol: "checkmark.seal", title: "Exact copy",
                        detail: "The file’s SHA-256 matches a signed record. Renaming a file won’t change this match.")
                    Divider()
                    TraceLegend(symbol: "text.viewfinder", title: "Trace code",
                        detail: "A code can survive edits or be copied into another file.")
                    Divider()
                    TraceLegend(symbol: "square.3.layers.3d", title: "Layered recovery",
                        detail: "Look for a page seal, Office identifier or spacing pattern. For excerpts, copy several paragraphs with the original spaces.")
                    Divider()
                    TraceLegend(symbol: "person.2", title: "What the record proves",
                        detail: "A match identifies the assigned copy. Check other evidence before drawing conclusions about a leak.")
                    Spacer(minLength: 0)
                }
                .padding(25).frame(maxWidth: .infinity, alignment: .topLeading).panel()
            }
        }.frame(maxHeight: .infinity)
    }
}

struct TraceLegend: View {
    let symbol: String
    let title: String
    let detail: String
    var body: some View {
        HStack(alignment: .top, spacing: 13) {
            Image(systemName: symbol).font(.system(size: 19)).foregroundStyle(Color.sea).frame(width: 25)
            VStack(alignment: .leading, spacing: 6) {
                Text(title).font(.label(15))
                Text(detail).font(.system(size: 13.5)).lineSpacing(3).foregroundStyle(Color.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

struct ResultPane: View {
    let finding: Finding
    let filename: String
    private var exact: Bool { finding.matches.count == 1 && finding.matches[0].exact }
    private var explanation: String {
        if finding.matches.count + finding.unknown.count > 1 {
            return "Conflicting marks. Review all records. No single recipient can be inferred."
        }
        if exact { return "The file matches the issued copy byte for byte. The record cannot establish who disclosed it." }
        if finding.matches.first?.recovery != nil {
            return "Recovery marks match this issued copy. Marks can be moved or mixed. Verify the source before drawing conclusions."
        }
        if !finding.matches.isEmpty { return "Only the code matches. An edited or transplanted mark cannot establish who shared a file." }
        if !finding.unknown.isEmpty { return "No record in this vault matches the recovered code." }
        if finding.original != nil { return "This file matches a library original. No recipient was identified." }
        return "No matching marks. Try a longer passage, another page or the original file."
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Image(systemName: exact ? "checkmark.seal.fill" : "viewfinder.circle")
                    .font(.system(size: 34)).foregroundStyle(exact ? Color.sea : .amber)
                Text(finding.title).font(.display(25)).tracking(-0.5)
                Text(filename).font(.system(size: 13)).foregroundStyle(Color.muted).lineLimit(1).truncationMode(.middle)
                Text(explanation).font(.system(size: 13.5)).lineSpacing(3)
                    .padding(13).frame(maxWidth: .infinity, alignment: .leading)
                    .background(exact ? Color.foam : .amber.opacity(0.09), in: .rect(cornerRadius: 10))
                ForEach(finding.matches) { match in
                    let copy = match.receipt
                    Divider().padding(.vertical, 3)
                    Kicker("Assigned to").foregroundStyle(Color.muted)
                    Text(copy.mark.recipient).font(.system(size: 21, weight: .semibold)).textSelection(.enabled)
                    Text(copy.document.name).font(.label(14)).textSelection(.enabled)
                    Text(copy.issued.formatted(date: .long, time: .shortened))
                        .font(.system(size: 13)).foregroundStyle(Color.muted)
                    if let report = match.recovery {
                        let detail = (match.codeMatched == true ? "Trace code · " : "") + report.description
                        Label(detail, systemImage: "square.3.layers.3d")
                            .font(.label(12)).lineSpacing(2).foregroundStyle(Color.sea)
                            .padding(10).frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color.foam, in: .rect(cornerRadius: 9))
                    }
                    CodeStrip(code: copy.id).frame(height: 27).foregroundStyle(Color.sea)
                    Text(copy.id).font(.mono(12)).textSelection(.enabled)
                    Label("Signed record verified", systemImage: "checkmark.shield")
                        .foregroundStyle(Color.sea).font(.label(12.5))
                }
                ForEach(finding.unknown.sorted(), id: \.self) { unknown in
                    Text(unknown).font(.mono()).foregroundStyle(Color.amber).textSelection(.enabled)
                }
            }
            .padding(24).frame(maxWidth: .infinity, alignment: .leading)
        }.frame(maxWidth: .infinity).panel()
    }
}

struct KeysView: View {
    let library: Library
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack(spacing: 20) {
                    VStack(alignment: .leading, spacing: 12) {
                        Kicker("Public key fingerprint").foregroundStyle(Color.lime)
                        Text(library.mode.title).font(.display(25)).foregroundStyle(.white)
                        CodeStrip(code: library.fingerprint).frame(width: 334, height: 34).foregroundStyle(Color.lime)
                        Text(library.fingerprint.prefix(32) + "\n" + library.fingerprint.suffix(32))
                            .font(.mono(13)).lineSpacing(4).foregroundStyle(.white).textSelection(.enabled)
                    }
                    Spacer(minLength: 0)
                    Engraving().frame(maxWidth: 240, maxHeight: 185)
                }.padding(.horizontal, 26).padding(.vertical, 14).background(Color.pine, in: .rect(cornerRadius: 18))
                VStack(alignment: .leading, spacing: 19) {
                    TraceLegend(symbol: "dice", title: "Fresh randomness for every copy",
                        detail: "Each trace uses a new ML-KEM-1024 encapsulation and 256 random bits from macOS. HKDF-SHA-256 produces a 96-bit public code. Regenerate it before exporting if needed.")
                    Divider()
                    TraceLegend(symbol: "signature", title: "Signed issuance records",
                        detail: "ML-DSA-87 signs the recipient, file hashes, mark details and time in your vault. Copies contain the marks and any name you choose to print.")
                    Divider()
                    TraceLegend(symbol: "externaldrive.badge.checkmark", title: "Encrypted storage on this Mac",
                        detail: "SQLite stores originals, marked copies and records using AES-256-GCM. Back up this Mac and its login keychain. Device-bound keys and PIV keys require the original hardware.")
                }.padding(23).panel()
            }
        }.scrollBounceBehavior(.basedOnSize)
    }
}
