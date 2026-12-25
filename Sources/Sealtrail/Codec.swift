import AppKit
import Foundation

struct Inspection {
    var codes = Set<String>()
    var evidence = LayerEvidence()
    var pixels: RasterSize?
}

struct Codec {
    static let textLimit = 8 << 20
    let data: Data
    let format: Format

    init(_ data: Data, as format: Format) throws {
        guard !data.isEmpty else { throw Problem.invalid }
        guard data.count <= Data.fileLimit else { throw Problem.tooLarge }
        self.data = data
        self.format = format
    }

    init(url: URL) throws {
        let data = try Data.readFile(url)
        guard let format = Format(rawValue: url.pathExtension.lowercased()) else {
            throw Problem("Choose a PDF, image, DOCX, PPTX, XLSX, TXT, Markdown or RTF file.")
        }
        try self.init(data, as: format)
    }

    private func text() throws -> String {
        guard data.count <= Self.textLimit, let string = String(data: data, encoding: .utf8),
              !string.contains("\u{0}") else { throw Problem.invalid }
        return string
    }

    private func richText() throws -> NSMutableAttributedString {
        guard data.count <= Self.textLimit, data.starts(with: Data(#"{\rtf"#.utf8)),
              let value = NSMutableAttributedString(rtf: data, documentAttributes: nil) else { throw Problem.invalid }
        return value
    }

    func approve(_ pairs: String) throws -> Wording {
        guard format.supportsWording else {
            throw Problem("Approved wording requires a TXT, Markdown or Word document.")
        }
        let blocks = try format == .docx ? Office(data, format: format).prose() : [text()]
        guard blocks.allSatisfy({ $0.utf8.count <= 1 << 20 }) else { throw Problem.tooLarge }
        return try Wording(pairs, digest: data.digest, blocks: blocks, markdown: format == .md)
    }

    func excerpt(order: [Data]) throws -> String? {
        guard format.text else { return nil }
        let body = try format == .rtf ? richText().string : text()
        return ListOrder.preview(body, order: order) ?? String(body.prefix(4096))
    }

    func codes(thorough: Bool = false) throws -> Set<String> {
        try inspect(thorough: thorough).codes
    }

    func inspect(thorough: Bool = false, layered: Bool = false, sizes: [RasterSize] = [],
                 readWords: Bool = false) throws -> Inspection {
        var result = Inspection()
        if readWords { result.evidence.wordSample = Wording.Sample() }
        func readRows(_ text: String) {
            ListOrder.read(text, into: &result.evidence.order)
            result.evidence.wordSample?.read(text)
        }
        switch format {
        case .pdf:
            let paper = try Paper(data)
            result.codes = try paper.codes(thorough: thorough, layered: layered, readRows: readRows)
            if thorough && layered { paper.readText(into: &result.evidence) }
        case .docx, .pptx, .xlsx:
            let document = try Office(data, format: format)
            result.codes = document.codes
            if layered { try document.readEvidence(into: &result.evidence) }
        case .txt, .md:
            let string = try text()
            result.codes = Mark.codes(in: string)
            if layered {
                WordSpacing.read(string, into: &result.evidence)
                readRows(string)
            }
        case .rtf:
            let value = try richText()
            result.codes = Mark.codes(in: value.string)
            if layered {
                WordSpacing.readRTF(value, into: &result.evidence)
                readRows(value.string)
            }
        default:
            let picture = try Picture(data)
            result.pixels = RasterSize(width: picture.image.width, height: picture.image.height)
            result.codes = try picture.codes(thorough: thorough, layered: layered, sizes: sizes, readRows: readRows)
        }
        for tag in result.codes where LayerEvidence.isTag(tag) {
            result.evidence.tags.insert(tag)
            result.codes.remove(tag)
        }
        return result
    }

    func marked(_ mark: Mark, plan: LayerPlan? = nil, wording: Wording? = nil) throws -> Data {
        guard (mark.options.layered == true) == (plan != nil) else { throw Problem.vault }
        try mark.options.validate(for: format)
        if let wording {
            guard plan != nil, format.supportsWording, wording.digest == data.digest else {
                throw Problem("Word pairs require layered recovery and approval for this specific document.")
            }
        }
        let result: Data
        switch format {
        case .pdf: result = try Paper(data).marked(mark, plan: plan)
        case .docx, .pptx, .xlsx:
            var document = try Office(data, format: format)
            result = try document.marked(mark, plan: plan, wording: wording)
        case .txt, .md:
            var label = mark.label
            if format == .md {
                label = label.map { c in c.isPunctuation || c.isSymbol ? "\\\(c)" : String(c) }.joined()
                label = label.replacingOccurrences(of: "\\-", with: "-")
            }
            var body = try text()
            if let plan {
                if let wording {
                    var blocks = [body]
                    try plan.apply(wording, to: &blocks)
                    body = blocks[0]
                }
                if mark.options.shuffleList == true {
                    body = try ListOrder.shuffled(body, plan: plan, markdown: format == .md)
                }
                if mark.options.printPDF == true {
                    result = try Paper.typeset(body, mark: mark, plan: plan)
                    break
                }
                body = WordSpacing.marked(body, plan: plan, markdown: format == .md)
            }
            if mark.options.style != .hidden { body += "\n\n" + label + "\n" }
            result = Data(body.utf8)
        case .rtf:
            let value = try richText()
            if let plan { WordSpacing.markRTF(value, plan: plan) }
            if mark.options.style != .hidden { value.append(NSAttributedString(string: "\n\n" + mark.label)) }
            result = try value.data(from: NSRange(location: 0, length: value.length),
                                    documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf])
        default: result = try Picture(data).marked(mark, plan: plan)
        }
        guard result.count <= Data.fileLimit else { throw Problem.tooLarge }
        return result
    }
}
