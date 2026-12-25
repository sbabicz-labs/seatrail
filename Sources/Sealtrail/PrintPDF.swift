import AppKit
import CoreText
import PDFKit

extension Paper {
    static func typeset(_ body: String, mark: Mark, plan: LayerPlan) throws -> Data {
        guard body.utf16.count <= 32_768 else { throw Problem.tooLarge }
        var glyphs = [(Int, Bool)]()
        let text = WordSpacing.marked(body, plan: plan, markdown: false) { index, slot in
            glyphs.append((index, plan.glyphWidth(slot)))
        }
        func font(_ scale: CGFloat) -> CTFont {
            var transform = CGAffineTransform(scaleX: scale, y: 1)
            return CTFontCreateWithName("HelveticaNeue" as CFString, 12, &transform)
        }
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = 4
        let value = NSMutableAttributedString(string: text, attributes: [
            .font: font(1), .paragraphStyle: paragraph, .ligature: 0
        ])
        let wide = font(1.02), narrow = font(0.98)
        for (index, high) in glyphs {
            value.addAttribute(.font, value: high ? wide : narrow, range: NSRange(location: index, length: 1))
        }

        let output = NSMutableData()
        let band = Imprint.band(mark.options.style, width: 524, pdf: true)
        var page = CGRect(x: 0, y: 0, width: 524, height: 842 - band)
        guard let consumer = CGDataConsumer(data: output),
              let ctx = CGContext(consumer: consumer, mediaBox: &page, nil) else { throw Problem.invalid }
        let frames = CTFramesetterCreateWithAttributedString(value)
        let path = CGPath(rect: page.insetBy(dx: 36, dy: 44), transform: nil)
        var cursor = 0
        for _ in 0..<5 where cursor < value.length {
            let frame = CTFramesetterCreateFrame(frames, CFRange(location: cursor, length: 0), path, nil)
            let range = CTFrameGetVisibleStringRange(frame)
            guard range.location == cursor, range.length > 0 else { throw Problem.invalid }
            ctx.beginPDFPage(nil)
            ctx.textMatrix = .identity
            CTFrameDraw(frame, ctx)
            ctx.endPDFPage()
            cursor += range.length
        }
        ctx.closePDF()
        guard cursor == value.length else { throw Problem("Print PDF fits up to five pages. Use a shorter memo.") }
        let paper = try Paper(output as Data)
        guard let extracted = paper.document.string,
              extracted.split(whereSeparator: \.isWhitespace) == body.split(whereSeparator: \.isWhitespace) else {
            throw Problem("The typeset PDF changed the text. Check for long words or unsupported characters.")
        }
        return try paper.marked(mark, plan: plan)
    }
}
