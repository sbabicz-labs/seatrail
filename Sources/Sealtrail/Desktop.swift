import CryptoKit
import SwiftUI

struct Desktop: App {
    var body: some Scene {
        Window("Sealtrail", id: "main") {
            RootView()
                .frame(minWidth: 980, minHeight: 660)
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentMinSize)
        .defaultSize(width: 1170, height: 770)
        .commands { CommandGroup(replacing: .newItem) {} }
    }
}

@MainActor @Observable
final class Workspace {
    var page: SectionID = .library
    var selectedID: String?
    var compose: Document?
    var query = ""
    var finding: Finding?
    var tracedName = ""
    var exports = [String: URL]()
    var vault: Vault?
    var library: Library?
    var busy: String?
    var failure: String?
    var demo = false
    var exists = FileManager.default.fileExists(atPath: Vault.location.path)

    func perform(_ message: String, operation: @escaping @MainActor () async throws -> Void) {
        guard busy == nil else { return }
        busy = message
        Task {
            defer { busy = nil }
            do { try await operation() }
            catch is CancellationError { return }
            catch { failure = error.localizedDescription }
        }
    }

    func unlock(_ mode: Protection?, token: String? = nil, sample: Bool = false) {
        perform(mode == nil ? "Unlocking your vault" : "Generating keys") {
            let opened = try await Task.detached {
                try Vault(url: sample ? nil : Vault.location, create: mode, tokenID: token)
            }.value
            if sample { try await opened.populateSample() }
            let items = try await opened.library()
            self.selectedID = sample ? items.documents.first(where: { $0.format == .pdf })?.id : items.documents.first?.id
            self.vault = opened
            self.library = items
            self.demo = sample
            if !sample { self.exists = true }
        }
    }

    func lock() {
        selectedID = nil
        compose = nil
        page = .library
        query = ""
        finding = nil
        tracedName = ""
        exports = [:]
        vault = nil
        library = nil
        demo = false
    }
}

struct RootView: View {
    @State private var workspace = Workspace()
    var body: some View {
        @Bindable var workspace = workspace
        Group {
            if let library = workspace.library {
                Shell(library: library)
                    .sheet(item: $workspace.compose) { document in
                        Composer(document: document).environment(workspace)
                    }
            } else {
                Setup()
            }
        }
        .environment(workspace)
        .tint(Color.sea)
        .disabled(workspace.busy != nil)
        .overlay {
            if let message = workspace.busy {
                ProgressView(message).padding(24).background(.regularMaterial, in: .rect(cornerRadius: 16))
            }
        }
        .alert("Sealtrail", isPresented: Binding(get: { workspace.failure != nil },
                                               set: { if !$0 { workspace.failure = nil } })) {
            Button("OK") { workspace.failure = nil }
        } message: { Text(workspace.failure ?? "") }
    }
}
