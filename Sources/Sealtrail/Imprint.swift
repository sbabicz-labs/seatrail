import CoreImage
import CoreImage.CIFilterBuiltins
import CoreText
import Foundation

enum Imprint {
    static let ink = CGColor(red: 0.14, green: 0.21, blue: 0.27, alpha: 1)

    static func band(_ style: Style, width: CGFloat, pdf: Bool = false) -> CGFloat {
        let scale = pdf ? 1 : min(6, max(1.5, width / 500))
        return switch style {
        case .hidden: 0
        case .footer: ceil(24 * scale)
        case .qr, .tiled: ceil(76 * scale)
        }
    }

    static func line(_ text: String, points: CGFloat, color: CGColor = ink) -> CTLine {
        let font = CTFontCreateWithName("HelveticaNeue-Medium" as CFString, points, nil)
        return CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): color
        ]))
    }

    static func draw(_ mark: Mark, in ctx: CGContext, size: CGSize, band: CGFloat) throws {
        let w = size.width
        let h = size.height
        ctx.saveGState()
        defer { ctx.restoreGState() }
        ctx.textMatrix = .identity
        guard band > 0 else {
            ctx.setTextDrawingMode(.invisible)
            ctx.textPosition = CGPoint(x: 2, y: 1)
            CTLineDraw(line(mark.code, points: 2), ctx)
            return
        }
        let qr = mark.options.style != .footer
        let scale = band / (qr ? 76 : 24)
        guard w >= (qr ? 204 : 156) else { throw Problem("This page is too narrow. Choose Invisible.") }
        if mark.options.style == .tiled {
            ctx.saveGState()
            ctx.clip(to: CGRect(x: 0, y: band, width: w, height: h - band))
            ctx.setAlpha(0.18)
            let tile = line(mark.label, points: 10 * scale)
            let span = CTLineGetTypographicBounds(tile, nil, nil, nil)
            let spacing = min(310 * scale, w * 0.88)
            for y in stride(from: band + 16 * scale, to: h, by: 110 * scale) {
                for x in stride(from: w * 0.04, to: w, by: spacing) {
                    ctx.saveGState()
                    ctx.translateBy(x: x, y: y)
                    ctx.rotate(by: .pi / 8)
                    let factor = min(1, spacing * 0.90 / max(1, span))
                    ctx.scaleBy(x: factor, y: factor)
                    ctx.textPosition = .zero
                    CTLineDraw(tile, ctx)
                    ctx.restoreGState()
                }
            }
            ctx.restoreGState()
        }
        ctx.setFillColor(CGColor(gray: 1, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: band))
        ctx.setFillColor(CGColor(gray: 0.86, alpha: 1))
        ctx.fill(CGRect(x: 0, y: band - scale * 0.5, width: w, height: scale * 0.5))
        if qr {
            let filter = CIFilter.qrCodeGenerator()
            filter.message = Data(mark.code.utf8)
            filter.correctionLevel = "M"
            guard let image = filter.outputImage,
                  let block = CIContext().createCGImage(image, from: image.extent) else { throw Problem.invalid }
            ctx.interpolationQuality = .none
            let units = floor(band / (image.extent.width + 8))
            let side = units * image.extent.width
            let pad = (band - side) / 2
            ctx.draw(block, in: CGRect(x: w - side - pad, y: pad, width: side, height: side))
        }
        let label = line(mark.label, points: (qr ? 10 : 8.5) * scale)
        let length = CTLineGetTypographicBounds(label, nil, nil, nil)
        let available = w - (qr ? band : 0) - 20 * scale
        let fit = min(1, available / max(1, length))
        ctx.translateBy(x: 10 * scale, y: band * 0.5 - 3 * scale * fit)
        ctx.scaleBy(x: fit, y: fit)
        ctx.textPosition = .zero
        CTLineDraw(label, ctx)
    }
}
