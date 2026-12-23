import Foundation

struct Library {
    let documents: [Document]
    let receipts: [Receipt]
    let mode: Protection
    let fingerprint: String
}

actor Vault {
    static var location: URL {
        URL.applicationSupportDirectory.appending(path: "Sealtrail/library.sqlite3")
    }

    private let db: Database
    private let keys: Identity

    init(url: URL? = Vault.location, create mode: Protection? = nil, tokenID: String? = nil) throws {
        if let mode {
            let token: TokenKey?
            if mode == .piv {
                let options = try TokenKey.available()
                guard let tokenID, let selected = options.first(where: { $0.id == tokenID }) else {
                    throw Problem("Select a compatible PIV decryption key and leave the token connected.")
                }
                token = selected
            } else {
                token = nil
            }
            let identity = try Identity(mode)
            _ = try identity.fingerprint
            keys = identity
            db = try Database(at: url, creating: identity, token: token)
        } else {
            let database = try Database(at: url)
            guard let identity = try database.list("keys", as: Identity.self).first else { throw Problem.vault }
            keys = identity
            db = database
        }
    }

    private func documents() throws -> [Document] {
        try db.list("original", as: Document.self).sorted { $0.added > $1.added }
    }

    private func receipts() throws -> [Receipt] {
        try db.list("issued", as: Proof.self).map(keys.verify).sorted { $0.issued > $1.issued }
    }

    func library() throws -> Library {
        try Library(documents: documents(), receipts: receipts(), mode: keys.mode, fingerprint: keys.fingerprint)
    }

    func add(url: URL) throws -> Document {
        try add(Codec(url: url), name: url.lastPathComponent)
    }

    func add(_ input: Codec, name: String) throws -> Document {
        let digest = input.data.digest
        if let existing = try documents().first(where: { $0.digest == digest }) { return existing }
        guard try input.codes().isEmpty else { throw Problem.marked }
        let document = Document(id: UUID().uuidString, name: name, format: input.format,
                                size: input.data.count, added: .now, digest: digest)
        try db.insert("original", id: document.id, info: document, content: input.data)
        return document
    }

    func remove(_ document: Document) throws {
        try db.delete("original", id: document.id)
    }

    func remove(_ receipt: Receipt) throws {
        try db.delete("issued", id: receipt.id)
    }

    func stamp() throws -> Stamp { try keys.generate() }

    func original(_ document: Document) throws -> Codec {
        let bytes = try db.content("original", id: document.id)
        guard bytes.digest == document.digest else { throw Problem.vault }
        return try Codec(bytes, as: document.format)
    }

    func issue(_ document: Document, to name: String, options: Options, stamp draft: Stamp? = nil) throws -> Receipt {
        let name = try checkedName(name)
        let stamp = try draft ?? keys.generate()
        let mark = Mark(code: stamp.code, recipient: name, options: options)
        let bytes = try original(document).marked(mark)
        var receipt = Receipt(document: document, mark: mark, issued: .now, digest: bytes.digest)
        let codes: Set<String>
        if document.format.image {
            let picture = try Picture(bytes)
            receipt.pixels = RasterSize(width: picture.image.width, height: picture.image.height)
            codes = try picture.codes(thorough: false)
        } else {
            codes = try Codec(bytes, as: document.format.output).codes()
        }
        let proof = try keys.sign(receipt, stamp: stamp)
        guard try keys.verify(proof) == receipt, codes == [mark.code]
        else { throw Problem("Could not read the mark back. No copy was saved.") }
        try db.insert("issued", id: receipt.id, info: proof, content: bytes)
        return receipt
    }

    func export(_ receipt: Receipt, to url: URL) throws {
        let data = try db.content("issued", id: receipt.id)
        guard data.digest == receipt.digest else { throw Problem.vault }
        try data.exportPrivately(to: url)
    }

    func trace(url: URL) throws -> Finding {
        let bytes = try Data.readFile(url)
        let digest = bytes.digest
        let history = try receipts()
        if let exact = history.first(where: { $0.digest == digest }) {
            return Finding(matches: [Match(receipt: exact, exact: true)], unknown: [], original: nil)
        }
        let original = try documents().first { $0.digest == digest }
        let format: Format
        if bytes.starts(with: Data("%PDF-".utf8)) { format = .pdf }
        else if bytes.starts(with: [0x50, 0x4b, 0x03, 0x04]) {
            let parts = try OfficeArchive(bytes).parts
            if parts["word/document.xml"] != nil { format = .docx }
            else if parts["xl/workbook.xml"] != nil { format = .xlsx }
            else { format = .pptx }
        } else if bytes.starts(with: Data(#"{\rtf"#.utf8)) { format = .rtf }
        else if ["txt", "md"].contains(url.pathExtension.lowercased()) { format = .txt }
        else { format = .png }
        var codes: Set<String>
        if format.image {
            let image = try Picture(bytes)
            codes = try image.codes(thorough: true, sizes: history.compactMap(\.pixels))
        } else {
            codes = try Codec(bytes, as: format).codes(thorough: true)
        }
        return Self.find(codes, in: history, original: original)
    }

    func trace(code: String) throws -> Finding {
        let codes = Mark.codes(in: code)
        guard !codes.isEmpty else { throw Problem("Paste a full trace code, starting with ST-.") }
        return try Self.find(codes, in: receipts(), original: nil)
    }

    private static func find(_ codes: Set<String>, in history: [Receipt], original: Document?) -> Finding {
        let matches = history.filter { codes.contains($0.id) }.map { Match(receipt: $0, exact: false) }
        return Finding(matches: matches, unknown: codes.subtracting(matches.map(\.id)), original: original)
    }
}
