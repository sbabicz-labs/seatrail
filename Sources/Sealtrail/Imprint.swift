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

    static func qrBlock(_ code: String, seal: Bool = false) throws -> CGImage {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(code.utf8)
        filter.correctionLevel = seal ? "Q" : "M"
        guard var image = filter.outputImage else { throw Problem.invalid }
        if seal {
            let tint = CIFilter.falseColor()
            tint.inputImage = image
            tint.color0 = CIColor(cgColor: PageSeal.dark)
            tint.color1 = CIColor(cgColor: PageSeal.light)
            guard let tinted = tint.outputImage else { throw Problem.invalid }
            image = tinted
        }
        guard let block = CIContext().createCGImage(image, from: image.extent) else { throw Problem.invalid }
        return block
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
            let block = try qrBlock(mark.code)
            ctx.interpolationQuality = .none
            let units = floor(band / (CGFloat(block.width) + 8))
            let side = units * CGFloat(block.width)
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

/// Two high-contrast symbols live outside the content so the page can be scanned in grayscale.
struct PrintMargin {
    private let symbol: CGImage

    init(_ plan: LayerPlan) throws {
        let filter = CIFilter.aztecCodeGenerator()
        filter.message = Data(plan.printTag().utf8)
        filter.correctionLevel = 33
        guard let image = filter.outputImage, let block = CIContext().createCGImage(image, from: image.extent)
        else { throw Problem.invalid }
        symbol = block
    }

    // Core Image includes a quiet border. Leave one extra module on each side.
    private var cells: CGFloat { CGFloat(symbol.width + 2) }

    func width(for size: CGSize, pdf: Bool) -> CGFloat {
        if pdf { return min(82, max(52, min(size.width, size.height) * 0.135)) }
        let scale = (min(size.width, size.height) * 0.135 / cells).rounded()
        return cells * min(12, max(6, scale))
    }

    func draw(in ctx: CGContext, strip: CGRect) throws {
        guard strip.height >= 2 * strip.width else { throw Problem("This page is too short for print margins.") }
        let pad = strip.width / cells
        let side = strip.width - 2 * pad
        ctx.saveGState()
        defer { ctx.restoreGState() }
        ctx.setFillColor(CGColor(gray: 1, alpha: 1))
        ctx.fill(strip)
        ctx.interpolationQuality = .none
        ctx.setShouldAntialias(false)
        for y in [strip.minY, strip.maxY - strip.width] {
            ctx.draw(symbol, in: CGRect(x: strip.minX + pad, y: y + pad, width: side, height: side))
        }
    }
}

struct PageSeal {
    static let dark = CGColor(red: 0.32, green: 0, blue: 0.32, alpha: 1)
    static let light = CGColor(red: 0.68, green: 1, blue: 0.68, alpha: 1)
    private let block: CGImage

    init(_ plan: LayerPlan) throws {
        block = try Imprint.qrBlock(plan.tag(optical: true), seal: true)
    }

    func draw(in ctx: CGContext, box: CGRect, pdf: Bool, background: CGImage, printMargin: Bool = false) throws {
        let span = min(box.width, box.height)
        guard span >= (pdf ? 160 : 384) else {
            throw Problem("This page is too small for repeated seals. Use a larger copy or turn off layered recovery.")
        }
        let modules = CGFloat(block.width)
        // Resizing a widened image leaves fewer pixels for the seals in its body.
        let unit = pdf ? span * 0.15 / modules : max(printMargin ? 4 : 3, (span * 0.15 / modules).rounded())
        let side = unit * modules
        ctx.saveGState()
        defer { ctx.restoreGState() }
        ctx.interpolationQuality = .none
        ctx.setShouldAntialias(false)
        ctx.setAlpha(pdf ? 0.10 : 0.19)
        ctx.setFillColor(Self.light)
        let placements = try areas(in: box, side: side, image: background)
        for area in placements {
            let quiet = area.insetBy(dx: -4 * unit, dy: -4 * unit)
            ctx.addRect(quiet)
            ctx.addRect(area)
            ctx.drawPath(using: .eoFill)
            ctx.draw(block, in: area)
        }
    }
}

private extension PageSeal {
    // Use the lowest-variance patch in each region to keep seals away from text and fine detail.
    func areas(in box: CGRect, side: CGFloat, image: CGImage) throws -> [CGRect] {
        let n = 128
        guard let ctx = CGContext(data: nil, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n,
            space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue),
            let pixels = ctx.data?.assumingMemoryBound(to: UInt8.self) else { throw Problem.invalid }
        ctx.interpolationQuality = .high
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: n, height: n))
        ctx.flush()
        let scale = CGFloat(n)
        let a = max(1, Int((side * scale / box.width).rounded()))
        let b = max(1, Int((side * scale / box.height).rounded()))
        var result = [CGRect]()
        let pad = 4 * side / CGFloat(block.width)
        for (x, y) in [(64, 64), (26, 26), (102, 26), (26, 102), (102, 102)] {
            var best = Double.infinity
            var target = CGRect.zero
            for dy in stride(from: -12, through: 12, by: 4) {
                for dx in stride(from: -12, through: 12, by: 4) {
                    let left = x + dx - a / 2
                    let top = y + dy - b / 2
                    guard left >= a / 6, top >= b / 6, left + a + a / 6 <= n, top + b + b / 6 <= n else { continue }
                    var sum = 0, squares = 0
                    for row in top..<(top + b) {
                        for column in left..<(left + a) {
                            let v = Int(pixels[row * n + column])
                            sum += v
                            squares += v * v
                        }
                    }
                    let count = Double(a * b)
                    let score = (Double(squares) - Double(sum * sum) / count) / count + Double(dx * dx + dy * dy) * 0.1
                    if score < best {
                        let midX = box.minX + CGFloat(x + dx) * box.width / scale
                        let midY = box.maxY - CGFloat(y + dy) * box.height / scale
                        let area = CGRect(x: (midX - side / 2).rounded(), y: (midY - side / 2).rounded(),
                                          width: side, height: side)
                        guard box.contains(area.insetBy(dx: -pad, dy: -pad)),
                              !result.contains(where: { $0.intersects(area.insetBy(dx: -2 * pad, dy: -2 * pad)) })
                        else { continue }
                        target = area
                        best = score
                    }
                }
            }
            if !target.isEmpty { result.append(target) }
        }
        return result
    }
}
