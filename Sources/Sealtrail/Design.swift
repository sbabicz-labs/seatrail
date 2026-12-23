import SwiftUI

extension Color {
    init(rgb: Int) {
        self.init(.sRGB, red: Double(rgb >> 16 & 255) / 255, green: Double(rgb >> 8 & 255) / 255,
                  blue: Double(rgb & 255) / 255, opacity: 1)
    }

    init(day: Int, night: Int) {
        self.init(nsColor: NSColor(name: nil) { appearance in
            let dark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            return NSColor(Color(rgb: dark ? night : day))
        })
    }

    static let canvas = Color(day: 0xF5F6F3, night: 0x151D1E)
    static let paper = Color(day: 0xFFFFFF, night: 0x1F2A2B)
    static let ink = Color(day: 0x112F2D, night: 0xF3F8F5)
    static let muted = Color(day: 0x516763, night: 0xB0C1BE)
    static let hairline = Color(day: 0xDCE4DF, night: 0x354444)
    static let sea = Color(day: 0x056853, night: 0x83E1C2)
    static let foam = Color(day: 0xE4F4EB, night: 0x21443D)
    static let pine = Color(rgb: 0x10322F)
    static let lime = Color(rgb: 0xC2F8AA)
    static let amber = Color(day: 0x984511, night: 0xFFC27D)
}

extension Font {
    static func display(_ size: CGFloat) -> Font { .system(size: size, weight: .semibold, design: .serif) }
    static func label(_ size: CGFloat = 14) -> Font { .system(size: size, weight: .semibold) }
    static func mono(_ size: CGFloat = 12) -> Font { .system(size: size, weight: .medium, design: .monospaced) }
}

struct SealButton: ButtonStyle {
    var primary = true
    var compact = false
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.label(compact ? 13 : 14))
            .foregroundStyle(primary ? Color.white : .ink)
            .padding(.horizontal, compact ? 12 : 17)
            .frame(height: compact ? 34 : 43)
            .background(primary ? Color(rgb: 0x076551) : .paper, in: .rect(cornerRadius: compact ? 9 : 11))
            .overlay(RoundedRectangle(cornerRadius: compact ? 9 : 11)
                .strokeBorder(primary ? Color.black.opacity(0.06) : .hairline))
            .opacity(enabled ? (configuration.isPressed ? 0.75 : 1) : 0.48)
            .contentShape(.rect)
    }
}

extension ButtonStyle where Self == SealButton {
    static var action: SealButton { SealButton() }
    static var quiet: SealButton { SealButton(primary: false) }
    static var small: SealButton { SealButton(primary: false, compact: true) }
}

extension View {
    func panel(_ radius: CGFloat = 16) -> some View {
        background(Color.paper, in: .rect(cornerRadius: radius))
            .overlay(RoundedRectangle(cornerRadius: radius).strokeBorder(Color.hairline))
    }
}

struct Kicker: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text.uppercased()).font(.system(size: 10.5, weight: .bold)).tracking(1.45)
    }
}

struct Emblem: View {
    var body: some View {
        Canvas { context, size in
            let scale = min(size.width, size.height) / 100
            context.scaleBy(x: scale, y: scale)
            for i in 0..<6 {
                let offset = Double(i) * 7.1
                var ridge = Path()
                ridge.move(to: CGPoint(x: 10 + offset, y: 62 - offset * 0.31))
                ridge.addCurve(to: CGPoint(x: 90 - offset, y: 38 + offset * 0.31),
                    control1: CGPoint(x: 12 + offset, y: -4 + offset * 1.32),
                    control2: CGPoint(x: 89 - offset, y: -12 + offset * 1.32))
                context.stroke(ridge, with: .foreground, style: .init(lineWidth: 3.65, lineCap: .round))
                var returnRidge = Path()
                returnRidge.move(to: CGPoint(x: 90 - offset, y: 38 + offset * 0.31))
                returnRidge.addCurve(to: CGPoint(x: 20 + offset * 0.77, y: 79 - offset * 0.62),
                    control1: CGPoint(x: 90 - offset, y: 100 - offset * 1.15),
                    control2: CGPoint(x: 42 + offset * 0.15, y: 98 - offset * 1.05))
                if i < 5 {
                    context.stroke(returnRidge, with: .foreground, style: .init(lineWidth: 3.65, lineCap: .round))
                }
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityHidden(true)
    }
}

struct Brand: View {
    var body: some View {
        HStack(spacing: 10) {
            Emblem().foregroundStyle(Color.lime).frame(width: 36, height: 36)
            Text("Sealtrail").font(.display(25)).tracking(-0.85).foregroundStyle(.white)
        }
    }
}

struct Engraving: View {
    var body: some View {
        Canvas { context, size in
            let scale = min(size.width / 430, size.height / 365)
            context.translateBy(x: size.width / 2, y: size.height / 2)
            context.scaleBy(x: scale, y: scale)
            context.rotate(by: .degrees(-23))
            for i in 0..<68 {
                let f = Double(i) / 67
                let r = 7 + 163 * f
                var path = Path()
                let start = (i / 6).isMultiple(of: 2) ? 1.4 + f * 0.55 : 4.4 - f * 0.4
                for j in 0...360 {
                    let t = start + Double(j) * (6.18 - 0.2 * sin(11 * f)) / 360
                    let a = 1 + 0.086 * sin(3 * t + 6 * f) + 0.038 * sin(6 * t - 4 * f)
                    let p = CGPoint(x: r * a * cos(t) * 0.84 + 15 * sin(6 * f),
                                    y: r * a * sin(t) * 1.08 + 8 * sin(8 * f))
                    if j == 0 { path.move(to: p) } else { path.addLine(to: p) }
                }
                context.stroke(path, with: .color(.lime.opacity(0.84 - 0.5 * f)),
                               style: .init(lineWidth: i.isMultiple(of: 7) ? 1.6 : 0.88, lineCap: .round))
            }
        }
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }
}

struct CodeStrip: View {
    let code: String
    var body: some View {
        Canvas { ctx, size in
            let bits = code.compactMap { $0.hexDigitValue }
            let unit = size.width / CGFloat(max(1, bits.count * 5))
            var x = 0.0
            for digit in bits {
                for bit in 0..<4 {
                    let high = digit & (1 << bit) != 0
                    let h = high ? size.height : size.height * 0.44
                    let rect = CGRect(x: x, y: (size.height - h) / 2, width: unit * (high ? 0.87 : 0.56), height: h)
                    ctx.fill(Path(rect), with: .foreground)
                    x += unit
                }
                x += unit
            }
        }
        .accessibilityHidden(true)
    }
}
