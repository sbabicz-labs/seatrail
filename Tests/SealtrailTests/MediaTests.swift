import CoreText
import Foundation
import ImageIO
import PDFKit
import Testing
import UniformTypeIdentifiers
@testable import Sealtrail

let testCode = "ST-102345-6789AB-CDEF12-A7BC3E"

func testMark(_ style: Style, named: Bool = false) -> Mark {
    Mark(code: testCode, recipient: "Zoë & Ren <Test>", options: Options(style: style, named: named))
}

func sampleImage() throws -> CGImage {
    let ctx = try Picture.canvas(768, 512)
    ctx.setFillColor(CGColor(gray: 1, alpha: 1))
    ctx.fill(CGRect(x: 0, y: 0, width: 768, height: 512))
    for i in 0..<60 {
        ctx.setFillColor(CGColor(red: 0.2, green: CGFloat(i) / 64, blue: 0.62, alpha: 1))
        ctx.fillEllipse(in: CGRect(x: i * 12, y: (i * 157 % 223) - 80, width: 121, height: 290))
    }
    return try #require(ctx.makeImage())
}

func imageFile(_ image: CGImage, jpeg: Bool = false) throws -> Data {
    let bytes = NSMutableData()
    let type: UTType = jpeg ? .jpeg : .png
    let dest = try #require(CGImageDestinationCreateWithData(bytes, type.identifier as CFString, 1, nil))
    CGImageDestinationAddImage(dest, image, [kCGImageDestinationLossyCompressionQuality: 0.82] as CFDictionary)
    try #require(CGImageDestinationFinalize(dest))
    return bytes as Data
}

@Test func imageAfterEdits() throws {
    let sample = try Picture(imageFile(sampleImage()))
    let hidden = try Picture(sample.marked(testMark(.hidden)))
    #expect(hidden.tags == [testCode])
    let clean = try Picture(imageFile(hidden.image))
    #expect(clean.tags.isEmpty)
    #expect(try clean.codes(thorough: false) == [testCode])
    let crop = try #require(clean.image.cropping(to: CGRect(x: 43, y: 19, width: 511, height: 363)))
    #expect(try Picture(imageFile(crop)).codes(thorough: false) == [testCode])
    #expect(try Picture(imageFile(clean.image, jpeg: true)).codes(thorough: false) == [testCode])
    #expect(try sample.codes(thorough: false).isEmpty)
    let down = try Picture.canvas(384, 256)
    down.interpolationQuality = .high
    down.draw(hidden.image, in: CGRect(x: 0, y: 0, width: 384, height: 256))
    let shrunk = try Picture(imageFile(#require(down.makeImage())))
    let knownSize = RasterSize(width: 768, height: 512)
    #expect(try shrunk.rescaledCodes([knownSize]) == [testCode])
    #expect(try sample.rescaledCodes([RasterSize(width: 384, height: 256)]).isEmpty)
}

@Test func traceResizedPhoto() async throws {
    let folder = try temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: folder) }
    let vault = try Vault(url: nil, create: .software)
    let doc = try await vault.add(Codec(imageFile(sampleImage()), as: .png), name: "photo.png")
    let receipt = try await vault.issue(doc, to: "Studio", options: Options(style: .hidden))
    let url = folder.appending(path: receipt.filename)
    try await vault.export(receipt, to: url)
    let encoded = try Picture(Data(contentsOf: url))
    let ctx = try Picture.canvas(384, 256)
    ctx.interpolationQuality = .high
    ctx.draw(encoded.image, in: CGRect(x: 0, y: 0, width: 384, height: 256))
    try imageFile(#require(ctx.makeImage())).write(to: url)
    #expect(try await vault.trace(url: url).matches == [Match(receipt: receipt, exact: false)])
}

@Test func cameraReadableMark() throws {
    let picture = try Picture(imageFile(sampleImage()))
    let qr = try Picture(picture.marked(testMark(.qr)))
    #expect(Picture.visibleCodes(qr.image, text: false) == [testCode])
}

func samplePDF() throws -> Data {
    let output = NSMutableData()
    var rect = CGRect(x: 0, y: 0, width: 540, height: 730)
    let consumer = try #require(CGDataConsumer(data: output))
    let ctx = try #require(CGContext(consumer: consumer, mediaBox: &rect, nil))
    for i in 1...2 {
        ctx.beginPDFPage(nil)
        ctx.textPosition = CGPoint(x: 20, y: 654)
        CTLineDraw(Imprint.line("Research report \(i)", points: 24), ctx)
        ctx.endPDFPage()
    }
    ctx.closePDF()
    return output as Data
}

@Test func paperAndScreenshots() throws {
    let paper = try Paper(samplePDF())
    #expect(try paper.codes(thorough: false).isEmpty)
    for style in Style.allCases {
        let encoded = try Paper(paper.marked(testMark(style)))
        #expect(encoded.document.pageCount == 2)
        #expect(try encoded.codes(thorough: false) == [testCode])
        for page in 0..<2 {
            let text = try #require(encoded.document.page(at: page)?.string)
            #expect(text.contains("Research report \(page + 1)"))
            #expect(Mark.codes(in: text) == [testCode])
        }
        if style == .hidden {
            #expect(try imageFile(paper.raster()) == imageFile(encoded.raster()))
        }
        if style == .qr {
            #expect(try Picture.visibleCodes(encoded.raster(longest: 1450), text: false) == [testCode])
        }
    }
}

@Test func textFormats() throws {
    for (format, text) in [(Format.txt, "Hi"), (.md, "## Hi"), (.rtf, #"{\rtf1\ansi Hi}"#)] {
        let data = try Codec(Data(text.utf8), as: format).marked(testMark(.footer, named: true))
        #expect(try Codec(data, as: format).codes() == [testCode])
    }
}
