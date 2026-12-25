import CryptoKit
import Foundation

struct Problem: LocalizedError, Equatable {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }

    static let invalid = Problem("This file is damaged, protected or unsupported. Try an unprotected copy.")
    static let tooLarge = Problem("File exceeds a processing limit. Use a smaller document.")
    static let vault = Problem("Could not verify the vault. Use the original Mac and key. No data was reset.")
    static let missing = Problem("This item is no longer in your library.")
    static let marked = Problem("This file already has a Sealtrail mark. Trace it or use the original.")
}

extension Data {
    var digest: Data { Data(SHA256.hash(data: self)) }
    var hex: String { map { String(format: "%02X", $0) }.joined() }
    static let fileLimit = 64 * 1024 * 1024

    static func readFile(_ url: URL, limit: Int = fileLimit) throws -> Data {
        guard url.isFileURL else { throw Problem.invalid }
        let descriptor = open(url.path, O_RDONLY | O_NONBLOCK | O_NOFOLLOW | O_CLOEXEC)
        guard descriptor >= 0 else { throw Problem("Choose a readable local file, not a symbolic link.") }
        let file = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        defer { try? file.close() }
        var info = stat()
        guard fstat(file.fileDescriptor, &info) == 0, (info.st_mode & S_IFMT) == S_IFREG else {
            throw Problem.invalid
        }
        guard (1...fileLimit).contains(limit), info.st_size <= limit else { throw Problem.tooLarge }
        guard let data = try file.read(upToCount: limit + 1), !data.isEmpty else { throw Problem.invalid }
        guard data.count <= limit else { throw Problem.tooLarge }
        guard data.count == info.st_size else { throw Problem("This file changed during import. Try again.") }
        return data
    }

    func exportPrivately(to url: URL) throws {
        guard url.isFileURL else { throw Problem.invalid }
        let stage = url.deletingLastPathComponent().appending(path: ".sealtrail-" + UUID().uuidString)
        let descriptor = open(stage.path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard descriptor >= 0 else { throw Problem("Choose a writable export folder.") }
        let file = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        do {
            try file.write(contentsOf: self)
            try file.synchronize()
            try file.close()
            guard renamex_np(stage.path, url.path, UInt32(RENAME_EXCL)) == 0 else {
                throw Problem("Could not save the copy. Check the destination and choose a folder without an existing copy.")
            }
        } catch {
            unlink(stage.path)
            throw error
        }
    }
}

enum Format: String, Codable, CaseIterable {
    case pdf, png, jpg, jpeg, heic, heif, webp, tiff, tif, bmp, gif
    case docx, pptx, xlsx, txt, md, rtf

    var image: Bool {
        switch self {
        case .pdf, .docx, .pptx, .xlsx, .txt, .md, .rtf: false
        default: true
        }
    }

    var output: Format { image ? .png : self }
    var supportsWording: Bool { self == .txt || self == .md || self == .docx }
    var text: Bool { self == .txt || self == .md || self == .rtf }
    var styles: [Style] {
        switch self {
        case .txt, .md, .rtf, .docx, .pptx, .xlsx: [.hidden, .footer]
        default: Style.allCases
        }
    }
}

enum Style: String, Codable, CaseIterable, Identifiable {
    case hidden, footer, qr, tiled
    var id: Self { self }
    var title: String {
        switch self {
        case .hidden: "Invisible"
        case .footer: "Fine print"
        case .qr: "QR seal"
        case .tiled: "Tiled"
        }
    }
    var symbol: String {
        switch self {
        case .hidden: "eye.slash"
        case .footer: "text.alignright"
        case .qr: "qrcode"
        case .tiled: "square.grid.3x3"
        }
    }
}

struct Options: Codable, Equatable {
    var style: Style = .footer
    var named = false
    var layered: Bool?
    var shuffleList: Bool?
    var printMargin: Bool?
    var glyphWidths: Bool?
    var printPDF: Bool?

    var usesMargin: Bool { printMargin == true || printPDF == true }
    var usesGlyphWidths: Bool { glyphWidths == true || printPDF == true }
    func output(for format: Format) -> Format { printPDF == true ? .pdf : format.output }

    var caption: String {
        if printPDF == true { return "Print PDF" }
        if printMargin == true { return "Print margin" }
        if glyphWidths == true { return "Glyph widths" }
        if shuffleList == true { return "Shuffled list" }
        if layered != true { return style.title }
        return (style == .hidden ? "No label" : style.title) + " + layers"
    }

    func validate(for format: Format) throws {
        if printPDF == true && (layered != true || format != .txt) {
            throw Problem("A print PDF requires layered recovery on a plain TXT document.")
        }
        if printMargin == true && (layered != true || !(format.image || format == .pdf)) {
            throw Problem("Print margins require layered recovery on a PDF or image.")
        }
        if glyphWidths == true && (layered != true || format != .docx) {
            throw Problem("Glyph widths require layered recovery on a Word document.")
        }
        if shuffleList == true && (layered != true || (format != .txt && format != .md)) {
            throw Problem("Shuffling an unordered list requires layered recovery on a TXT or Markdown file.")
        }
        if format.text && style == .hidden && layered != true {
            throw Problem("Hidden text requires layered recovery. Use --layered or choose Fine print.")
        }
        guard format.styles.contains(style), !(style == .hidden && named) else {
            throw Problem("Choose a supported mark for this file. A hidden style cannot display a name.")
        }
    }
}

func checkedName(_ value: String) throws -> String {
    let name = value.trimmingCharacters(in: .whitespacesAndNewlines)
    let forbidden = CharacterSet.controlCharacters.union(.newlines).union(.illegalCharacters)
    guard !name.isEmpty, name.count <= 64, name.utf8.count <= 256,
          name.rangeOfCharacter(from: forbidden) == nil else {
        throw Problem("Enter a recipient name or alias of 1–64 characters on one line.")
    }
    return name
}

struct Mark: Codable, Equatable {
    let code: String
    let recipient: String
    let options: Options
    var label: String { options.named ? "\(recipient)  ·  \(code)" : code }

    static func codes(in text: String) -> Set<String> {
        let pattern = #"(?i)\bST(?:[-\s]?[0-9A-F]{6}){4}\b"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        var codes = Set<String>()
        regex.enumerateMatches(in: text, range: NSRange(text.startIndex..., in: text)) { match, _, stop in
            guard let match, let range = Range(match.range, in: text) else { return }
            let hex = text[range].dropFirst(2).filter(\.isHexDigit).uppercased()
            codes.insert(Self.format(hex))
            if codes.count > 64 { stop.pointee = true }
        }
        return codes
    }

    static func format(_ hex: String) -> String {
        var result = "ST"
        for (i, ch) in hex.enumerated() {
            if i.isMultiple(of: 6) { result.append("-") }
            result.append(ch)
        }
        return result
    }
}

struct Document: Codable, Identifiable, Equatable {
    let id: String
    let name: String
    let format: Format
    let size: Int
    let added: Date
    let digest: Data
}

struct Receipt: Codable, Identifiable, Equatable {
    let document: Document
    let mark: Mark
    let issued: Date
    let digest: Data
    var pixels: RasterSize?
    var recovery: RecoveryReport?
    var id: String { mark.code }
    var output: Format { mark.options.output(for: document.format) }
    var filename: String {
        let stem = mark.options.style == .hidden ? "Copy-" + digest.prefix(6).hex : mark.code
        return "\(stem).\(output.rawValue)"
    }
}

struct Match: Identifiable, Equatable, Encodable {
    let receipt: Receipt
    let exact: Bool
    var recovery: RecoveryReport?
    var codeMatched: Bool?
    var id: String { receipt.id }
}

struct Finding: Equatable, Encodable {
    var matches: [Match]
    var unknown: Set<String>
    var original: Document?

    var title: String {
        if matches.count + unknown.count > 1 { return "Multiple marks found" }
        if let first = matches.first {
            if first.exact { return "Exact copy found" }
            if first.recovery != nil { return "Recovery marks found" }
            return "Trace code found"
        }
        if !unknown.isEmpty { return "Unknown trace code" }
        if original != nil { return "Original document" }
        return "No match found"
    }
}
