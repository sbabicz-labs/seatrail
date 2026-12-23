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

    func codes(thorough: Bool) throws -> Set<String> {
        let keywords = document.documentAttributes?[PDFDocumentAttribute.keywordsAttribute]
        var result = Mark.codes(in: (keywords as? [String])?.joined(separator: " ") ?? keywords as? String ?? "")
        for index in 0..<document.pageCount {
            guard let page = document.page(at: index) else { throw Problem.invalid }
            result.formUnion(Mark.codes(in: page.string ?? ""))
            if thorough && page.string?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty != false && index < 5 {
                let thumb = try raster(index: index, longest: 1800)
                result.formUnion(Picture.visibleCodes(thumb))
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

    func marked(_ mark: Mark) throws -> Data {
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
                var paper = CGRect(x: 0, y: 0, width: size.width, height: size.height + band)
                let box = Data(bytes: &paper, count: MemoryLayout<CGRect>.size)
                ctx.beginPDFPage([kCGPDFContextMediaBox: box] as CFDictionary)
                defer { ctx.endPDFPage() }
                draw(ref, in: ctx, box: CGRect(origin: CGPoint(x: 0, y: band), size: size))
                try Imprint.draw(mark, in: ctx, size: paper.size, band: band)
            }
            if output.length > Data.fileLimit { throw Problem.tooLarge }
        }
        ctx.closePDF()
        return output as Data
    }
}
