import Foundation

private let office = "http://schemas.openxmlformats.org/officeDocument/2006/relationships"
private let word = "http://schemas.openxmlformats.org/wordprocessingml/2006/main"
private let sheet = "http://schemas.openxmlformats.org/spreadsheetml/2006/main"
private let slide = "http://schemas.openxmlformats.org/presentationml/2006/main"
private let drawing = "http://schemas.openxmlformats.org/drawingml/2006/main"

extension XMLElement {
    func elements(_ name: String) throws -> [XMLElement] {
        try nodes(forXPath: ".//*[local-name()='\(name)']").compactMap { $0 as? XMLElement }
    }
    func child(_ name: String) -> XMLElement? {
        children?.compactMap { $0 as? XMLElement }.first { $0.localName == name }
    }
    func insert(_ element: XMLElement, before names: [String]) {
        insertChild(element, at: children?.firstIndex { names.contains($0.localName ?? "") } ?? childCount)
    }
}

struct Office {
    private var zip: OfficeArchive
    private let format: Format
    private let main: String

    init(_ data: Data, format: Format) throws {
        self.format = format
        main = switch format {
        case .docx: "word/document.xml"
        case .xlsx: "xl/workbook.xml"
        case .pptx: "ppt/presentation.xml"
        default: throw Problem.invalid
        }
        zip = try OfficeArchive(data)
        guard let types = zip.parts["[Content_Types].xml"], zip.parts["_rels/.rels"] != nil,
              let text = String(data: types, encoding: .utf8), text.contains("/" + main),
              !text.localizedCaseInsensitiveContains("macroEnabled"),
              !zip.parts.keys.contains(where: {
                  let path = $0.lowercased()
                  return path.hasPrefix("_xmlsignatures/") || path.contains("vbaproject") ||
                      path.contains("/activex/") || path.contains("/embeddings/")
              }) else { throw Problem.invalid }
        let doc = try part(main)
        let expected = switch format {
        case .docx: "document"
        case .pptx: "presentation"
        default: "workbook"
        }
        guard doc.localName == expected else { throw Problem.invalid }
    }

    private func part(_ path: String) throws -> XMLElement {
        guard let data = zip.parts[path], data.count <= 16 << 20, !data.contains(0),
              let text = String(data: data, encoding: .utf8),
              !text.contains("<!DOCTYPE"), !text.contains("<!ENTITY"),
              let root = try XMLDocument(xmlString: text, options: [.nodeLoadExternalEntitiesNever,
                  .nodePreserveWhitespace, .nodePreservePrefixes, .nodePreserveNamespaceOrder]).rootElement()
        else { throw Problem.invalid }
        return root
    }

    private mutating func save(_ root: XMLElement, at path: String) {
        zip.parts[path] = Data(root.xmlString(options: [.nodeCompactEmptyElement]).utf8)
    }

    var codes: Set<String> {
        var result = Set<String>()
        for (path, data) in zip.parts where path.hasSuffix(".xml") {
            guard let text = String(data: data, encoding: .utf8) else { continue }
            result.formUnion(Mark.codes(in: text.replacingOccurrences(of: "ST_", with: "ST-")))
            if result.count > 64 { break }
        }
        return result
    }

    // Only plain paragraphs in the document body. Never substitute in tables, links or fields.
    private func proseNodes(_ root: XMLElement) throws -> [XMLElement] {
        guard format == .docx, let body = root.child("body"), body.uri == word else { throw Problem.invalid }
        var nodes = [XMLElement]()
        var size = 0
        for case let paragraph as XMLElement in body.children ?? [] where paragraph.localName == "p" && paragraph.uri == word {
            let children = (paragraph.children ?? []).compactMap { $0 as? XMLElement }.filter { $0.localName != "pPr" }
            guard children.count == 1, let run = children.first, run.localName == "r", run.uri == word,
                  let t = run.child("t"), t.uri == word, t.children?.allSatisfy({ $0.kind == .text }) == true,
                  run.child("rPr")?.child("rPrChange") == nil, run.child("rPr")?.child("vanish") == nil,
                  (run.children?.filter { $0.kind == .element }.count ?? 0) == (run.child("rPr") == nil ? 1 : 2),
                  let text = t.stringValue, text.utf16.count <= 12_000 else { continue }
            size += text.utf8.count
            guard nodes.count < 4096, size <= 1 << 20 else { throw Problem.tooLarge }
            nodes.append(t)
        }
        return nodes
    }

    func prose() throws -> [String] {
        try proseNodes(part(main)).map { $0.stringValue ?? "" }
    }

    mutating func marked(_ mark: Mark, plan: LayerPlan? = nil, wording: Wording? = nil) throws -> Data {
        try addKeywords(mark.code)
        if let plan { try addRecovery(plan, glyphWidths: mark.options.glyphWidths == true, wording: wording) }
        switch format {
        case .docx: try markWord(mark)
        case .xlsx: try markSheets(mark)
        case .pptx: try markSlides(mark)
        default: throw Problem.invalid
        }
        return try zip.encoded()
    }

    private mutating func properties(at path: String, type: String, content: String, xml: String) throws -> XMLElement {
        if zip.parts[path] == nil {
            let properties = try XMLElement(xmlString: xml)
            let rels = try part("_rels/.rels")
            let types = try part("[Content_Types].xml")
            guard try !rels.elements("Relationship").contains(where: {
                $0.attribute(forName: "Type")?.stringValue == type
            }) else { throw Problem.invalid }
            rels.addChild(try XMLElement(xmlString:
                #"<Relationship Id="rId\#(UUID().uuidString)" Type="\#(type)" Target="\#(path)"/>"#))
            types.addChild(try XMLElement(xmlString:
                #"<Override PartName="/\#(path)" ContentType="\#(content)"/>"#))
            save(rels, at: "_rels/.rels")
            save(types, at: "[Content_Types].xml")
            return properties
        }
        return try part(path)
    }

    private mutating func addKeywords(_ code: String) throws {
        let path = "docProps/core.xml"
        let ns = "http://schemas.openxmlformats.org/package/2006/metadata/core-properties"
        let properties = try properties(at: path,
            type: "http://schemas.openxmlformats.org/package/2006/relationships/metadata/core-properties",
            content: "application/vnd.openxmlformats-package.core-properties+xml",
            xml: #"<cp:coreProperties xmlns:cp="\#(ns)"/>"#)
        if let keywords = properties.child("keywords") {
            keywords.stringValue = (keywords.stringValue ?? "") + " " + code
        } else {
            properties.addChild(try XMLElement(xmlString: #"<cp:keywords xmlns:cp="\#(ns)">\#(code)</cp:keywords>"#))
        }
        save(properties, at: path)
    }

    private mutating func markWord(_ mark: Mark) throws {
        let document = try part(main)
        guard let body = document.child("body"), document.uri == word else { throw Problem.invalid }
        let ids = try body.elements("bookmarkStart").compactMap { Int($0.attribute(forName: "w:id")?.stringValue ?? "") }
        let highest = ids.max() ?? 0
        guard highest < Int32.max else { throw Problem.invalid }
        let tag = "ST_" + mark.code.dropFirst(3).replacingOccurrences(of: "-", with: "")
        body.insertChild(try XMLElement(xmlString:
            #"<w:bookmarkStart xmlns:w="\#(word)" w:id="\#(highest+1)" w:name="\#(tag)"/>"#), at: 0)
        body.insertChild(try XMLElement(xmlString:
            #"<w:bookmarkEnd xmlns:w="\#(word)" w:id="\#(highest+1)"/>"#), at: 1)
        if mark.options.style != .hidden {
            let path = "word/_rels/document.xml.rels"
            let rels = try zip.parts[path] == nil
                ? XMLElement(xmlString: #"<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"/>"#)
                : part(path)
            let types = try part("[Content_Types].xml")
            var footers = Set<String>()
            for item in try rels.elements("Relationship")
                where item.attribute(forName: "Type")?.stringValue == office + "/footer" {
                guard let target = item.attribute(forName: "Target")?.stringValue, !target.contains(".."),
                      item.attribute(forName: "TargetMode")?.stringValue != "External" else { throw Problem.invalid }
                footers.insert(target.hasPrefix("/") ? String(target.dropFirst()) : "word/" + target)
            }
            for footer in footers {
                let root = try part(footer)
                guard root.localName == "ftr" else { throw Problem.invalid }
                root.addChild(try paragraph(mark.label))
                save(root, at: footer)
            }
            let section: XMLElement
            if let first = try body.elements("sectPr").first {
                section = first
            } else {
                section = try XMLElement(xmlString: #"<w:sectPr xmlns:w="\#(word)"/>"#)
                body.addChild(section)
            }
            let existing = try section.elements("footerReference").compactMap {
                $0.attribute(forName: "w:type")?.stringValue
            }
            let needed = ["default", "first", "even"].filter { !existing.contains($0) }
            if !needed.isEmpty {
                let id = "rId" + UUID().uuidString
                let filename = "footer-\(id).xml"
                let root = try XMLElement(xmlString: #"<w:ftr xmlns:w="\#(word)"/>"#)
                root.addChild(try paragraph(mark.label))
                save(root, at: "word/" + filename)
                types.addChild(try XMLElement(xmlString:
                    #"<Override PartName="/word/\#(filename)" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.footer+xml"/>"#))
                rels.addChild(try XMLElement(xmlString:
                    #"<Relationship Id="\#(id)" Type="\#(office)/footer" Target="\#(filename)"/>"#))
                for type in needed {
                    section.insertChild(try XMLElement(xmlString:
                        #"<w:footerReference xmlns:w="\#(word)" xmlns:r="\#(office)" w:type="\#(type)" r:id="\#(id)"/>"#), at: 0)
                }
            }
            save(rels, at: path)
            save(types, at: "[Content_Types].xml")
        }
        save(document, at: main)
    }

    private func paragraph(_ label: String) throws -> XMLElement {
        let p = try XMLElement(xmlString: """
            <w:p xmlns:w="\(word)"><w:pPr><w:jc w:val="right"/></w:pPr><w:r><w:rPr>
            <w:color w:val="607280"/><w:sz w:val="16"/></w:rPr><w:t/></w:r></w:p>
            """)
        p.child("r")?.child("t")?.stringValue = label
        return p
    }

    private mutating func markSheets(_ mark: Mark) throws {
        let workbook = try part(main)
        guard workbook.uri == sheet else { throw Problem.invalid }
        let names: XMLElement
        if let node = workbook.child("definedNames") {
            names = node
        } else {
            names = try XMLElement(xmlString: #"<definedNames xmlns="\#(sheet)"/>"#)
            workbook.insert(names, before: ["calcPr", "oleSize", "customWorkbookViews", "pivotCaches",
                "smartTagPr", "smartTagTypes", "webPublishing", "fileRecoveryPr", "webPublishObjects", "extLst"])
        }
        let tag = mark.code.replacingOccurrences(of: "-", with: "")
        names.addChild(try XMLElement(xmlString:
            #"<definedName xmlns="\#(sheet)" name="_\#(tag)" hidden="1">"\#(mark.code)"</definedName>"#))
        save(workbook, at: main)
        guard mark.options.style != .hidden else { return }
        let paths = zip.parts.keys.filter { $0.hasPrefix("xl/worksheets/") && $0.hasSuffix(".xml") }
        guard !paths.isEmpty else { throw Problem.invalid }
        for path in paths {
            let root = try part(path)
            let header: XMLElement
            if let node = root.child("headerFooter") {
                header = node
            } else {
                header = try XMLElement(xmlString: #"<headerFooter xmlns="\#(sheet)"/>"#)
                root.insert(header, before: ["rowBreaks", "colBreaks", "customProperties", "cellWatches",
                    "ignoredErrors", "smartTags", "drawing", "legacyDrawing", "legacyDrawingHF", "picture",
                    "oleObjects", "controls", "webPublishItems", "tableParts", "extLst"])
            }
            let order = ["oddHeader", "oddFooter", "evenHeader", "evenFooter", "firstHeader", "firstFooter"]
            for (index, name) in order.enumerated() where name.hasSuffix("Footer") {
                let foot: XMLElement
                if let existing = header.child(name) {
                    foot = existing
                } else {
                    foot = try XMLElement(xmlString: #"<\#(name) xmlns="\#(sheet)"/>"#)
                    header.insert(foot, before: Array(order.dropFirst(index + 1)))
                }
                let value = (foot.stringValue ?? "") + "&R&8 " + mark.label.replacingOccurrences(of: "&", with: "&&")
                guard value.utf16.count <= 255 else { throw Problem("The print footer is full. Choose Invisible.") }
                foot.stringValue = value
            }
            save(root, at: path)
        }
    }

    private mutating func markSlides(_ mark: Mark) throws {
        let presentation = try part(main)
        let size = presentation.child("sldSz")
        let width = Int(size?.attribute(forName: "cx")?.stringValue ?? "") ?? 9144000
        let height = Int(size?.attribute(forName: "cy")?.stringValue ?? "") ?? 6858000
        guard presentation.uri == slide, width > 300000, height > 300000 else { throw Problem.invalid }
        let paths = zip.parts.keys.filter { $0.hasPrefix("ppt/slides/") && $0.hasSuffix(".xml") }
        guard !paths.isEmpty else { throw Problem.invalid }
        for path in paths {
            let root = try part(path)
            guard let tree = root.child("cSld")?.child("spTree") else { throw Problem.invalid }
            let highest = try tree.elements("cNvPr").compactMap {
                Int($0.attribute(forName: "id")?.stringValue ?? "")
            }.max() ?? 0
            guard highest < Int32.max else { throw Problem.invalid }
            let hidden = mark.options.style == .hidden ? "1" : "0"
            let shape = try XMLElement(xmlString: """
                <p:sp xmlns:p="\(slide)" xmlns:a="\(drawing)">
                <p:nvSpPr><p:cNvPr id="\(highest+1)" name="\(mark.code)" hidden="\(hidden)"/>
                <p:cNvSpPr txBox="1"/><p:nvPr/></p:nvSpPr><p:spPr><a:xfrm>
                <a:off x="100000" y="\(height-255000)"/><a:ext cx="\(width-200000)" cy="245000"/>
                </a:xfrm><a:prstGeom prst="rect"><a:avLst/></a:prstGeom><a:noFill/></p:spPr>
                <p:txBody><a:bodyPr wrap="none" anchor="ctr"><a:normAutofit/></a:bodyPr><a:lstStyle/>
                <a:p><a:pPr algn="r"/><a:r><a:rPr sz="850"><a:solidFill><a:srgbClr val="657889"/>
                </a:solidFill></a:rPr><a:t/></a:r></a:p></p:txBody></p:sp>
                """)
            shape.child("txBody")?.child("p")?.child("r")?.child("t")?.stringValue = mark.label
            tree.insert(shape, before: ["extLst"])
            save(root, at: path)
        }
    }
}

private let customPath = "docProps/custom.xml"
private let customNS = "http://schemas.openxmlformats.org/officeDocument/2006/custom-properties"

extension Office {
    private var bodyParts: [String] {
        if format == .docx { return [main] }
        let prefix = format == .pptx ? "ppt/slides/" : "xl/worksheets/"
        return zip.parts.keys.filter { $0.hasPrefix(prefix) && $0.hasSuffix(".xml") }.sorted()
    }

    private mutating func addRecovery(_ plan: LayerPlan, glyphWidths: Bool, wording: Wording?) throws {
        let tag = plan.tag(optical: false)
        let root = try properties(at: customPath, type: office + "/custom-properties",
            content: "application/vnd.openxmlformats-officedocument.custom-properties+xml",
            xml: #"<Properties xmlns="\#(customNS)"/>"#)
        guard root.uri == customNS, root.localName == "Properties" else { throw Problem.invalid }
        let items = try root.elements("property")
        let highest = items.compactMap { Int($0.attribute(forName: "pid")?.stringValue ?? "") }.max() ?? 1
        guard highest >= 1, highest < Int32.max, !items.contains(where: {
            $0.attribute(forName: "name")?.stringValue?.lowercased() == "sealtrail"
        }) else { throw Problem("The custom properties conflict with Sealtrail. Use the original file.") }
        root.addChild(try XMLElement(xmlString: """
            <property xmlns="\(customNS)" fmtid="{D5CDD505-2E9C-101B-9397-08002B2CF9AE}" pid="\(highest + 1)" name="Sealtrail">
            <vt:lpwstr xmlns:vt="http://schemas.openxmlformats.org/officeDocument/2006/docPropsVTypes">\(tag)</vt:lpwstr></property>
            """))
        save(root, at: customPath)
        let paths = bodyParts
        guard !paths.isEmpty else { throw Problem.invalid }
        for path in paths {
            let body = try part(path)
            guard let comment = XMLNode.comment(withStringValue: tag) as? XMLNode else { throw Problem.invalid }
            body.addChild(comment)
            if let wording {
                let nodes = try proseNodes(body)
                var blocks = nodes.map { $0.stringValue ?? "" }
                try plan.apply(wording, to: &blocks)
                for (node, block) in Swift.zip(nodes, blocks) where node.stringValue != block { node.stringValue = block }
            }
            if format != .xlsx {
                try OfficeSpacing(uri: format == .docx ? word : drawing).mark(body, plan: plan, glyphWidths: glyphWidths)
            }
            save(body, at: path)
        }
    }

    func readEvidence(into evidence: inout LayerEvidence) throws {
        if zip.parts[customPath] != nil {
            for item in try part(customPath).elements("property") where item.uri == customNS {
                if let tag = item.child("lpwstr")?.stringValue, LayerEvidence.isTag(tag) {
                    evidence.tags.insert(tag)
                    guard evidence.tags.count <= 64 else { throw Problem.tooLarge }
                }
            }
        }
        for path in bodyParts {
            if format == .xlsx, zip.parts[path]?.range(of: Data("SLX1-".utf8)) == nil { continue }
            let body = try part(path)
            for node in body.children ?? [] where node.kind == .comment {
                if let tag = node.stringValue, LayerEvidence.isTag(tag) {
                    evidence.tags.insert(tag)
                    guard evidence.tags.count <= 64 else { throw Problem.tooLarge }
                }
            }
            if format != .xlsx {
                try OfficeSpacing(uri: format == .docx ? word : drawing).read(body, into: &evidence)
            }
        }
    }
}
