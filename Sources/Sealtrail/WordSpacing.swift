import AppKit
import CryptoKit

/// Anchor the choices to adjacent words. An insertion shifts character offsets but leaves distant pairs intact.
enum WordSpacing {
    struct Change {
        let offset: Int
        let slot: Int
        let space: String
        let tracking: Bool?
    }

    // The low bit selects width, the high bit selects a pair.
    static let gaps = ["\u{2005}", "\u{2004}", "\u{2006}\u{200A}", "\u{2006}\u{2006}"]
    static let words = try? NSRegularExpression(pattern: #"[\p{L}\p{M}\p{N}_]+"#)

    private static func walk(_ text: String, writing: Bool, limit: Int,
                             _ visit: (Int, Int, String) -> Void) {
        guard limit > 0, let words else { return }
        let source = text as NSString
        var previous: NSRange?
        var remaining = limit
        withoutActuallyEscaping(visit) { visit in
            words.enumerateMatches(in: text, range: NSRange(location: 0, length: source.length)) { match, _, stop in
                guard let current = match?.range else { return }
                defer { previous = current }
                guard let left = previous, (2...64).contains(left.length), (2...64).contains(current.length) else { return }
                let offset = NSMaxRange(left)
                let distance = current.location - offset
                guard distance == 1 || (!writing && distance == 2) else { return }
                let gap = source.substring(with: NSRange(location: offset, length: distance))
                if writing && gap != " " { return }
                guard gap == " " || gap == "  " || gaps.contains(gap)
                else { return }
                let a = source.substring(with: left)
                let b = source.substring(with: current)
                guard a.allSatisfy(\.isLetter), b.allSatisfy(\.isLetter) else { return }
                let anchor = (a + "\0" + b).lowercased().precomposedStringWithCanonicalMapping
                let hash = SHA256.hash(data: Data(anchor.utf8))
                let slot = hash.withUnsafeBytes { (Int($0[0]) << 4) | Int($0[1] >> 4) }
                visit(offset, slot, gap)
                remaining -= 1
                if remaining == 0 { stop.pointee = true }
            }
        }
    }

    static func changes(_ text: String, plan: LayerPlan, plain: Bool = false,
                        eligible: (Int) -> Bool = { _ in true }) -> [Change] {
        var changes = [Change]()
        walk(text, writing: true, limit: plan.gapBudget) { offset, slot, _ in
            guard eligible(offset) else { return }
            let wide = plan.choice(slot, channel: LayerEvidence.space)
            let split = plain && plan.choice(slot, channel: LayerEvidence.pair)
            let space = gaps[(split ? 2 : 0) + (wide ? 1 : 0)]
            var pitch: Bool?
            if !plain && plan.runBudget > 0 {
                pitch = plan.choice(slot, channel: LayerEvidence.tracking)
                plan.runBudget -= 1
            }
            changes.append(Change(offset: offset, slot: slot, space: space, tracking: pitch))
        }
        plan.gapBudget -= changes.count
        return changes
    }

    static func read(_ text: String, into evidence: inout LayerEvidence, pitch: (Int) -> Bool? = { _ in nil },
                     measure: ((Int) -> [Int])? = nil, width: (Int) -> Bool? = { _ in nil }) {
        walk(text, writing: false, limit: measure == nil ? 131_072 : 4_096) { offset, slot, gap in
            if let wide = width(offset) { evidence.record(slot, channel: LayerEvidence.glyph, high: wide) }
            if gap == " ", let measure {
                let candidates = measure(offset)
                guard let first = candidates.first else { return }
                if candidates.allSatisfy({ $0 % 2 == first % 2 }) {
                    evidence.record(slot, channel: LayerEvidence.space, high: first % 2 == 1)
                }
                if candidates.allSatisfy({ $0 / 2 == first / 2 }) {
                    evidence.record(slot, channel: LayerEvidence.pair, high: first >= 2)
                }
                return
            }
            if let index = gaps.firstIndex(of: gap) {
                evidence.record(slot, channel: LayerEvidence.space, high: index % 2 == 1)
            }
            evidence.record(slot, channel: LayerEvidence.pair, high: gap.utf16.count == 2)
            if let high = pitch(offset) {
                evidence.record(slot, channel: LayerEvidence.tracking, high: high)
            }
        }
    }

    static func isProse(_ text: String) -> Bool {
        text.first?.isLetter == true && !text.contains("  ") &&
            text.rangeOfCharacter(from: CharacterSet(charactersIn: "\t`@/\\<>|{}[]=_*#")) == nil
    }

    // Limit edits to prose. Keep leading whitespace, line endings, code, links, tables and front matter intact.
    static func marked(_ text: String, plan: LayerPlan, markdown: Bool,
                       glyph: ((Int, Int) -> Void)? = nil) -> String {
        let source = text as NSString
        var output = ""
        var added = 0
        var cursor = 0
        var markup = MarkdownBlocks()
        while cursor < source.length, plan.gapBudget > 0 {
            var end = 0
            var content = 0
            source.getLineStart(nil, end: &end, contentsEnd: &content, for: NSRange(location: cursor, length: 0))
            let line = source.substring(with: NSRange(location: cursor, length: content - cursor))
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            var from = cursor
            let skip = markdown && markup.skip(trimmed, first: cursor == 0)
            let prose = ListOrder.body(line) ?? line
            if !skip, isProse(prose) {
                for change in changes(line, plan: plan, plain: true) {
                    let offset = cursor + change.offset
                    output += source.substring(with: NSRange(location: from, length: offset - from))
                    if let glyph, source.character(at: offset - 2) < 128 {
                        glyph(offset - 2 + added, change.slot)
                    }
                    output += change.space
                    added += change.space.utf16.count - 1
                    from = offset + 1
                }
            }
            output += source.substring(with: NSRange(location: from, length: end - from))
            cursor = end
        }
        output += source.substring(from: cursor)
        return output
    }

    static func markRTF(_ text: NSMutableAttributedString, plan: LayerPlan) {
        let edits = changes(text.string, plan: plan) { offset in
            text.attribute(.link, at: offset, effectiveRange: nil) == nil &&
                text.attribute(.kern, at: offset, effectiveRange: nil) == nil
        }
        for change in edits {
            let range = NSRange(location: change.offset, length: 1)
            text.mutableString.replaceCharacters(in: range, with: change.space)
            if let high = change.tracking {
                text.addAttribute(.kern, value: high ? 0.1 : -0.1, range: range)
            }
        }
    }

    static func readRTF(_ text: NSAttributedString, into evidence: inout LayerEvidence) {
        read(text.string, into: &evidence, pitch: { offset in
            guard let n = text.attribute(.kern, at: offset, effectiveRange: nil) as? NSNumber,
                  abs(abs(n.doubleValue) - 0.1) < 0.001 else { return nil }
            return n.doubleValue > 0
        })
    }
}
