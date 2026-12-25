import Foundation
import Testing
@testable import Sealtrail

func officeFixture(_ format: Format, text: String = "Test") throws -> OfficeArchive {
    let w = "http://schemas.openxmlformats.org/wordprocessingml/2006/main"
    let rel = "http://schemas.openxmlformats.org/officeDocument/2006/relationships"
    let p = "http://schemas.openxmlformats.org/presentationml/2006/main"
    let s = "http://schemas.openxmlformats.org/spreadsheetml/2006/main"
    let links = "http://schemas.openxmlformats.org/package/2006/relationships"
    var parts = [String: String]()
    let main: String
    switch format {
    case .docx:
        main = "word/document.xml"
        parts[main] = """
            <w:document xmlns:w="\(w)" xmlns:r="\(rel)"><w:body><w:p><w:r><w:rPr><w:b/><w:sz w:val="24"/></w:rPr><w:t>\(text)</w:t></w:r></w:p>
            <w:sectPr><w:footerReference r:id="f1" w:type="default"/></w:sectPr></w:body></w:document>
            """
        parts["word/footer1.xml"] = #"<w:ftr xmlns:w="\#(w)"><w:p><w:r><w:t>Existing</w:t></w:r></w:p></w:ftr>"#
        parts["word/_rels/document.xml.rels"] = """
            <Relationships xmlns="\(links)">
            <Relationship Type="\(rel)/footer" Id="f1" Target="footer1.xml"/></Relationships>
            """
    case .xlsx:
        main = "xl/workbook.xml"
        parts[main] = #"<workbook xmlns="\#(s)"><sheets/><calcPr/></workbook>"#
        parts["xl/worksheets/sheet1.xml"] = """
            <worksheet xmlns="\(s)"><sheetData><row r="1"><c r="A1"><f>SUM(B1:B2)</f></c></row></sheetData>
            <headerFooter><oddFooter>Existing</oddFooter></headerFooter></worksheet>
            """
    case .pptx:
        main = "ppt/presentation.xml"
        parts[main] = #"<p:presentation xmlns:p="\#(p)"><p:sldSz cx="9144000" cy="6858000"/></p:presentation>"#
        for i in 1...2 {
            parts["ppt/slides/slide\(i).xml"] = """
                <p:sld xmlns:p="\(p)" xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main">
                <p:cSld><p:spTree><p:nvGrpSpPr>
                <p:cNvPr id="6" name="Existing"/></p:nvGrpSpPr>
                <p:sp><p:txBody><a:p><a:r><a:rPr b="1"/><a:t>\(text)</a:t></a:r></a:p></p:txBody></p:sp>
                </p:spTree></p:cSld></p:sld>
                """
        }
    default: throw Problem.invalid
    }
    parts["[Content_Types].xml"] = """
        <Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
        <Override PartName="/\(main)" ContentType="application/xml"/></Types>
        """
    parts["_rels/.rels"] = #"<Relationships xmlns="\#(links)"/>"#
    return OfficeArchive(parts: parts.mapValues { Data($0.utf8) })
}

@Test func officeRoundTrip() throws {
    for format in [Format.docx, .xlsx, .pptx] {
        let source = try officeFixture(format).encoded()
        for style in [Style.hidden, .footer] {
            let mark = testMark(style, named: style == .footer)
            let output = try Codec(source, as: format).marked(mark)
            var zip = try OfficeArchive(output)
            let path: String
            switch format {
            case .docx: path = "word/footer1.xml"
            case .pptx: path = "ppt/slides/slide2.xml"
            default: path = "xl/worksheets/sheet1.xml"
            }
            for (name, data) in zip.parts where name.hasSuffix(".xml") || name.hasSuffix(".rels") {
                _ = try XMLDocument(data: data, options: .nodeLoadExternalEntitiesNever)
            }
            let content = try #require(zip.parts[path])
            let text = String(decoding: content, as: UTF8.self)
            #expect(text.contains("Existing"))
            if format == .xlsx { #expect(text.contains("SUM(B1:B2)")) }
            let parsed = try XMLDocument(data: content, options: .nodeLoadExternalEntitiesNever)
            #expect((parsed.rootElement()?.stringValue ?? "").contains("Zoë") == (style == .footer))
            #expect(try Office(output, format: format).codes == [testCode])
            zip.parts.removeValue(forKey: "docProps/core.xml")
            #expect(try Office(zip.encoded(), format: format).codes == [testCode])
        }
    }
}

@Test func officeRejectsUnsafeArchives() throws {
    for path in ["../bad", "/tmp/absolute", "C:\\tracking", "word/vbaProject.bin", "_xmlsignatures/sig1.xml"] {
        var zip = try officeFixture(.docx)
        zip.parts[path] = Data([1, 2])
        let data = try zip.encoded()
        #expect(throws: (any Error).self) { try Office(data, format: .docx) }
    }
    var zip = try officeFixture(.docx)
    zip.parts["word/document.xml"] = Data("<!DOCTYPE document><document/>".utf8)
    let dtd = try zip.encoded()
    #expect(throws: (any Error).self) { try Office(dtd, format: .docx) }
    let truncated = Data(dtd.prefix(120))
    #expect(throws: (any Error).self) { try OfficeArchive(truncated) }
}

@Test func layeredOffice() throws {
    let mark = Mark(code: testCode, recipient: "Studio", options: Options(style: .hidden, layered: true))
    for format in [Format.docx, .pptx, .xlsx] {
        let source = try officeFixture(format, text: passage).encoded()
        let plan = newPlan()
        let output = try Codec(source, as: format).marked(mark, plan: plan)
        let inspect = try Codec(output, as: format).inspect(layered: true)
        let signed = try plan.checked(inspect.evidence)
        let report = signed.compare(inspect.evidence)
        #expect(report.structure)
        var archive = try OfficeArchive(output)
        archive.parts.removeValue(forKey: "docProps/core.xml")
        archive.parts.removeValue(forKey: "docProps/custom.xml")
        let surviving = try Codec(archive.encoded(), as: format).inspect(layered: true)
        #expect(signed.compare(surviving.evidence).structure)
        if format == .xlsx {
            let part = try #require(archive.parts["xl/worksheets/sheet1.xml"])
            #expect(String(decoding: part, as: UTF8.self).contains("SUM(B1:B2)"))
            #expect(report.compared == 0)
            continue
        }
        #expect(report.spaces >= 48 && report.tracking >= 48)
        let path = format == .docx ? "word/document.xml" : "ppt/slides/slide1.xml"
        let bytes = try #require(archive.parts[path])
        let root = try #require(XMLDocument(data: bytes, options: .nodeLoadExternalEntitiesNever).rootElement())
        let paragraph = try #require(root.elements("p").first)
        let runs = (paragraph.children ?? []).compactMap { $0 as? XMLElement }.filter { $0.localName == "r" }
        let body = runs.compactMap { $0.child("t")?.stringValue }.joined()
        #expect(wordsOnly(body) == wordsOnly(passage))
        #expect(signed.compare(scan(body)).sufficient)
        for run in runs {
            let props = try #require(run.child("rPr"))
            if format == .docx {
                #expect(props.child("b") != nil && props.child("sz") != nil)
            } else {
                #expect(props.attribute(forName: "b")?.stringValue == "1")
            }
        }
        // Replace all special spaces and discard metadata and the second slide.
        let plain = String(decoding: bytes, as: UTF8.self).precomposedStringWithCompatibilityMapping
        archive.parts.removeValue(forKey: "ppt/slides/slide2.xml")
        archive.parts[path] = Data(plain.replacingOccurrences(of: #"<!--SLX1-.*?-->"#, with: "",
                                                              options: .regularExpression).utf8)
        let stripped = try Codec(archive.encoded(), as: format).inspect(layered: true)
        let native = signed.compare(stripped.evidence)
        #expect(!native.structure && native.spaces == 0 && native.tracking >= 48 && native.sufficient)
    }
}

@Test func glyphWidths() async throws {
    let vault = try Vault(url: nil, create: .software)
    let data = try officeFixture(.docx, text: passage).encoded()
    let doc = try await vault.add(Codec(data, as: .docx), name: "Report.docx")
    let style = Options(style: .hidden, layered: true, glyphWidths: true)
    let a = try await vault.issue(doc, to: "First", options: style)
    let b = try await vault.issue(doc, to: "Second", options: style)
    let count = try #require(a.recovery?.glyphs)
    #expect(count >= 48)
    let file = "word/document.xml"
    let marked = try OfficeArchive(try await vault.issuedBytes(a))
    let body = try #require(marked.parts[file])
    let root = try #require(XMLDocument(data: body, options: .nodeLoadExternalEntitiesNever).rootElement())
    let paragraph = try #require(root.elements("p").first)
    var restored = ""
    for run in try paragraph.elements("r") {
        guard let text = run.child("t"), let props = run.child("rPr") else { throw Problem.invalid }
        restored += text.stringValue ?? ""
        #expect(props.child("b") != nil && props.child("sz") != nil)
        props.child("spacing")?.detach()
    }
    #expect(wordsOnly(restored) == wordsOnly(passage))
    // Use a fresh package to discard every other identifier. Restore ordinary spacing.
    var clean = try officeFixture(.docx)
    let template = try #require(clean.parts[file])
    let target = try #require(XMLDocument(data: template, options: .nodeLoadExternalEntitiesNever).rootElement())
    let old = try #require(target.elements("p").first)
    paragraph.detach()
    let container = try #require(old.parent as? XMLElement)
    container.replaceChild(at: old.index, with: paragraph)
    let rebuilt = target.xmlString.precomposedStringWithCompatibilityMapping
    clean.parts[file] = Data(rebuilt.utf8)
    let folder = try temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: folder) }
    let path = folder.appending(path: "Reformatted.docx")
    try clean.encoded().write(to: path)
    let result = try await vault.trace(url: path)
    #expect(result.matches.map(\.receipt) == [a])
    let report = try #require(result.matches.first?.recovery)
    #expect(report.glyphs == count && report.tracking == 0 && report.spaces == 0 && !report.structure)
    #expect(a.id != b.id)
    #expect(result.matches.first?.codeMatched == false)
    clean.parts[file] = Data(rebuilt.replacingOccurrences(of: #"w:val="98""#, with: #"w:val="102""#).utf8)
    try clean.encoded().write(to: path)
    #expect(try await vault.trace(url: path).matches.isEmpty)
    let short = try await vault.add(Codec(officeFixture(.docx).encoded(), as: .docx), name: "Too short")
    await #expect(throws: (any Error).self) { try await vault.issue(short, to: "Test", options: style) }
    #expect(try await vault.library().receipts.count == 2)
}
