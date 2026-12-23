import Foundation
import Testing
@testable import Sealtrail

private func fixture(_ format: Format) throws -> OfficeArchive {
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
            <w:document xmlns:w="\(w)" xmlns:r="\(rel)"><w:body><w:p><w:r><w:t>Test</w:t></w:r></w:p>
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
                <p:sld xmlns:p="\(p)"><p:cSld><p:spTree><p:nvGrpSpPr>
                <p:cNvPr id="6" name="Existing"/></p:nvGrpSpPr></p:spTree></p:cSld></p:sld>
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
        let source = try fixture(format).encoded()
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
        var zip = try fixture(.docx)
        zip.parts[path] = Data([1, 2])
        let data = try zip.encoded()
        #expect(throws: (any Error).self) { try Office(data, format: .docx) }
    }
    var zip = try fixture(.docx)
    zip.parts["word/document.xml"] = Data("<!DOCTYPE document><document/>".utf8)
    let dtd = try zip.encoded()
    #expect(throws: (any Error).self) { try Office(dtd, format: .docx) }
    let truncated = Data(dtd.prefix(120))
    #expect(throws: (any Error).self) { try OfficeArchive(truncated) }
}
