import Foundation
import Testing
@testable import Sealtrail

private let pairs = "route | path"

func routes() -> [String] {
    let regions = "northern western upper lower eastern southern coastal inland".split(separator: " ")
    let verbs = "crosses follows approaches passes overlooks reaches skirts leaves circles".split(separator: " ")
    let places = "crossing ferry bridge dock harbor lock channel inlet narrows".split(separator: " ")
    return regions.flatMap { region in
        zip(verbs, places).map { verb, place in "The \(region) route \(verb) the lake near the \(region) \(place)." }
    }
}

@Test func approvedWording() async throws {
    let vault = try Vault(url: nil, create: .software)
    let passage = routes().joined(separator: "\n")
    for format in [Format.txt, .md, .docx] {
        let data = try format == .docx ? officeFixture(.docx, text: passage).encoded() : Data(((format == .md ? "# Trail notes\n\n" : "") + passage).utf8)
        let doc = try await vault.add(Codec(data, as: format), name: "Trails")
        let approval = try await vault.approve(doc, pairs: pairs)
        #expect(approval.choices.count == 72)
        let style = Options(style: .hidden, layered: true, glyphWidths: format == .docx ? true : nil)
        let a = try await vault.issue(doc, to: "Forest", options: style, wording: approval)
        let b = try await vault.issue(doc, to: "Lake", options: style, wording: approval)
        #expect(a.recovery?.wordChoices == 72)
        if format == .docx { #expect((a.recovery?.glyphs ?? 0) >= 48) }
        let bytes = try await vault.issuedBytes(a)
        let text: String
        if format == .docx {
            let xml = try #require(OfficeArchive(bytes).parts["word/document.xml"])
            let root = try #require(XMLDocument(data: xml, options: .nodeLoadExternalEntitiesNever).rootElement())
            let paragraph = try #require(root.elements("p").first)
            text = try paragraph.elements("t").compactMap(\.stringValue).joined()
        } else { text = String(decoding: bytes, as: UTF8.self) }
        let plain = text.split(separator: "\n").filter { !$0.hasPrefix("#") }.map { $0.split(whereSeparator: \.isWhitespace).joined(separator: " ") }
        #expect(plain.filter { $0.contains(" path ") }.count == 36)
        #expect(plain.joined(separator: "\n").replacingOccurrences(of: " path ", with: " route ") == passage)
        let excerpt = plain.reversed().joined(separator: " ").uppercased()
        let result = try await vault.trace(excerpt: Data(excerpt.utf8))
        #expect(result.matches.map(\.receipt) == [a])
        #expect(result.matches.first?.recovery?.wordChoices == 72)
        #expect(result.matches.first?.recovery?.sufficient == false)
        let mixed = try await vault.trace(excerpt: Data((excerpt + "\n" + b.id).utf8))
        #expect(mixed.title == "Multiple marks found" && Set(mixed.matches.map(\.receipt.id)) == [a.id, b.id])
        await #expect(throws: Problem.marked) {
            try await vault.add(Codec(Data(excerpt.utf8), as: .txt), name: "Reformatted")
        }
        let json = String(decoding: try JSONEncoder().encode(result), as: UTF8.self)
        #expect(!json.contains("route") && !json.contains("path") && !json.contains("alternate"))
        for control in [passage, passage.replacingOccurrences(of: "route", with: "path"), excerpt + "\n" + passage,
                        plain.prefix(47).joined(separator: " "), String(repeating: plain[0] + " ", count: 500)] {
            #expect(try await vault.trace(excerpt: Data(control.utf8)).matches.isEmpty)
        }
    }
}

@Test func printPDFMemo() async throws {
    let vault = try Vault(url: nil, create: .software)
    let passage = routes().joined(separator: "\n")
    let doc = try await vault.add(Codec(Data(passage.utf8), as: .txt), name: "Routes.txt")
    let folder = try temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: folder) }
    let file = folder.appending(path: "pairs.txt")
    try Data(pairs.utf8).write(to: file)
    let args = ["issue", doc.id, "--to", "Forest", "--layered", "--print-pdf",
                "--wording", file.path, "--out", folder.path]
    #expect(try await Sealtrail.execute(args, in: vault) == 0)
    let a = try #require(try await vault.library().receipts.first)
    let style = Options(layered: true, printPDF: true)
    #expect(a.mark.options == style)
    #expect(a.output == .pdf && a.filename.hasSuffix(".pdf"))
    #expect(a.recovery?.wordChoices == 72 && a.recovery?.sufficient == true)
    #expect(a.recovery?.optical == true && a.recovery?.printMargin == true)
    #expect((a.recovery?.glyphs ?? 0) >= 48)
    let delivered = try Data.readFile(folder.appending(path: a.filename))
    #expect(try await vault.issuedBytes(a) == delivered)
    let paper = try Paper(delivered)
    #expect(paper.document.pageCount == 2)
    let plain = try #require(paper.document.string)
    let text = plain.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    #expect(text.components(separatedBy: " path ").count == 37)
    let withoutCodes = text.replacingOccurrences(of: a.id, with: "")
    let copy = try await vault.trace(excerpt: Data(withoutCodes.utf8))
    #expect(copy.matches.first?.codeMatched == false)
    #expect(copy.matches.first?.recovery?.wordChoices == 72)
    #expect(try await vault.library().receipts == [a])
    let long = try await vault.add(Codec(Data(String(repeating: passage + "\n", count: 4).utf8), as: .txt), name: "Book")
    await #expect(throws: (any Error).self) { try await vault.issue(long, to: "Forest", options: style) }
    #expect(try await vault.library().receipts == [a])
}

@Test func wordApprovalLimits() async throws {
    let vault = try Vault(url: nil, create: .software)
    let protected = "---\nThe initial route passes the sea\n---\n```\nThe sample route crosses the river\n```\n"
        + "Visit https://example.com/ near the route today\n- The trail route enters the forest\n"
    let paragraph = "We follow the coastal route between towns. The inland route passes the lake."
    let raw = protected + paragraph + "\n" + paragraph + "\n" + passage
    let text = try Codec(Data(raw.utf8), as: .md)
    let doc = try await vault.add(text, name: "Author.md")
    let approval = try await vault.approve(doc, pairs: pairs)
    #expect(approval.choices.count == 2 && approval.sites.count == 4)
    let style = Options(style: .hidden, layered: true)
    let receipt = try await vault.issue(doc, to: "Forest", options: style, wording: approval)
    let printed = String(decoding: try await vault.issuedBytes(receipt), as: UTF8.self)
    #expect(printed.hasPrefix(protected.components(separatedBy: "- The trail").first ?? protected))
    #expect(printed.components(separatedBy: "path").count == 3)
    let plain = printed.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    #expect(try await vault.trace(excerpt: Data(plain.utf8)).matches.isEmpty)
    let other = try await vault.add(Codec(Data((raw + "Updated").utf8), as: .md), name: "Edited.md")
    await #expect(throws: (any Error).self) { try await vault.issue(other, to: "Test", options: style, wording: approval) }
    await #expect(throws: (any Error).self) { try await vault.issue(doc, to: "Test", options: Options(), wording: approval) }
    #expect(try await vault.library().receipts.count == 1)
    for invalid in ["", "route", "route|path|lane", "route | ROUTE", "route|a", "route|new line",
                    "route|path\npath|road", "missing|absent", "route|path\nroute|road", String(repeating: "a", count: 8193)] {
        #expect(throws: (any Error).self) { try text.approve(invalid) }
    }
    let repeated = String(repeating: "The coastal route passes the village.\n", count: 100)
    #expect(throws: (any Error).self) { try Codec(Data(repeated.utf8), as: .txt).approve(pairs) }
    let conflicting = Data((raw + "\nWe follow the coastal path between towns.").utf8)
    let ambiguous = try await vault.add(Codec(conflicting, as: .md), name: "Other.md")
    await #expect(throws: (any Error).self) { try await vault.approve(ambiguous, pairs: pairs) }
}

@Test func issueLayerOptions() throws {
    let folder = try temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: folder) }
    let args = ["--to", "Forest", "--out", folder.path]
    let file = folder.appending(path: "pairs.txt")
    try Data(pairs.utf8).write(to: file)
    let rules = ["--wording", file.path]
    for option in [["--print-pdf"], ["--glyph-widths"], ["--print-margin"], rules] {
        #expect(throws: (any Error).self) { try IssueRequest(args + option) }
        #expect(throws: (any Error).self) { try IssueRequest(args + ["--layered"] + option + option) }
    }
    let printPDF = try IssueRequest(args + ["--print-pdf", "--layered"] + rules)
    #expect(printPDF.pairs == pairs && printPDF.options.output(for: .txt) == .pdf)
    try printPDF.options.validate(for: .txt)
    #expect(throws: (any Error).self) { try printPDF.options.validate(for: .md) }
    let glyph = try IssueRequest(args + ["--glyph-widths", "--layered"] + rules)
    try glyph.options.validate(for: .docx)
    #expect(throws: (any Error).self) { try glyph.options.validate(for: .pdf) }
    let margin = try IssueRequest(args + ["--layered", "--print-margin"])
    try margin.options.validate(for: .pdf)
    try margin.options.validate(for: .jpeg)
    #expect(throws: (any Error).self) { try margin.options.validate(for: .docx) }
    let link = folder.appending(path: "link")
    try FileManager.default.createSymbolicLink(at: link, withDestinationURL: file)
    #expect(throws: (any Error).self) { try IssueRequest(args + ["--layered", "--wording", link.path]) }
    for invalid in [Data([0xff]), Data(repeating: 32, count: 8193)] {
        try invalid.write(to: file)
        #expect(throws: (any Error).self) { try IssueRequest(args + ["--layered"] + rules) }
    }
}
