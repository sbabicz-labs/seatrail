import AppKit
import Foundation

struct Codec {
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
        guard data.count <= 8 << 20, let string = String(data: data, encoding: .utf8),
              !string.contains("\u{0}") else { throw Problem.invalid }
        return string
    }

    private func richText() throws -> NSMutableAttributedString {
        guard data.count <= 8 << 20, data.starts(with: Data(#"{\rtf"#.utf8)),
              let value = NSMutableAttributedString(rtf: data, documentAttributes: nil) else { throw Problem.invalid }
        return value
    }

    func codes(thorough: Bool = false) throws -> Set<String> {
        switch format {
        case .pdf: try Paper(data).codes(thorough: thorough)
        case .docx, .pptx, .xlsx: try Office(data, format: format).codes
        case .txt, .md: try Mark.codes(in: text())
        case .rtf: try Mark.codes(in: richText().string)
        default: try Picture(data).codes(thorough: thorough)
        }
    }

    func marked(_ mark: Mark) throws -> Data {
        try mark.options.validate(for: format)
        let result: Data
        switch format {
        case .pdf: result = try Paper(data).marked(mark)
        case .docx, .pptx, .xlsx:
            var document = try Office(data, format: format)
            result = try document.marked(mark)
        case .txt, .md:
            var label = mark.label
            if format == .md {
                label = label.map { c in c.isPunctuation || c.isSymbol ? "\\\(c)" : String(c) }.joined()
                label = label.replacingOccurrences(of: "\\-", with: "-")
            }
            result = try Data((text() + "\n\n" + label + "\n").utf8)
        case .rtf:
            let value = try richText()
            value.append(NSAttributedString(string: "\n\n" + mark.label))
            result = try value.data(from: NSRange(location: 0, length: value.length),
                                    documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf])
        default: result = try Picture(data).marked(mark)
        }
        guard result.count <= Data.fileLimit else { throw Problem.tooLarge }
        return result
    }
}
