import Foundation

struct Library {
    let documents: [Document]
    let receipts: [Receipt]
    let mode: Protection
    let fingerprint: String
}

actor Vault {
    // Vision's synchronous OCR may wait for work on Swift's cooperative pool.
    private let queue = DispatchSerialQueue(label: "io.github.sbabicz-labs.sealtrail.vault")
    nonisolated var unownedExecutor: UnownedSerialExecutor { queue.asUnownedSerialExecutor() }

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

    private func history() throws -> [Proof.Claim] {
        try db.list("issued", as: Proof.self).map(keys.checkedClaim).sorted { $0.receipt.issued > $1.receipt.issued }
    }

    func library() throws -> Library {
        try Library(documents: documents(), receipts: history().map(\.receipt), mode: keys.mode, fingerprint: keys.fingerprint)
    }

    func add(url: URL) throws -> Document {
        try add(Codec(url: url), name: url.lastPathComponent)
    }

    func add(_ input: Codec, name: String) throws -> Document {
        let digest = input.data.digest
        if let existing = try documents().first(where: { $0.digest == digest }) { return existing }
        let scan = try input.inspect(layered: true, readWords: input.format.text || input.format == .docx)
        guard scan.codes.isEmpty && scan.evidence.tags.isEmpty else { throw Problem.marked }
        if !scan.evidence.isEmpty, try !Self.find(scan, in: history()).matches.isEmpty {
            throw Problem.marked
        }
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

    func approve(_ document: Document, pairs: String) throws -> Wording {
        try original(document).approve(pairs)
    }

    func render(_ document: Document, mark: Mark, stamp: Stamp, wording: Wording? = nil) throws -> (Codec, RasterSize?, LayerEvidence?) {
        guard stamp.code == mark.code else { throw Problem.vault }
        let plan = mark.options.layered == true ? try keys.layers(for: stamp) : nil
        let bytes = try original(document).marked(mark, plan: plan, wording: wording)
        let copy = try Codec(bytes, as: mark.options.output(for: document.format))
        let scan = try copy.inspect(thorough: mark.options.printPDF == true, layered: plan != nil, readWords: wording != nil)
        let hiddenText = copy.format.text && mark.options.style == .hidden
        guard scan.codes == (hiddenText ? [] : [mark.code]) else {
            throw Problem("Could not read the mark back. No copy was saved.")
        }
        return (copy, scan.pixels, try plan?.checked(scan.evidence, options: mark.options))
    }

    func issue(_ document: Document, to name: String, options: Options, stamp draft: Stamp? = nil,
               wording: Wording? = nil) throws -> Receipt {
        let name = try checkedName(name)
        let stamp = try draft ?? keys.generate()
        let mark = Mark(code: stamp.code, recipient: name, options: options)
        let (copy, pixels, evidence) = try render(document, mark: mark, stamp: stamp, wording: wording)
        var receipt = Receipt(document: document, mark: mark, issued: .now, digest: copy.data.digest)
        receipt.pixels = pixels
        receipt.recovery = evidence.map { $0.compare($0) }
        let proof = try keys.sign(receipt, stamp: stamp, evidence: evidence)
        guard try keys.verify(proof) == receipt else { throw Problem.vault }
        try db.insert("issued", id: receipt.id, info: proof, content: copy.data)
        return receipt
    }

    func issuedBytes(_ receipt: Receipt) throws -> Data {
        let data = try db.content("issued", id: receipt.id)
        guard data.digest == receipt.digest else { throw Problem.vault }
        return data
    }

    func export(_ receipt: Receipt, to url: URL) throws {
        try issuedBytes(receipt).exportPrivately(to: url)
    }

    func trace(url: URL) throws -> Finding {
        let bytes = try Data.readFile(url)
        let digest = bytes.digest
        let records = try history()
        if let exact = records.first(where: { $0.receipt.digest == digest })?.receipt {
            return Finding(matches: [Match(receipt: exact, exact: true)], unknown: [], original: nil)
        }
        if let original = try documents().first(where: { $0.digest == digest }) {
            return Finding(matches: [], unknown: [], original: original)
        }
        let format: Format
        if bytes.starts(with: Data("%PDF-".utf8)) { format = .pdf }
        else if bytes.starts(with: [0x50, 0x4b, 0x03, 0x04]) {
            let parts = try OfficeArchive(bytes).parts
            if parts["word/document.xml"] != nil { format = .docx }
            else if parts["xl/workbook.xml"] != nil { format = .xlsx }
            else { format = .pptx }
        } else if bytes.starts(with: Data(#"{\rtf"#.utf8)) { format = .rtf }
        else if ["txt", "md"].contains(url.pathExtension.lowercased()) ||
            (bytes.count <= Codec.textLimit && !bytes.contains(0) && String(data: bytes, encoding: .utf8) != nil) {
            format = .txt
        }
        else { format = .png }
        let scan = try Codec(bytes, as: format).inspect(thorough: true, layered: true,
                                                       sizes: records.compactMap(\.receipt.pixels),
                                                       readWords: records.contains { $0.evidence?.wording != nil })
        return Self.find(scan, in: records)
    }

    func trace(excerpt: Data) throws -> Finding {
        let records = try history()
        let scan = try Codec(excerpt, as: .txt).inspect(layered: true,
            readWords: records.contains { $0.evidence?.wording != nil })
        return Self.find(scan, in: records)
    }

    func trace(code: String) throws -> Finding {
        guard code.utf8.count <= Codec.textLimit else { throw Problem.tooLarge }
        let text = code.trimmingCharacters(in: .whitespacesAndNewlines)
        var scan = Inspection(codes: Mark.codes(in: text))
        let tag = text.uppercased()
        if LayerEvidence.isTag(tag) { scan.evidence.tags.insert(tag) }
        guard !scan.codes.isEmpty || !scan.evidence.tags.isEmpty else {
            throw Problem("Paste a full trace code or recovery identifier.")
        }
        return try Self.find(scan, in: history())
    }

    private static func find(_ scan: Inspection, in records: [Proof.Claim]) -> Finding {
        var unknown = scan.codes.union(scan.evidence.tags)
        var matches = [Match]()
        for record in records {
            let receipt = record.receipt
            let idFound = scan.codes.contains(receipt.id)
            let recovery = record.evidence?.compare(scan.evidence)
            let recovered = recovery?.found == true
            guard idFound || recovered else { continue }
            unknown.remove(receipt.id)
            if let tags = record.evidence?.tags { unknown.subtract(tags) }
            matches.append(Match(receipt: receipt, exact: false, recovery: recovered ? recovery : nil,
                                 codeMatched: recovered ? idFound : nil))
        }
        return Finding(matches: matches, unknown: unknown, original: nil)
    }
}
