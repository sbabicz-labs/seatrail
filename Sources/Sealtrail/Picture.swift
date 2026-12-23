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

    func marked(_ mark: Mark) throws -> Data {
        let w = image.width
        let h = image.height
        let band = Int(Imprint.band(mark.options.style, width: CGFloat(w)))
        let ctx = try Self.canvas(w, h + band)
        ctx.draw(image, in: CGRect(x: 0, y: band, width: w, height: h))
        ctx.flush()
        guard let pixels = ctx.data?.assumingMemoryBound(to: UInt8.self) else { throw Problem.invalid }
        PixelMark.embed(mark.code, in: .init(start: pixels, count: w * h * 4), width: w, height: h)
        if band > 0 {
            try Imprint.draw(mark, in: ctx, size: CGSize(width: w, height: h + band), band: CGFloat(band))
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

    func codes(thorough: Bool, sizes: [RasterSize] = []) throws -> Set<String> {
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
            result.formUnion(Self.visibleCodes(image, text: result.isEmpty))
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

    static func visibleCodes(_ image: CGImage, text: Bool = true) -> Set<String> {
        var found = Set<String>()
        let request = VNDetectBarcodesRequest()
        request.symbologies = [.qr]
        let handler = VNImageRequestHandler(cgImage: image)
        if (try? handler.perform([request])) != nil {
            for barcode in request.results ?? [] {
                found.formUnion(Mark.codes(in: barcode.payloadStringValue ?? ""))
            }
        }
        if text && found.isEmpty {
            let ocr = VNRecognizeTextRequest()
            ocr.recognitionLevel = .accurate
            ocr.usesLanguageCorrection = false
            ocr.recognitionLanguages = ["en-US"]
            if (try? handler.perform([ocr])) != nil {
                for block in ocr.results ?? [] {
                    for line in block.topCandidates(3) { found.formUnion(Mark.codes(in: line.string)) }
                }
            }
        }
        return found
    }
}
