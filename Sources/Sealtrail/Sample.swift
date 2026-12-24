import CoreGraphics
import CoreText
import Foundation

extension Vault {
    func populateSample() throws {
        let paper = try add(Codec(Sample.report(), as: .pdf), name: "Northline · Field report.pdf")
        let brief = try add(Codec(Data("""
            Product review · 01

            The new field kit weighs 380 grams and packs down to 16 × 9 cm.
            In February we will pilot the new layout with three teams.

            Each team will carry the kit along a different section of the northern trail.
            Volunteers will record the weather and check the fasteners after every walk.
            At the end of the week the team will review notes from the shelter and the shore.
            The next design meeting will cover comfort and the storage space for field maps.

            Observations
            • The side pockets need a stronger lining.
            • The fasteners work well in cold weather.
            • Update the instructions before the next review.

            Field inventory · order optional

            - Pocket notebook
            - Mechanical pencil
            - Hand lens
            - Measuring tape
            - Waterproof map
            - Sample jars
            - Survey flags
            - Spare gloves
            - Reflective vest
            - First aid kit
            - Folding ruler
            - Charging cable
            - Spare batteries
            - Small compass
            - Weather meter
            - Digital camera
            - Waterproof labels
            - Field guide
            - Lens cloth
            - Tripod
            - Sample bags
            - Hand counter
            - Water bottle
            - Headlamp
            """.utf8), as: .txt), name: "Pilot programme.txt")
        _ = try issue(brief, to: "June Park", options: Options(named: true, layered: true))
        _ = try issue(paper, to: "Robin Patel", options: Options(style: .hidden))
        _ = try issue(paper, to: "Maya Chen", options: Options(style: .qr))
    }
}

enum Sample {
    static func report() throws -> Data {
        let data = NSMutableData()
        var sheet = CGRect(x: 0, y: 0, width: 530, height: 680)
        guard let consumer = CGDataConsumer(data: data),
              let ctx = CGContext(consumer: consumer, mediaBox: &sheet, nil) else { throw Problem.invalid }
        let sea = CGColor(red: 0.02, green: 0.32, blue: 0.29, alpha: 1)
        let mint = CGColor(red: 0.77, green: 0.95, blue: 0.67, alpha: 1)
        let white = CGColor(gray: 1, alpha: 1)
        func printLine(_ line: String, _ x: CGFloat, _ y: CGFloat, _ size: CGFloat, _ color: CGColor = Imprint.ink) {
            ctx.textPosition = CGPoint(x: x, y: y)
            CTLineDraw(Imprint.line(line, points: size, color: color), ctx)
        }
        ctx.beginPDFPage(nil)
        ctx.setFillColor(sea)
        ctx.fill(CGRect(x: 0, y: 297, width: 530, height: 383))
        ctx.saveGState()
        ctx.clip(to: CGRect(x: 0, y: 297, width: 530, height: 383))
        ctx.setStrokeColor(mint)
        ctx.setLineWidth(0.8)
        for i in 0..<68 {
            let n = CGFloat(i)
            ctx.move(to: CGPoint(x: -15, y: 245 + n * 2.1))
            ctx.addCurve(to: CGPoint(x: 550, y: 604 - n * 4.2),
                         control1: CGPoint(x: 335, y: 188 + n * 5.6),
                         control2: CGPoint(x: 230 + n * 1.2, y: 655 - n * 6))
            ctx.strokePath()
        }
        ctx.restoreGState()
        printLine("NORTHLINE     /     RESEARCH", 36, 630, 12, mint)
        printLine("Field report", 33, 550, 54, white)
        printLine("Winter edition    •    2026", 37, 519, 18, white)
        printLine("01     Observations", 35, 251, 19)
        printLine("Across the three study areas, the northern route showed the", 36, 218, 15)
        printLine("largest increase in winter traffic. The next survey begins in March.", 36, 196, 15)
        for (i, item) in ["North    82%", "East     64%", "West     51%"].enumerated() {
            let y = CGFloat(147 - i * 30)
            printLine(item, 37, y, 12)
            ctx.setFillColor(sea)
            ctx.fill(CGRect(x: 141, y: y - 1, width: [323, 252, 201][i], height: 10))
        }
        printLine("SAMPLE DOCUMENT     /     INTERNAL REVIEW", 36, 31, 9)
        ctx.endPDFPage()
        ctx.closePDF()
        return data as Data
    }
}
