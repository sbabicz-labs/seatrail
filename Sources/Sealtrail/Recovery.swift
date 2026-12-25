import CryptoKit
import Foundation

/// Only counts leave the vault. The signed observation table lives inside Proof.Claim.
struct RecoveryReport: Codable, Equatable {
    var spaces = 0
    var tracking = 0
    var pairs = 0
    var compared = 0
    var listItems = 0
    var measured = false
    var optical = false
    var structure = false
    var printMargin: Bool?
    var glyphs: Int?
    var wordChoices: Int?

    var supported: Int { spaces + tracking + pairs }
    var sufficient: Bool {
        compared >= 48 && compared - supported <= (compared - 48) / 10
    }
    var found: Bool {
        optical || printMargin == true || structure || sufficient || (glyphs ?? 0) >= 48 ||
            (wordChoices ?? 0) >= 48 || listItems >= ListOrder.minimum
    }
    var description: String {
        var labels = [String]()
        if optical { labels.append("Page seal") }
        if printMargin == true { labels.append("Print margin") }
        if structure { labels.append("Office structure") }
        if let glyphs { labels.append("Glyph widths · \(glyphs) pairs") }
        if let wordChoices { labels.append("\(wordChoices) word choices") }
        if listItems >= ListOrder.minimum { labels.append("Order of \(listItems) items") }
        if sufficient {
            if measured { labels.append("Estimated PDF spacing") }
            if !measured && spaces > 0 { labels.append("Word spaces") }
            if !measured && pairs > 0 { labels.append("Space pairs") }
            if tracking > 0 { labels.append("Character spacing") }
            labels.append("\(supported)/\(compared) signals")
        }
        return labels.joined(separator: " · ")
    }
}

/// Each of 4096 positions contributes at most one vote per independent channel.
/// A contradictory observation counts against a match, even if a good one is also present.
struct LayerEvidence: Codable, Equatable {
    static let count = 4096
    static let space: UInt8 = 0b0011
    static let tracking: UInt8 = 0b1100
    static let pair: UInt8 = 0b110000
    static let glyph: UInt8 = 0b11000000
    var tags = Set<String>()
    var order = [Data]()
    var measured = false
    private var slots = Data()
    var wording: [WordChoice]?
    var wordSample: Wording.Sample?

    private enum CodingKeys: String, CodingKey { case tags, order, measured, slots, wording }

    var isEmpty: Bool {
        tags.isEmpty && order.count < ListOrder.minimum && wordSample?.usable != true && wording == nil &&
            !slots.contains { $0 & 0b11101111 != 0 }
    }
    var valid: Bool {
        guard slots.isEmpty || slots.count == Self.count else { return false }
        guard let wording else { return true }
        return (2...512).contains(wording.count) && Set(wording.map(\.original)).count == wording.count &&
            wording.filter(\.changed).count == wording.count / 2 &&
            wording.allSatisfy { $0.original.count == 16 && $0.alternate.count == 16 && $0.original != $0.alternate }
    }

    mutating func record(_ index: Int, channel: UInt8, high: Bool) {
        if slots.isEmpty { slots = Data(repeating: 0, count: Self.count) }
        slots[index] |= channel & (high ? 0b10101010 : 0b01010101)
    }

    func compare(_ sample: Self) -> RecoveryReport {
        var result = RecoveryReport()
        if !order.isEmpty { result.listItems = ListOrder.match(order, in: sample.order) }
        if let wording {
            let count = sample.wordSample?.match(wording) ?? (sample.wording == wording ? wording.count : 0)
            if count > 0 { result.wordChoices = count }
        }
        for tag in tags.intersection(sample.tags) {
            if tag.hasPrefix("SLV1-") { result.optical = true }
            if tag.hasPrefix("SLP1-") { result.printMargin = true }
            if tag.hasPrefix("SLX1-") { result.structure = true }
        }
        guard valid, sample.valid, !slots.isEmpty, !sample.slots.isEmpty else { return result }
        for channel in [Self.space, Self.tracking, Self.pair, Self.glyph] {
            var expected: UInt8 = 0, observed: UInt8 = 0
            var compared = 0, supported = 0
            for (left, right) in zip(slots, sample.slots) where left & channel != 0 && right & channel != 0 {
                let a = left & channel
                let b = right & channel
                expected |= a
                observed |= b
                compared += 1
                if a == b && a != channel { supported += 1 }
            }
            // A uniform style or one unrelated double space cannot establish a pattern.
            guard expected == channel, observed == channel else { continue }
            // Keep glyph evidence independent of the spacing counts signed by earlier versions.
            if channel == Self.glyph {
                if compared >= 48 && compared == supported { result.glyphs = supported }
                continue
            }
            result.compared += compared
            if channel == Self.space { result.spaces = supported }
            else if channel == Self.pair { result.pairs = supported }
            else { result.tracking = supported }
        }
        result.measured = sample.measured && result.sufficient
        return result
    }

    // Only sign positions that the encoder deliberately wrote and read back unchanged.
    func confirmed(in sample: Self) -> Self {
        var copy = Self()
        copy.measured = sample.measured
        copy.tags = tags.intersection(sample.tags)
        if let wording, sample.wordSample?.match(wording) == wording.count { copy.wording = wording }
        if !order.isEmpty, ListOrder.match(order, in: sample.order) == order.count { copy.order = order }
        if valid && sample.valid && !slots.isEmpty && !sample.slots.isEmpty {
            copy.slots = Data(zip(slots, sample.slots).map { a, b in
                let same = a ^ b
                return (same & Self.space == 0 ? a & Self.space : 0)
                    | (same & Self.tracking == 0 ? a & Self.tracking : 0)
                    | (same & Self.pair == 0 ? a & Self.pair : 0)
                    | (same & Self.glyph == 0 ? a & Self.glyph : 0)
            })
        }
        return copy
    }

    static func isTag(_ value: String) -> Bool {
        value.utf8.count == 25 && (value.hasPrefix("SLV1-") || value.hasPrefix("SLP1-") || value.hasPrefix("SLX1-"))
            && value.utf8.dropFirst(5).allSatisfy { (48...57).contains($0) || (65...70).contains($0) }
    }
}

/// Short-lived per-copy choices. This is never part of the exported file or CLI output.
final class LayerPlan {
    private let choices: Data
    private let listKey: SymmetricKey
    private let extra: Data
    private let wordKey: SymmetricKey
    private(set) var intended = LayerEvidence()
    var gapBudget = 65_536
    var runBudget = 4_096

    init(secret: SymmetricKey, salt: Data) {
        let bits = HKDF<SHA256>.deriveKey(inputKeyMaterial: secret, salt: salt,
            info: Data("Sealtrail recovery v1".utf8), outputByteCount: 1536 + 20)
        choices = bits.withUnsafeBytes { Data($0) }
        extra = HKDF<SHA256>.deriveKey(inputKeyMaterial: secret, salt: salt,
            info: Data("Sealtrail print and glyphs v1".utf8), outputByteCount: 10 + 512).withUnsafeBytes { Data($0) }
        wordKey = HKDF<SHA256>.deriveKey(inputKeyMaterial: secret, salt: salt,
            info: Data("Sealtrail approved wording v1".utf8), outputByteCount: 32)
        listKey = HKDF<SHA256>.deriveKey(inputKeyMaterial: secret, salt: salt,
            info: Data("Sealtrail list order v1".utf8), outputByteCount: 32)
    }

    func apply(_ approval: Wording, to blocks: inout [String]) throws {
        var choices = approval.choices
        let ranks = choices.map { Data(HMAC<SHA256>.authenticationCode(for: $0.original, using: wordKey)) }
        let ranked = choices.indices.sorted { ranks[$0].lexicographicallyPrecedes(ranks[$1]) }
        for i in ranked.prefix(choices.count / 2) { choices[i].changed = true }
        try approval.apply(&blocks, selected: Set(choices.filter(\.changed).map(\.original)))
        intended.wording = choices
    }

    func shuffle(_ items: [Data]) throws -> [Int] {
        let ranks = items.map { Data(HMAC<SHA256>.authenticationCode(for: $0, using: listKey)) }
        let indices = items.indices.sorted { ranks[$0].lexicographicallyPrecedes(ranks[$1]) }
        intended.order = indices.map { items[$0] }
        guard intended.order != items else { throw Problem("Regenerate the trace code to get a different order.") }
        return indices
    }

    func tag(optical: Bool) -> String {
        let id = optical ? "SLV1-" + choices[1536..<1546].hex : "SLX1-" + choices.suffix(10).hex
        intended.tags.insert(id)
        return id
    }

    func printTag() -> String {
        let id = "SLP1-" + extra.prefix(10).hex
        intended.tags.insert(id)
        return id
    }

    func choice(_ position: Int, channel: UInt8) -> Bool {
        let plane = channel == LayerEvidence.space ? 0 : (channel == LayerEvidence.tracking ? 1 : 2)
        let bit = position + plane * LayerEvidence.count
        let high = choices[bit / 8] & (1 << (bit % 8)) != 0
        intended.record(position, channel: channel, high: high)
        return high
    }

    func glyphWidth(_ position: Int) -> Bool {
        let high = extra[10 + position / 8] & (1 << (position % 8)) != 0
        intended.record(position, channel: LayerEvidence.glyph, high: high)
        return high
    }

    func checked(_ sample: LayerEvidence, options: Options = Options()) throws -> LayerEvidence {
        let record = intended.confirmed(in: sample)
        guard record.wording == intended.wording else {
            throw Problem("The approved wording couldn’t be verified. Check for both alternatives in the same context.")
        }
        guard record.order == intended.order else {
            throw Problem("The list order couldn’t be verified. Check for repeated items or turn off list shuffling.")
        }
        guard sample.tags == intended.tags else {
            let missing = intended.tags.subtracting(sample.tags)
            if missing.contains(where: { $0.hasPrefix("SLP1-") }) {
                throw Problem("The print margin couldn’t be read back. Try a larger page or turn off the print option.")
            }
            if missing.contains(where: { $0.hasPrefix("SLV1-") }) {
                throw Problem("The faint page seal couldn’t be read back. Try a larger page or turn off layered recovery.")
            }
            throw Problem("The recovered identifiers differ from the expected marks. Check the original.")
        }
        let report = record.compare(record)
        if options.printPDF == true && !report.sufficient {
            throw Problem("This print PDF needs more varied prose to verify its spacing. Use a longer passage or turn off Print PDF.")
        }
        if options.usesGlyphWidths && (report.glyphs ?? 0) < 48 {
            throw Problem("Glyph widths need 48 distinct word pairs. Use longer prose or turn off this option.")
        }
        guard report.found else {
            throw Problem("Too little distinct prose for reliable recovery. Try a longer passage or turn off layered recovery and use Fine print.")
        }
        return record
    }
}
