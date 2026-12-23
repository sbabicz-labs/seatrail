import Foundation

// A 128 × 80 tile repeats a 96-bit ID and a 64-bit error check.
// Each block carries one bit in the contrast between opposite quadrants.
enum PixelMark {
    static let width = 128
    static let height = 80

    static func embed(_ code: String, in pixels: UnsafeMutableBufferPointer<UInt8>, width w: Int, height h: Int) {
        let text = code.dropFirst(3).filter(\.isHexDigit)
        var bytes = Data()
        var hex = text[...]
        while hex.count >= 2, let byte = UInt8(hex.prefix(2), radix: 16) {
            bytes.append(byte)
            hex = hex.dropFirst(2)
        }
        guard bytes.count == 12, w >= width, h >= height else { return }
        bytes.append(bytes.digest.prefix(8))
        for y in stride(from: 0, through: h - 8, by: 8) {
            for x in stride(from: 0, through: w - 8, by: 8) {
                let bit = (y % height) / 8 * 16 + (x % width) / 8
                let sign = bytes[bit / 8] & (128 >> (bit % 8)) != 0 ? 1 : -1
                let start = (y * w + x) * 4
                let contrast = measure(UnsafeBufferPointer(pixels), start, w * 4) * sign
                // Leave transparent blocks and strong natural edges untouched.
                if abs(contrast) > 32 * 18 || contrast >= 32 * 6 { continue }
                let step = sign * min(8, (32 * 6 - contrast + 63) / 64)
                for line in 0..<8 {
                    let row = start + line * w * 4
                    for col in 0..<8 {
                        let delta = (line < 4) == (col < 4) ? step : -step
                        for channel in 0..<3 {
                            let pos = row + col * 4 + channel
                            pixels[pos] = UInt8(clamping: Int(pixels[pos]) + delta)
                        }
                    }
                }
            }
        }
    }

    private static func measure(_ pixels: UnsafeBufferPointer<UInt8>, _ start: Int, _ stride: Int) -> Int {
        var sum = 0
        for line in 0..<8 {
            let row = start + line * stride
            var halves = 0
            for col in 0..<8 {
                let pos = row + col * 4
                if pixels[pos + 3] != 255 { return 1 << 16 }
                let luminance = (Int(pixels[pos]) + 2 * Int(pixels[pos + 1]) + Int(pixels[pos + 2])) / 4
                halves += col < 4 ? luminance : -luminance
            }
            sum += line < 4 ? halves : -halves
        }
        return sum
    }

    static func read(_ pixels: UnsafeBufferPointer<UInt8>, width w: Int, height h: Int, aligned: Bool = false) -> String? {
        guard w >= width, h >= height else { return nil }
        // Try the original alignment first, then look for a shifted tile after cropping.
        for dy in 0..<(aligned ? 1 : 8) {
            for dx in 0..<(aligned ? 1 : 8) {
                var votes = [Int](repeating: 0, count: 160)
                for y in stride(from: dy, through: min(h, 640) - 8, by: 8) {
                    for x in stride(from: dx, through: min(w, 768) - 8, by: 8) {
                        let delta = measure(pixels, (y * w + x) * 4, w * 4)
                        guard abs(delta) <= 32 * 18, abs(delta) >= 32 else { continue }
                        votes[(y / 8 % 10) * 16 + x / 8 % 16] += delta > 0 ? 1 : -1
                    }
                }
                if votes.filter({ $0 == 0 }).count > 4 { continue }
                for ry in 0..<(aligned ? 1 : 10) {
                    for rx in 0..<(aligned ? 1 : 16) {
                        var bytes = Data(count: 20)
                        for bit in 0..<160 where votes[((bit / 16 + ry) % 10) * 16 + (bit + rx) % 16] > 0 {
                            bytes[bit / 8] |= 128 >> (bit % 8)
                        }
                        let code = bytes.prefix(12)
                        if code.digest.prefix(8) == bytes.suffix(8) { return Mark.format(code.hex) }
                    }
                }
            }
        }
        return nil
    }
}
