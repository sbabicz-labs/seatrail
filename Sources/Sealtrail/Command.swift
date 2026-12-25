import Foundation

@main
enum Sealtrail {
    static let help = """
    Sealtrail · recipient-specific document copies

      sealtrail                           Open the Mac app
      sealtrail demo                      Trace a sample list in memory, no setup
      sealtrail init software|enclave     Create a local vault and post-quantum keys
      sealtrail tokens                    List compatible PIV key fingerprints
      sealtrail init piv FINGERPRINT      Require a provisioned PIV key at unlock
      sealtrail keys                      Show storage and public key fingerprint
      sealtrail add FILE...               Import originals into the encrypted library
      sealtrail list                      List originals and their IDs
      sealtrail issue FILE_OR_ID --to NAME [--to NAME ...] --out DIRECTORY
                      [--style hidden|footer|qr|tiled] [--named] [--layered]
                      [--print-margin] [--print-pdf] [--glyph-widths] [--wording FILE] [--shuffle-list]
      sealtrail copies                    List issued copies
      sealtrail export CODE --out DIRECTORY
      sealtrail trace FILE                Identify an issued copy or screenshot
      sealtrail trace -                   Read a UTF-8 excerpt from standard input
      sealtrail trace --code CODE         Look up a trace code or recovery identifier

    The default is an anonymous footer. Use --named to print a recipient name.
    QR and tiled marks require a PDF or image. Hidden text requires --layered.
    Layered recovery can change spacing or add faint page seals. Review before sharing.
    With --layered, add one or more of these options.
      --print-margin   Add a visible right margin with two monochrome marks (PDF or image).
      --print-pdf      Typeset TXT with varied glyph widths, spacing, QR seals and a visible
                       print margin. Up to five pages. Combine with --wording for approved edits.
      --glyph-widths   Vary word widths in simple DOCX paragraphs. Check pagination.
      --wording FILE   Approve word pairs for TXT, Markdown or DOCX. Use one source | alternative
                       per line in a UTF-8 file. Review every use. This changes the words.
      --shuffle-list   Vary the first eligible TXT or Markdown list.
                       Use only for 20–512 interchangeable bullet items whose order has no meaning.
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

    private static let usage = Problem("Invalid command. Run sealtrail --help for usage.")

    static func run(_ args: [String], location: URL) async throws -> Int32 {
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
        case "demo":
            guard args.count == 1 else { throw usage }
            let sample = try Vault(url: nil, create: .software)
            try await sample.populateSample()
            guard let doc = try await sample.library().documents.first(where: { $0.format == .txt }) else {
                throw Problem.invalid
            }
            let receipt = try await sample.issue(doc, to: "Field group",
                options: Options(style: .hidden, layered: true, shuffleList: true))
            let copy = try await String(decoding: sample.issuedBytes(receipt), as: UTF8.self)
            let lines = copy.split(separator: "\n").filter { $0.hasPrefix("- ") }
            let plain = lines.map { $0.dropFirst(2).split(whereSeparator: \.isWhitespace).joined(separator: " ") }
            let result = try await sample.trace(excerpt: Data(plain.joined(separator: "\n").utf8))
            guard result.matches.map(\.receipt) == [receipt],
                  result.matches.first?.recovery?.listItems == lines.count else { throw Problem.invalid }
            try emit(result)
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
        return try await execute(args, in: vault)
    }

    static func execute(_ args: [String], in vault: Vault) async throws -> Int32 {
        guard let command = args.first else { throw usage }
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
            var wording: Wording?
            if let pairs = request.pairs { wording = try await vault.approve(document, pairs: pairs) }
            for name in request.names {
                let copy = try await vault.issue(document, to: name, options: request.options, wording: wording)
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
            } else if args == ["trace", "-"] {
                var data = Data()
                while let chunk = try FileHandle.standardInput.read(upToCount: 65_536), !chunk.isEmpty {
                    data.append(chunk)
                    guard data.count <= Codec.textLimit else { throw Problem.tooLarge }
                }
                result = try await vault.trace(excerpt: data)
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
    let pairs: String?
    let folder: URL

    init(_ args: [String]) throws {
        var names = [String]()
        var style: Style?
        var folder: URL?
        var named = false
        var layered: Bool?
        var shuffleList: Bool?
        var printMargin: Bool?
        var printPDF: Bool?
        var glyphWidths: Bool?
        var pairFile: URL?
        var iterator = args.makeIterator()
        let usage = Problem("Use --to NAME and --out DIRECTORY. See sealtrail --help for marking options.")
        while let flag = iterator.next() {
            if flag == "--named" && !named { named = true; continue }
            if flag == "--layered" && layered == nil { layered = true; continue }
            if flag == "--shuffle-list" && shuffleList == nil { shuffleList = true; continue }
            if flag == "--print-margin" && printMargin == nil { printMargin = true; continue }
            if flag == "--print-pdf" && printPDF == nil { printPDF = true; continue }
            if flag == "--glyph-widths" && glyphWidths == nil { glyphWidths = true; continue }
            guard let value = iterator.next(), !value.hasPrefix("--") else { throw usage }
            switch flag {
            case "--to": names.append(try checkedName(value))
            case "--wording" where pairFile == nil: pairFile = URL(fileURLWithPath: value)
            case "--out" where folder == nil: folder = URL(fileURLWithPath: value)
            case "--style" where style == nil:
                guard let parsed = Style(rawValue: value) else { throw usage }
                style = parsed
            default: throw usage
            }
        }
        guard let folder, !names.isEmpty, Set(names).count == names.count else { throw usage }
        if layered != true && (shuffleList == true || printMargin == true || printPDF == true || glyphWidths == true || pairFile != nil) {
            throw Problem("Print options, glyph widths, approved wording and list shuffling require --layered.")
        }
        if let pairFile {
            guard let text = String(data: try Data.readFile(pairFile, limit: 8192), encoding: .utf8) else {
                throw Problem("Use a UTF-8 file of word pairs.")
            }
            pairs = text
        } else { pairs = nil }
        guard try folder.resourceValues(forKeys: [.isDirectoryKey]).isDirectory == true else {
            throw Problem("Choose an existing output folder.")
        }
        self.folder = folder
        self.options = Options(style: style ?? .footer, named: named, layered: layered, shuffleList: shuffleList,
                               printMargin: printMargin, glyphWidths: glyphWidths, printPDF: printPDF)
        self.names = names
    }
}

private extension Character {
    var isControlCharacter: Bool { unicodeScalars.contains(where: CharacterSet.controlCharacters.contains) }
}
