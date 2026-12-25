import Foundation
import ImageIO
import UniformTypeIdentifiers
import Vision

struct RasterSize: Codable, Hashable {
    let width: Int
    let height: Int
}

struct Picture {
    let image: CGImage
    let tags: Set<String>

    init(_ data: Data) throws {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let raw = CGImageSourceGetType(source) as String?, let type = UTType(raw),
              [UTType.png, .jpeg, .tiff, .gif, .bmp, .heic, .heif, .webP].contains(where: { type.conforms(to: $0) }),
              CGImageSourceGetCount(source) == 1,
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let w = properties[kCGImagePropertyPixelWidth] as? Int,
              let h = properties[kCGImagePropertyPixelHeight] as? Int,
              w > 0, h > 0 else { throw Problem.invalid }
        guard max(w, h) <= 16384, w * h <= 32_000_000 else { throw Problem.tooLarge }
        let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: max(w, h)]
        guard let decoded = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
              CGImageSourceGetStatusAtIndex(source, 0) == .statusComplete else { throw Problem.invalid }
        image = decoded
        let png = properties[kCGImagePropertyPNGDictionary] as? [CFString: Any]
        tags = Mark.codes(in: png?[kCGImagePropertyPNGDescription] as? String ?? "")
    }

    static func canvas(_ w: Int, _ h: Int) throws -> CGContext {
        guard w > 0, h > 0, w <= 17000, h <= 17000, w * h <= 34_000_000,
              let space = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue)
        else { throw Problem.tooLarge }
        return ctx
    }

    func marked(_ mark: Mark, plan: LayerPlan? = nil) throws -> Data {
        let w = image.width
        let h = image.height
        let band = Int(Imprint.band(mark.options.style, width: CGFloat(w)))
        let margin = mark.options.printMargin == true ? try plan.map(PrintMargin.init) : nil
        let extra = Int(margin?.width(for: CGSize(width: w, height: h), pdf: false) ?? 0)
        guard w + extra <= 16384, h + band <= 16384, (w + extra) * (h + band) <= 32_000_000
        else { throw Problem.tooLarge }
        let ctx = try Self.canvas(w + extra, h + band)
        ctx.draw(image, in: CGRect(x: 0, y: band, width: w, height: h))
        ctx.flush()
        guard let pixels = ctx.data?.assumingMemoryBound(to: UInt8.self) else { throw Problem.invalid }
        PixelMark.embed(mark.code, in: .init(start: pixels, count: ctx.width * h * 4), width: ctx.width, height: h)
        try margin?.draw(in: ctx, strip: CGRect(x: w, y: 0, width: extra, height: h + band))
        if band > 0 {
            try Imprint.draw(mark, in: ctx, size: CGSize(width: w, height: h + band), band: CGFloat(band))
        }
        if let plan {
            try PageSeal(plan).draw(in: ctx, box: CGRect(x: 0, y: band, width: w, height: h),
                                    pdf: false, background: image, printMargin: margin != nil)
        }
        let output = NSMutableData()
        guard let stamped = ctx.makeImage(),
              let dest = CGImageDestinationCreateWithData(output, UTType.png.identifier as CFString, 1, nil)
        else { throw Problem.invalid }
        let tags = [kCGImagePropertyPNGDictionary: [kCGImagePropertyPNGDescription: mark.code]]
        CGImageDestinationAddImage(dest, stamped, tags as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { throw Problem.invalid }
        return output as Data
    }

    func codes(thorough: Bool, layered: Bool = false, sizes: [RasterSize] = [],
               readRows: (String) -> Void = { _ in }) throws -> Set<String> {
        var result = tags
        let w = image.width
        let h = image.height
        if w >= PixelMark.width && h >= PixelMark.height {
            let ctx = try Self.canvas(w, h)
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
            ctx.flush()
            if let pixels = ctx.data?.assumingMemoryBound(to: UInt8.self),
               let id = PixelMark.read(.init(start: pixels, count: w * h * 4), width: w, height: h) {
                result.insert(id)
            }
        }
        if thorough {
            result.formUnion(try rescaledCodes(sizes))
        }
        if thorough || layered {
            result.formUnion(Self.visibleCodes(image, text: thorough && result.isEmpty, layered: layered, readRows: readRows))
        }
        return result
    }

    // Recover the original block grid after a proportional resize. Never match by size alone.
    func rescaledCodes(_ sizes: [RasterSize]) throws -> Set<String> {
        var result = Set<String>()
        var tried = Set<RasterSize>()
        for target in sizes {
            let w = target.width
            let h = target.height
            guard w != image.width || h != image.height,
                  abs(Double(image.width) * Double(h) - Double(image.height) * Double(w)) <= Double(w + h),
                  w >= PixelMark.width, h >= PixelMark.height, tried.insert(target).inserted else { continue }
            let width = min(768, w)
            let height = min(640, h)
            let ctx = try Self.canvas(width, height)
            ctx.interpolationQuality = .high
            ctx.draw(image, in: CGRect(x: 0, y: height - h, width: w, height: h))
            ctx.flush()
            if let pixels = ctx.data?.assumingMemoryBound(to: UInt8.self),
               let code = PixelMark.read(.init(start: pixels, count: width * height * 4),
                                         width: width, height: height, aligned: true) {
                result.insert(code)
            }
            if tried.count == 12 { break }
        }
        return result
    }

    // Subtract neutral ink before scanning the complementary tints in a page seal.
    private static func chroma(_ image: CGImage) -> CGImage? {
        let scale = min(1, 2000 / Double(max(image.width, image.height)))
        let w = Int(Double(image.width) * scale)
        let h = Int(Double(image.height) * scale)
        guard let ctx = try? canvas(w, h), let p = ctx.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        ctx.flush()
        for i in stride(from: 0, to: w * h * 4, by: 4) {
            let signal = 2 * Int(p[i + 1]) - Int(p[i]) - Int(p[i + 2])
            let level = UInt8(clamping: 128 + 8 * signal)
            p[i] = level
            p[i + 1] = level
            p[i + 2] = level
            p[i + 3] = 255
        }
        return ctx.makeImage()
    }

    // Some Vision revisions need larger black and white modules after a JPEG resize.
    private static func printCorner(_ image: CGImage) -> CGImage? {
        let side = 384
        guard image.width < side,
              let ctx = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side,
                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue),
              let pixels = ctx.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
        ctx.interpolationQuality = .high
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
        ctx.flush()
        for i in 0..<(side * side) { pixels[i] = pixels[i] < 135 ? 0 : 255 }
        return ctx.makeImage()
    }

    static func visibleCodes(_ image: CGImage, text: Bool = true, layered: Bool = false,
                             readRows: (String) -> Void = { _ in }) -> Set<String> {
        var found = Set<String>()
        func scan(_ image: CGImage) {
            let request = VNDetectBarcodesRequest()
            request.symbologies = layered ? [.qr, .aztec] : [.qr]
            guard (try? VNImageRequestHandler(cgImage: image).perform([request])) != nil else { return }
            for barcode in request.results ?? [] {
                guard let value = barcode.payloadStringValue else { continue }
                if layered, LayerEvidence.isTag(value),
                   (barcode.symbology == .qr && value.hasPrefix("SLV1-")) ||
                   (barcode.symbology == .aztec && value.hasPrefix("SLP1-")) { found.insert(value) }
                found.formUnion(Mark.codes(in: value))
            }
        }
        func has(_ prefix: String) -> Bool { found.contains { $0.hasPrefix(prefix) } }
        func read(_ input: CGImage) {
            scan(input)
            if layered, !has("SLV1-"), let tint = chroma(input) { scan(tint) }
        }
        read(image)
        if layered {
            let w = image.width, h = image.height
            let short = min(w, h), long = max(w, h)
            // A strip can be easier to read without competing page symbols.
            if !has("SLP1-") && (short < 384 || has("SLV1-")) {
                let side = min(short, max(64, short / 2))
                for y in [0, h - side] where !has("SLP1-") {
                    if let corner = image.cropping(to: CGRect(x: w - side, y: y, width: side, height: side)) {
                        scan(corner)
                        if !has("SLP1-"), let bw = printCorner(corner) { scan(bw) }
                    }
                }
            }
            // Give a tiny seal more samples, or retry a full page at a different resolution.
            if !has("SLV1-") && (short < 384 || has("SLP1-")) {
                let scale = min(3, Double(long < 1500 ? 1800 : 1250) / Double(long))
                let width = Int((Double(w) * scale).rounded()), height = Int((Double(h) * scale).rounded())
                if let ctx = try? canvas(width, height) {
                    ctx.interpolationQuality = .high
                    ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
                    if let adjusted = ctx.makeImage() { read(adjusted) }
                }
            }
        }
        if text && !has("ST-") {
            let handler = VNImageRequestHandler(cgImage: image)
            let ocr = VNRecognizeTextRequest()
            ocr.recognitionLevel = .accurate
            ocr.usesLanguageCorrection = false
            ocr.recognitionLanguages = ["en-US"]
            if (try? handler.perform([ocr])) != nil {
                for block in ocr.results ?? [] {
                    let lines = block.topCandidates(3)
                    if layered, let first = lines.first { readRows(first.string) }
                    for line in lines { found.formUnion(Mark.codes(in: line.string)) }
                }
            }
        }
        return found
    }
}
