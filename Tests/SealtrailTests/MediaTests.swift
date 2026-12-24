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

@Test func layeredMedia() throws {
    let source = try Codec(Sample.report(), as: .pdf)
    let plan = newPlan()
    let mark = Mark(code: testCode, recipient: "Studio", options: Options(style: .tiled, layered: true))
    let copy = try source.marked(mark, plan: plan)
    let scan = try Codec(copy, as: .pdf).inspect(layered: true)
    let signed = try plan.checked(scan.evidence)
    #expect(scan.codes == [testCode])
    #expect(signed.compare(scan.evidence).optical)
    let paper = try Paper(copy)
    #expect(paper.document.page(at: 0)?.string?.contains("Field report") == true)
    let image = try paper.raster(longest: 1800)
    let crop = try #require(image.cropping(to: CGRect(x: image.width / 4, y: image.height / 4,
                                                      width: image.width / 2, height: image.height / 2)))
    let jpeg = try Picture(imageFile(crop, jpeg: true))
    let detected = Picture.visibleCodes(jpeg.image, text: false, layered: true)
    #expect(detected == signed.tags)
    #expect(!detected.contains(testCode))
    #expect(throws: (any Error).self) { try plan.checked(LayerEvidence()) }

    let photo = try Codec(imageFile(sampleImage()), as: .png)
    let imagePlan = newPlan()
    let data = try photo.marked(mark, plan: imagePlan)
    let result = try Codec(data, as: .png).inspect(layered: true)
    let confirmed = try imagePlan.checked(result.evidence)
    #expect(confirmed.compare(result.evidence).optical)
    let stripped = try Picture(imageFile(Picture(data).image))
    #expect(stripped.tags.isEmpty)
    #expect(try stripped.codes(thorough: false) == [testCode])
    #expect(Picture.visibleCodes(stripped.image, text: false, layered: true).isSuperset(of: confirmed.tags))
    let small = try #require(sampleImage().cropping(to: CGRect(x: 0, y: 0, width: 200, height: 180)))
    let tiny = try Codec(imageFile(small), as: .png)
    #expect(throws: (any Error).self) { try tiny.marked(mark, plan: newPlan()) }
}

@Test func tracePageSeal() async throws {
    let folder = try temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: folder) }
    let vault = try Vault(url: nil, create: .software)
    let doc = try await vault.add(Codec(samplePDF(), as: .pdf), name: "Study.pdf")
    let a = try await vault.issue(doc, to: "West", options: Options(style: .hidden, layered: true))
    let b = try await vault.issue(doc, to: "East", options: Options(style: .hidden, layered: true))
    let url = folder.appending(path: a.filename)
    try await vault.export(a, to: url)
    let image = try Paper(Data(contentsOf: url)).raster(index: 1, longest: 1240)
    let screen = folder.appending(path: "screen.jpg")
    try imageFile(image, jpeg: true).write(to: screen)
    let trace = try await vault.trace(url: screen)
    #expect(trace.matches.map(\.receipt) == [a] && trace.matches.first?.recovery?.optical == true)
    #expect(trace.matches.first?.codeMatched == false)
    let tag = try #require(Picture.visibleCodes(image, text: false, layered: true).first)
    #expect(try await vault.trace(code: tag.lowercased()).matches.first?.receipt == a)
    let stranger = try Vault(url: nil, create: .software)
    let foreign = try await stranger.trace(url: screen)
    #expect(foreign.matches.isEmpty && foreign.unknown == [tag])
    #expect(try await vault.trace(code: b.id).matches.first?.receipt == b)
    #expect(try await vault.trace(code: "SLV1-00000000000000000000").matches.isEmpty)
    #expect(!String(decoding: try JSONEncoder().encode(trace), as: UTF8.self).contains(tag))
}

@Test func listFromScreenshot() async throws {
    let dir = try temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: dir) }
    let vault = try Vault(url: nil, create: .software)
    try await vault.populateSample()
    let doc = try #require(try await vault.library().documents.first { $0.format == .txt })
    let options = Options(style: .hidden, layered: true, shuffleList: true)
    let receipt = try await vault.issue(doc, to: "Field group", options: options)
    _ = try await vault.issue(doc, to: "Other group", options: options)
    let file = dir.appending(path: receipt.filename)
    try await vault.export(receipt, to: file)
    let text = try String(contentsOf: file, encoding: .utf8)
    let rows = text.split(separator: "\n").filter { $0.hasPrefix("- ") }
    #expect(rows.count == 24)
    let ctx = try Picture.canvas(850, 1540)
    ctx.setFillColor(CGColor(gray: 1, alpha: 1))
    ctx.fill(CGRect(x: 0, y: 0, width: 850, height: 1540))
    for (index, row) in rows.enumerated() {
        // Render without the original bullets, spacing, metadata or any trace code.
        let plain = row.dropFirst(2).split(whereSeparator: \.isWhitespace).joined(separator: " ")
        ctx.textPosition = CGPoint(x: 75, y: 1470 - 60 * index)
        CTLineDraw(Imprint.line(plain, points: 34), ctx)
    }
    let screenshot = dir.appending(path: "List.jpg")
    try imageFile(#require(ctx.makeImage()), jpeg: true).write(to: screenshot)
    let result = try await vault.trace(url: screenshot)
    #expect(result.matches.map(\.receipt) == [receipt])
    #expect((result.matches.first?.recovery?.listItems ?? 0) >= 20)
    #expect(result.matches.first?.codeMatched == false)
}

@Test func textPrintedToPDF() async throws {
    func printed(_ passage: String, font: String) throws -> Data {
        var box = CGRect(x: 0, y: 0, width: 880, height: 540)
        let data = NSMutableData()
        let consumer = try #require(CGDataConsumer(data: data))
        let ctx = try #require(CGContext(consumer: consumer, mediaBox: &box, nil))
        ctx.beginPDFPage(nil)
        for (i, line) in passage.split(whereSeparator: \.isNewline).enumerated() {
            ctx.textPosition = CGPoint(x: 24, y: 490 - 28 * i)
            let value = NSAttributedString(string: String(line), attributes: [
                NSAttributedString.Key(kCTFontAttributeName as String): CTFontCreateWithName(font as CFString, 14, nil)
            ])
            CTLineDraw(CTLineCreateWithAttributedString(value), ctx)
        }
        ctx.endPDFPage()
        ctx.closePDF()
        return data as Data
    }

    let dir = try temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: dir) }
    let vault = try Vault(url: nil, create: .software)
    let doc = try await vault.add(Codec(Data(passage.utf8), as: .txt), name: "Survey.txt")
    let options = Options(style: .hidden, layered: true)
    let copy = try await vault.issue(doc, to: "North", options: options)
    _ = try await vault.issue(doc, to: "South", options: options)
    let text = dir.appending(path: copy.filename)
    try await vault.export(copy, to: text)
    let marked = try String(contentsOf: text, encoding: .utf8)
    let pdf = dir.appending(path: "Printed.pdf")
    for font in ["HelveticaNeue-Medium", "Georgia"] {
        try printed(marked, font: font).write(to: pdf)
        let result = try await vault.trace(url: pdf)
        #expect(result.matches.map(\.receipt) == [copy])
        #expect(result.matches.first?.recovery?.measured == true)
        #expect(result.matches.first?.codeMatched == false)
        try printed(passage, font: font).write(to: pdf)
        #expect(try await vault.trace(url: pdf).matches.isEmpty)
    }
}
