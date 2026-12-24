import SwiftUI
import UniformTypeIdentifiers

enum SectionID: String, Identifiable, CaseIterable {
    case library = "Documents"
    case issued = "Issued copies"
    case trace = "Trace a copy"
    case keys = "Keys & security"

    var id: Self { self }
    var symbol: String {
        switch self {
        case .library: "folder"
        case .issued: "doc.on.doc"
        case .trace: "viewfinder"
        case .keys: "key.horizontal"
        }
    }
}

extension Workspace {
    func navigate(_ destination: SectionID) {
        page = destination
        query = ""
    }

    func choose(tracing: Bool = false) {
        let panel = NSOpenPanel()
        panel.title = tracing ? "Trace a copy" : "Add documents"
        panel.prompt = tracing ? "Trace" : "Add to vault"
        panel.allowsMultipleSelection = !tracing
        panel.canChooseDirectories = false
        if !tracing {
            panel.allowedContentTypes = Format.allCases.compactMap { UTType(filenameExtension: $0.rawValue) }
        }
        guard panel.runModal() == .OK else { return }
        accept(panel.urls, tracing: tracing)
    }

    func accept(_ urls: [URL], tracing: Bool = false) {
        guard let vault, let url = urls.first else { return }
        if tracing {
            finding = nil
            tracedName = url.lastPathComponent
            navigate(.trace)
            perform("Checking the file and signed records") {
                self.finding = try await vault.trace(url: url)
            }
        } else {
            perform("Adding documents") {
                var errors = [String]()
                var lastID: String?
                for file in urls {
                    do { lastID = try await vault.add(url: file).id }
                    catch { errors.append(file.lastPathComponent + " — " + error.localizedDescription) }
                }
                self.library = try await vault.library()
                self.selectedID = lastID ?? self.selectedID
                self.navigate(.library)
                if !errors.isEmpty { throw Problem(errors.prefix(5).joined(separator: "\n")) }
            }
        }
    }

    func trace(_ text: String) {
        guard let vault else { return }
        finding = nil
        tracedName = "Manual lookup"
        navigate(.trace)
        perform("Verifying trace") { self.finding = try await vault.trace(code: text) }
    }

    func traceCopiedText() {
        guard let vault else { return }
        finding = nil
        tracedName = "Copied text"
        guard let text = NSPasteboard.general.string(forType: .string), !text.isEmpty else {
            failure = "Copy a passage of text, then try again."
            return
        }
        perform("Checking the excerpt") {
            guard text.utf8.count <= Codec.textLimit else { throw Problem.tooLarge }
            self.finding = try await vault.trace(excerpt: Data(text.utf8))
        }
    }

    func chooseFolder() -> URL? {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.prompt = "Export here"
        panel.message = "Choose where to save the readable copies. Existing files are never replaced."
        return panel.runModal() == .OK ? panel.url : nil
    }

    func export(_ receipt: Receipt) {
        guard let vault, let folder = chooseFolder() else { return }
        perform("Exporting the copy") {
            let url = folder.appending(path: receipt.filename)
            try await vault.export(receipt, to: url)
            self.exports[receipt.id] = url
        }
    }

    func remove(_ document: Document) {
        guard let vault else { return }
        perform("Removing document") {
            try await vault.remove(document)
            self.library = try await vault.library()
            self.selectedID = self.library?.documents.first?.id
        }
    }

    func reload() {
        guard let vault else { return }
        perform("Refreshing your library") {
            self.library = try await vault.library()
        }
    }
}

struct Shell: View {
    let library: Library
    @Environment(Workspace.self) private var workspace

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            VStack(alignment: .leading, spacing: 23) {
                header
                switch workspace.page {
                case .library: DocumentsView(library: library)
                case .issued: CopiesView(library: library)
                case .trace: TraceView()
                case .keys: KeysView(library: library)
                }
            }.padding(.horizontal, 30).padding(.top, 40).padding(.bottom, 28)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .foregroundStyle(Color.ink)
        .background(Color.canvas)
        .ignoresSafeArea()
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 0) {
            Brand().padding(.leading, 9).padding(.bottom, 45)
            Kicker("Workspace").foregroundStyle(.white.opacity(0.6)).padding(.leading, 14).padding(.bottom, 13)
            ForEach(SectionID.allCases) { tab in
                let active = tab == workspace.page
                Button { workspace.navigate(tab) } label: {
                    HStack(spacing: 11) {
                        Image(systemName: tab.symbol).font(.system(size: 16, weight: .medium)).frame(width: 20)
                        Text(tab.rawValue).font(.system(size: 14, weight: active ? .semibold : .medium))
                        Spacer(minLength: 2)
                        if tab == .library || tab == .issued {
                            Text("\(tab == .library ? library.documents.count : library.receipts.count)")
                                .font(.mono(11)).opacity(0.75)
                        }
                    }
                    .padding(.horizontal, 13).frame(height: 44)
                    .foregroundStyle(active ? Color.lime : .white.opacity(0.90))
                    .background(active ? Color.white.opacity(0.115) : .clear, in: .rect(cornerRadius: 11))
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(active ? .isSelected : [])
                .padding(.bottom, 4)
            }
            Spacer()
            if workspace.demo {
                VStack(alignment: .leading, spacing: 7) {
                    Label("Sample vault", systemImage: "sparkles").font(.label(13)).foregroundStyle(Color.lime)
                    Text("Records disappear when you leave this workspace.")
                        .font(.system(size: 12.5)).lineSpacing(2).foregroundStyle(.white.opacity(0.8))
                }.padding(14).frame(maxWidth: .infinity, alignment: .leading)
                    .background(.white.opacity(0.08), in: .rect(cornerRadius: 13)).padding(.bottom, 15)
            }
            Divider().overlay(.white.opacity(0.15))
            HStack(spacing: 12) {
                Image(systemName: library.mode.symbol).font(.system(size: 19)).foregroundStyle(Color.lime)
                VStack(alignment: .leading, spacing: 4) {
                    Text(workspace.demo ? "In memory" : library.mode.title).font(.label(12))
                    Text("Local only").font(.system(size: 12)).foregroundStyle(.white.opacity(0.7))
                }
                Spacer()
                Button { workspace.lock() } label: {
                    Image(systemName: workspace.demo ? "rectangle.portrait.and.arrow.right" : "lock")
                        .frame(width: 28, height: 32).contentShape(.rect)
                }.buttonStyle(.plain).help(workspace.demo ? "Leave sample vault" : "Lock vault")
                    .accessibilityLabel(workspace.demo ? "Leave sample vault" : "Lock vault")
                    .keyboardShortcut("l", modifiers: .command)
            }
            .foregroundStyle(.white).padding(.top, 18).padding(.horizontal, 9)
        }
        .padding(.horizontal, 14).padding(.top, 46).padding(.bottom, 26)
        .frame(width: 218).frame(maxHeight: .infinity)
        .background(LinearGradient(colors: [.pine, Color(rgb: 0x0A2928)], startPoint: .top, endPoint: .bottom))
    }

    private var header: some View {
        HStack(alignment: .center) {
            Text(workspace.page.rawValue).font(.display(34)).tracking(-0.9)
            Spacer()
            switch workspace.page {
            case .library, .issued:
                Button("Refresh library", systemImage: "arrow.clockwise") { workspace.reload() }
                    .labelStyle(.iconOnly).buttonStyle(.plain).font(.system(size: 15))
                    .padding(.trailing, 12).help("Refresh from disk").keyboardShortcut("r")
                if workspace.page == .library {
                    Button("Add documents", systemImage: "plus") { workspace.choose() }
                        .buttonStyle(.action).keyboardShortcut("o")
                } else {
                    Button("Trace a copy", systemImage: "viewfinder") { workspace.navigate(.trace) }.buttonStyle(.action)
                }
            case .keys:
                Button(workspace.demo ? "Leave sample vault" : "Lock vault", systemImage: "lock") { workspace.lock() }
                    .buttonStyle(.quiet)
            case .trace:
                Label("Checked locally", systemImage: "checkmark.shield").foregroundStyle(Color.sea).font(.label(13))
            }
        }
    }
}
