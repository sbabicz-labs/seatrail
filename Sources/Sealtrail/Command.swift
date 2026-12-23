import Foundation

@main
enum Sealtrail {
    static let help = """
    Sealtrail · recipient-specific document copies

      sealtrail                           Open the Mac app
      sealtrail init software|enclave     Create a local vault and post-quantum keys
      sealtrail tokens                    List compatible PIV key fingerprints
      sealtrail init piv FINGERPRINT      Require a provisioned PIV key at unlock
      sealtrail keys                      Show storage and public key fingerprint
      sealtrail add FILE...               Import originals into the encrypted library
      sealtrail list                      List originals and their IDs
      sealtrail issue FILE_OR_ID --to NAME [--to NAME ...] --out DIRECTORY
                      [--style hidden|footer|qr|tiled] [--named]
      sealtrail copies                    List issued copies
      sealtrail export CODE --out DIRECTORY
      sealtrail trace FILE                Identify an issued copy or screenshot
      sealtrail trace --code CODE         Look up a visible mark

    The default is an anonymous footer. Use --named to print a recipient name.
    QR and tiled marks require a PDF or image. Text files require a footer.
    Images are delivered as PNG. Outputs are readable, not access-controlled.
    Results are JSON lines. Trace exits 2 when no issued copy matches.
    """

    @MainActor static func main() async {
        let args = Array(CommandLine.arguments.dropFirst())
        if args.isEmpty || args[0].hasPrefix("-NS") || args[0].hasPrefix("-psn") {
            Desktop.main()
            return
        }
        do {
            let status = try await run(args, location: Vault.location)
            exit(status)
        } catch {
            let message = error.localizedDescription.filter { !$0.isNewline && !$0.isControlCharacter }
            FileHandle.standardError.write(Data("sealtrail: \(message)\n".utf8))
            exit(1)
        }
    }

    private struct Export: Encodable {
        let filename: String
        let receipt: Receipt
    }

    private static func emit<T: Encodable>(_ record: T) throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let bytes = try encoder.encode(record)
        print(String(decoding: bytes, as: UTF8.self))
    }

    static func run(_ args: [String], location: URL) async throws -> Int32 {
        let usage = Problem("Invalid command. Run sealtrail --help for usage.")
        guard let command = args.first else { throw usage }
        switch command {
        case "-h", "--help", "help":
            print(help)
            return 0
        case "--version":
            // Launching through a CLI symlink can give Bundle.main the link's directory.
            let executable = Bundle.main.executableURL ?? URL(fileURLWithPath: CommandLine.arguments[0])
            let app = executable.resolvingSymlinksInPath()
                .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            let bundle = app.pathExtension == "app" ? Bundle(url: app) : Bundle.main
            print(bundle?.infoDictionary?["CFBundleShortVersionString"] as? String ?? "development")
            return 0
        case "tokens":
            for token in try TokenKey.available() { try emit(["fingerprint": token.id]) }
            return 0
        default: break
        }
        let vault: Vault
        if command == "init" {
            guard args.count >= 2, let mode = Protection(rawValue: args[1]),
                  args.count == (mode == .piv ? 3 : 2) else { throw usage }
            vault = try Vault(url: location, create: mode, tokenID: mode == .piv ? args[2] : nil)
        } else {
            guard FileManager.default.fileExists(atPath: location.path) else {
                throw Problem("Create a vault in the app or run sealtrail init software.")
            }
            vault = try Vault(url: location)
        }
        switch command {
        case "init",
             "keys" where args.count == 1:
            let library = try await vault.library()
            try emit(["mode": library.mode.rawValue, "fingerprint": library.fingerprint])
        case "add" where args.count > 1:
            for path in args.dropFirst() { try await emit(vault.add(url: URL(fileURLWithPath: path))) }
        case "list" where args.count == 1:
            for doc in try await vault.library().documents { try emit(doc) }
        case "copies" where args.count == 1:
            for copy in try await vault.library().receipts { try emit(Export(filename: copy.filename, receipt: copy)) }
        case "issue" where args.count >= 6:
            let request = try IssueRequest(Array(args.dropFirst(2)))
            let document: Document
            if let stored = try await vault.library().documents.first(where: { $0.id == args[1] }) {
                document = stored
            } else {
                document = try await vault.add(url: URL(fileURLWithPath: args[1]))
            }
            try request.options.validate(for: document.format)
            for name in request.names {
                let copy = try await vault.issue(document, to: name, options: request.options)
                try await vault.export(copy, to: request.folder.appending(path: copy.filename))
                try emit(Export(filename: copy.filename, receipt: copy))
            }
        case "export" where args.count == 4 && args[2] == "--out":
            guard let copy = try await vault.library().receipts.first(where: { $0.id == args[1] }) else {
                throw Problem.missing
            }
            try await vault.export(copy, to: URL(fileURLWithPath: args[3]).appending(path: copy.filename))
            try emit(Export(filename: copy.filename, receipt: copy))
        case "trace":
            let result: Finding
            if args.count == 3 && args[1] == "--code" {
                result = try await vault.trace(code: args[2])
            } else if args.count == 2 {
                result = try await vault.trace(url: URL(fileURLWithPath: args[1]))
            } else { throw usage }
            try emit(result)
            if result.matches.isEmpty { return 2 }
        default: throw usage
        }
        return 0
    }
}

struct IssueRequest {
    let names: [String]
    let options: Options
    let folder: URL

    init(_ args: [String]) throws {
        var names = [String]()
        var style: Style?
        var folder: URL?
        var named = false
        var iterator = args.makeIterator()
        let usage = Problem("Use --to NAME, --out DIRECTORY and an optional --style hidden|footer|qr|tiled or --named.")
        while let flag = iterator.next() {
            if flag == "--named" && !named { named = true; continue }
            guard let value = iterator.next(), !value.hasPrefix("--") else { throw usage }
            switch flag {
            case "--to": names.append(try checkedName(value))
            case "--out" where folder == nil: folder = URL(fileURLWithPath: value)
            case "--style" where style == nil:
                guard let parsed = Style(rawValue: value) else { throw usage }
                style = parsed
            default: throw usage
            }
        }
        guard let folder, !names.isEmpty, Set(names).count == names.count else { throw usage }
        guard try folder.resourceValues(forKeys: [.isDirectoryKey]).isDirectory == true else {
            throw Problem("Choose an existing output folder.")
        }
        self.folder = folder
        self.options = Options(style: style ?? .footer, named: named)
        self.names = names
    }
}

private extension Character {
    var isControlCharacter: Bool { unicodeScalars.contains(where: CharacterSet.controlCharacters.contains) }
}
