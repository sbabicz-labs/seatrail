import Foundation
import PDFKit

struct Paper {
    let document: PDFDocument

    init(_ data: Data) throws {
        guard data.starts(with: Data("%PDF-".utf8)), let pdf = PDFDocument(data: data),
              !pdf.isEncrypted, !pdf.isLocked, pdf.pageCount > 0 else { throw Problem.invalid }
        guard pdf.pageCount <= 500 else { throw Problem.tooLarge }
        document = pdf
    }

    func codes(thorough: Bool, layered: Bool = false, readRows: (String) -> Void = { _ in }) throws -> Set<String> {
        let keywords = document.documentAttributes?[PDFDocumentAttribute.keywordsAttribute]
        var result = Mark.codes(in: (keywords as? [String])?.joined(separator: " ") ?? keywords as? String ?? "")
        for index in 0..<document.pageCount {
            guard let page = document.page(at: index) else { throw Problem.invalid }
            let text = page.string ?? ""
            result.formUnion(Mark.codes(in: text))
            let ocr = thorough && text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            if index < (thorough ? 5 : 1) && (layered || ocr) {
                let thumb = try raster(index: index, longest: 1800)
                if thorough && layered && !ocr && text.utf16.count <= 65_536 { readRows(text) }
                result.formUnion(Picture.visibleCodes(thumb, text: ocr, layered: layered, readRows: readRows))
            }
            if result.count > 64 { break }
        }
        return result
    }

    private func page(_ index: Int) throws -> (CGPDFPage, CGSize) {
        guard let ref = document.page(at: index)?.pageRef else { throw Problem.invalid }
        let box = ref.getBoxRect(.cropBox)
        var size = box.size
        if ref.rotationAngle % 180 != 0 { size = CGSize(width: box.height, height: box.width) }
        guard size.width.isFinite, size.height.isFinite, min(size.width, size.height) > 0,
              max(size.width, size.height) <= 14400 else { throw Problem.tooLarge }
        return (ref, size)
    }

    private func draw(_ ref: CGPDFPage, in ctx: CGContext, box: CGRect) {
        ctx.saveGState()
        ctx.clip(to: box)
        ctx.concatenate(ref.getDrawingTransform(.cropBox, rect: box, rotate: 0, preserveAspectRatio: true))
        ctx.drawPDFPage(ref)
        ctx.restoreGState()
    }

    func raster(index: Int = 0, longest: CGFloat = 900) throws -> CGImage {
        let (ref, size) = try page(index)
        let factor = longest / max(size.width, size.height)
        let w = max(1, Int(size.width * factor))
        let h = max(1, Int(size.height * factor))
        let ctx = try Picture.canvas(w, h)
        let box = CGRect(x: 0, y: 0, width: w, height: h)
        ctx.setFillColor(CGColor(gray: 1, alpha: 1))
        ctx.fill(box)
        // CGPDFPage fits smaller destinations but does not enlarge the page.
        ctx.scaleBy(x: CGFloat(w) / size.width, y: CGFloat(h) / size.height)
        draw(ref, in: ctx, box: CGRect(origin: .zero, size: size))
        guard let image = ctx.makeImage() else { throw Problem.invalid }
        return image
    }

    func marked(_ mark: Mark, plan: LayerPlan? = nil) throws -> Data {
        let seal = try plan.map(PageSeal.init)
        let margin = mark.options.usesMargin ? try plan.map(PrintMargin.init) : nil
        let output = NSMutableData()
        let info = [kCGPDFContextKeywords: mark.code, kCGPDFContextCreator: "Sealtrail"]
        guard let consumer = CGDataConsumer(data: output),
              let ctx = CGContext(consumer: consumer, mediaBox: nil, info as CFDictionary) else { throw Problem.invalid }
        for index in 0..<document.pageCount {
            try autoreleasepool {
                guard let input = document.page(at: index),
                      input.annotations.allSatisfy({ $0.type == "Link" }) else {
                    throw Problem("This PDF contains forms or annotations. Flatten a copy first, then add it again.")
                }
                let (ref, size) = try page(index)
                let band = Imprint.band(mark.options.style, width: size.width, pdf: true)
                let extra = margin?.width(for: size, pdf: true) ?? 0
                let content = CGSize(width: size.width, height: size.height + band)
                var paper = CGRect(x: 0, y: 0, width: size.width + extra, height: content.height)
                guard max(paper.width, paper.height) <= 14400 else { throw Problem.tooLarge }
                let box = Data(bytes: &paper, count: MemoryLayout<CGRect>.size)
                ctx.beginPDFPage([kCGPDFContextMediaBox: box] as CFDictionary)
                defer { ctx.endPDFPage() }
                let body = CGRect(origin: CGPoint(x: 0, y: band), size: size)
                draw(ref, in: ctx, box: body)
                try Imprint.draw(mark, in: ctx, size: content, band: band)
                try margin?.draw(in: ctx, strip: CGRect(x: size.width, y: 0, width: extra, height: paper.height))
                try seal?.draw(in: ctx, box: body, pdf: true, background: raster(index: index, longest: 384))
            }
            if output.length > Data.fileLimit { throw Problem.tooLarge }
        }
        ctx.closePDF()
        return output as Data
    }
}

extension Paper {
    // PDFKit often reports one ordinary space for several different typeset gaps.
    func readText(into evidence: inout LayerEvidence) {
        for index in 0..<min(5, document.pageCount) {
            guard let page = document.page(at: index), (1...65_536).contains(page.numberOfCharacters),
                  let text = page.string, text.utf16.count == page.numberOfCharacters else { continue }
            guard let rich = page.attributedString, rich.length == page.numberOfCharacters,
                  rich.string == text else { continue }
            let source = text as NSString
            var cursor = 0, skipped = 0
            var widths = [NSFont: [CGFloat]]()
            evidence.measured = true
            WordSpacing.read(text, into: &evidence, measure: { offset in
                // Line separators inserted in the extracted string may have no corresponding glyph.
                while cursor < offset {
                    let c = source.character(at: cursor)
                    if c == 10 || c == 13 { skipped += 1 }
                    cursor += 1
                }
                let position = offset - skipped
                guard position > 0 else { return [] }
                var box = page.characterBounds(at: position)
                // A ligature can consume two or three letters in a single glyph.
                if box.height != 0 {
                    for shift in 1...min(2, position) {
                        let candidate = page.characterBounds(at: position - shift)
                        if candidate.height == 0 && candidate.width > 0 {
                            box = candidate
                            skipped += shift
                            break
                        }
                    }
                }
                guard box.width.isFinite, box.width > 0, box.height == 0,
                      let font = rich.attribute(.font, at: offset - 1, effectiveRange: nil) as? NSFont,
                      font.pointSize > 0, font.pointSize.isFinite,
                      font == rich.attribute(.font, at: offset + 1, effectiveRange: nil) as? NSFont,
                      let width = Self.gapWidth(box.width, at: offset, in: source, font: font)
                else { return [] }
                if widths[font] == nil {
                    guard widths.count < 64 else { return [] }
                    widths[font] = WordSpacing.gaps.map { gap in
                        let value = NSAttributedString(string: gap, attributes: [.font: font])
                        let line = CTLineCreateWithAttributedString(value)
                        return CTLineGetTypographicBounds(line, nil, nil, nil) / font.pointSize
                    }
                }
                let residual = (widths[font] ?? []).map { abs($0 - width) }
                guard let best = residual.min(), best <= 0.055 else { return [] }
                return residual.indices.filter { residual[$0] <= best + 0.025 }
            }, width: { offset in
                guard let plain = rich.attribute(.font, at: offset - 1, effectiveRange: nil) as? NSFont,
                      let glyph = rich.attribute(.font, at: offset - 2, effectiveRange: nil) as? NSFont,
                      plain.fontName == "HelveticaNeue", glyph.fontName == plain.fontName,
                      abs(plain.pointSize - 12) < 0.001 else { return nil }
                // PDFKit reports the mean of the horizontal and vertical scales.
                let delta = glyph.pointSize - plain.pointSize
                return abs(abs(delta) - 0.12) < 0.001 ? delta > 0 : nil
            })
        }
    }

    // Remove the side bearings of the two adjoining glyphs, then express the gap in em units.
    private static func gapWidth(_ width: CGFloat, at offset: Int, in text: NSString, font: NSFont) -> CGFloat? {
        var letters = [text.character(at: offset - 1), text.character(at: offset + 1)]
        var glyphs = [CGGlyph](repeating: 0, count: 2)
        guard CTFontGetGlyphsForCharacters(font, &letters, &glyphs, 2) else { return nil }
        var bounds = [CGRect](repeating: .zero, count: 2)
        CTFontGetBoundingRectsForGlyphs(font, .horizontal, &glyphs, &bounds, 2)
        let advance = CTFontGetAdvancesForGlyphs(font, .horizontal, &glyphs, nil, 1)
        return (width - (advance - bounds[0].maxX) - bounds[1].minX) / font.pointSize
    }
}
