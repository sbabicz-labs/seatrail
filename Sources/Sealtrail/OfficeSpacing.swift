import Foundation

/// Word expresses spacing in twentieths of a point and DrawingML in hundredths.
struct OfficeSpacing {
    let uri: String
    private var word: Bool { uri.contains("wordprocessingml") }

    func mark(_ body: XMLElement, plan: LayerPlan, glyphWidths: Bool) throws {
        for p in try body.elements("p") where p.uri == uri {
            if plan.gapBudget == 0 { break }
            // Leave fields, links, revision markup and complex paragraphs alone.
            let children = p.children?.compactMap { $0 as? XMLElement } ?? []
            let simple = ["pPr", "r", "endParaRPr", "proofErr", "bookmarkStart", "bookmarkEnd"]
            guard children.allSatisfy({ $0.uri == uri && simple.contains($0.localName ?? "")
                && $0.child("fldChar") == nil && $0.child("instrText") == nil }) else { continue }
            for run in children where run.localName == "r" {
                guard let t = run.child("t"), let text = t.stringValue, text.contains(" "),
                      text.utf16.count <= 12_000, t.uri == uri, t.children?.allSatisfy({ $0.kind == .text }) == true,
                      run.xmlString.utf8.count - text.utf8.count <= 1536,
                      (run.children?.filter { $0.kind == .element }.count ?? 0) == (run.child("rPr") == nil ? 1 : 2)
                else { continue }
                if let props = run.child("rPr") {
                    guard props.child("spacing") == nil, props.attribute(forName: "spc") == nil,
                          props.child("hlinkClick") == nil, props.child("hlinkMouseOver") == nil,
                          props.child("rPrChange") == nil, props.xmlString.utf8.count < 1024 else { continue }
                }
                let changes = WordSpacing.changes(text, plan: plan)
                guard !changes.isEmpty else { continue }
                let value = NSMutableString(string: text)
                for change in changes {
                    value.replaceCharacters(in: NSRange(location: change.offset, length: 1), with: change.space)
                }
                var start = 0
                for change in changes {
                    guard let high = change.tracking else { break }
                    guard let before = run.copy() as? XMLElement, let prefix = before.child("t"),
                          let gap = run.copy() as? XMLElement, let space = gap.child("t")
                    else { throw Problem.invalid }
                    let leading = value.substring(with: NSRange(location: start, length: change.offset - start))
                    prefix.stringValue = leading
                    if glyphWidths, word, leading.allSatisfy(\.isLetter),
                       before.child("rPr")?.child("w") == nil, before.child("rPr")?.child("fitText") == nil {
                        try setWidth(plan.glyphWidth(change.slot), on: before)
                    }
                    space.stringValue = change.space
                    if word, space.attribute(forName: "xml:space") == nil,
                       let attr = XMLNode.attribute(withName: "xml:space", stringValue: "preserve") as? XMLNode {
                        space.addAttribute(attr)
                    }
                    try setPitch(high, on: gap)
                    p.insertChild(before, at: run.index)
                    p.insertChild(gap, at: run.index)
                    start = change.offset + 1
                }
                t.stringValue = value.substring(from: start)
            }
        }
    }

    private func properties(on run: XMLElement) throws -> XMLElement {
        let props: XMLElement
        if let existing = run.child("rPr") {
            props = existing
        } else {
            let prefix = word ? "w" : "a"
            props = try XMLElement(xmlString: #"<\#(prefix):rPr xmlns:\#(prefix)="\#(uri)"/>"#)
            run.insertChild(props, at: 0)
        }
        return props
    }

    private func setWidth(_ wide: Bool, on run: XMLElement) throws {
        let element = try XMLElement(xmlString: #"<w:w xmlns:w="\#(uri)" w:val="\#(wide ? 102 : 98)"/>"#)
        try properties(on: run).insert(element, before: Self.afterWidth)
    }

    private static let afterWidth = ["kern", "position", "sz", "szCs", "highlight", "u", "effect", "bdr",
        "shd", "fitText", "vertAlign", "rtl", "cs", "em", "lang", "eastAsianLayout", "specVanish", "oMath", "rPrChange"]

    private func setPitch(_ high: Bool, on run: XMLElement) throws {
        let props = try properties(on: run)
        if word {
            let element = try XMLElement(xmlString:
                #"<w:spacing xmlns:w="\#(uri)" w:val="\#(high ? 2 : -2)"/>"#)
            props.insert(element, before: ["w"] + Self.afterWidth)
        } else {
            guard let attr = XMLNode.attribute(withName: "spc", stringValue: high ? "10" : "-10") as? XMLNode
            else { throw Problem.invalid }
            props.addAttribute(attr)
        }
    }

    func read(_ body: XMLElement, into evidence: inout LayerEvidence) throws {
        for p in try body.elements("p") where p.uri == uri {
            var text = ""
            var pitch = [Int: Bool]()
            var widths = [Int: Bool]()
            var offset = 0
            for case let run as XMLElement in p.children ?? [] {
                guard run.uri == uri, run.localName == "r", let element = run.child("t") else {
                    text.append("\n")
                    offset += 1
                    continue
                }
                var t = element.stringValue ?? ""
                // Foundation can retain a space-only text node exclusively in its serialized XML.
                if t.isEmpty, let name = element.name, element.xmlString.hasSuffix("> </\(name)>") { t = " " }
                let count = t.utf16.count
                if count == 1, let props = run.child("rPr") {
                    let value = word ? props.child("spacing")?.attribute(forLocalName: "val", uri: uri)?.stringValue
                                     : props.attribute(forName: "spc")?.stringValue
                    if value == (word ? "2" : "10") { pitch[offset] = true }
                    if value == (word ? "-2" : "-10") { pitch[offset] = false }
                }
                text += t
                offset += count
                if word, count > 0, let scale = run.child("rPr")?.child("w"), scale.uri == uri,
                   let value = scale.attribute(forLocalName: "val", uri: uri)?.stringValue,
                   value == "98" || value == "102" {
                    widths[offset] = value == "102"
                }
            }
            WordSpacing.read(text, into: &evidence, pitch: { pitch[$0] }, width: { widths[$0] })
            ListOrder.read(text, into: &evidence.order)
            evidence.wordSample?.read(text)
        }
    }
}
