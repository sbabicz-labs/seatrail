import Foundation

struct MarkdownBlocks {
    private var frontMatter = false
    private var fence: String?

    mutating func skip(_ line: String, first: Bool) -> Bool {
        if first && line == "---" { frontMatter = true; return true }
        if frontMatter {
            if line == "---" || line == "..." { frontMatter = false }
            return true
        }
        if let opening = fence {
            if line.hasPrefix(opening) && line.allSatisfy({ $0 == opening.first }) { fence = nil }
            return true
        }
        if line.hasPrefix("```") || line.hasPrefix("~~~") {
            fence = String(line.prefix { $0 == line.first })
            return true
        }
        return false
    }
}

/// Explicit opt-in only. Vary complete interchangeable items without changing their wording.
enum ListOrder {
    static let minimum = 20

    static func body(_ line: String) -> String? {
        guard let first = line.first, "-*+•".contains(first), line.dropFirst().first == " ",
              line.utf16.count <= 514, line.dropFirst(2).first?.isLetter == true else { return nil }
        return String(line.dropFirst(2))
    }

    private static func id(_ value: String) -> Data {
        let clean = value.precomposedStringWithCompatibilityMapping.lowercased()
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return Data(clean.utf8).digest.prefix(16)
    }

    static func shuffled(_ text: String, plan: LayerPlan, markdown: Bool) throws -> String {
        let lines = text.split(maxSplits: 65_536, omittingEmptySubsequences: false, whereSeparator: \.isNewline)
        var markup = MarkdownBlocks()
        var start = 0
        for index in lines.indices {
            let trimmed = lines[index].trimmingCharacters(in: .whitespaces)
            if markdown && markup.skip(trimmed, first: index == 0) { start = index + 1; continue }
            let last = index == lines.count - 1 && lines.count <= 65_536
            guard trimmed.isEmpty || last else { continue }
            let end = trimmed.isEmpty ? index : index + 1
            defer { start = index + 1 }
            guard (minimum...512).contains(end - start) else { continue }
            let block = lines[start..<end]
            guard let bullet = lines[start].first, block.allSatisfy({ $0.first == bullet }) else { continue }
            let ids = block.compactMap { body(String($0)).map(id) }
            guard ids.count == block.count, Set(ids).count == ids.count else { continue }
            let order = try plan.shuffle(ids)
            var output = String(text[..<lines[start].startIndex])
            for (offset, source) in order.enumerated() {
                let line = start + offset
                output += lines[start + source]
                if line + 1 < end { output += text[lines[line].endIndex..<lines[line + 1].startIndex] }
            }
            output += text[lines[end - 1].endIndex...]
            return output
        }
        throw Problem("Use a separate list of 20–512 distinct, single-line bullet items starting with words, or turn off list shuffling.")
    }

    static func preview(_ text: String, order: [Data]) -> String? {
        guard let first = order.first else { return nil }
        let lines = text.split(maxSplits: 65_536, omittingEmptySubsequences: false, whereSeparator: \.isNewline)
        guard let start = lines.firstIndex(where: { body(String($0)).map(id) == first }) else { return nil }
        return lines[start...].prefix(order.count).joined(separator: "\n")
    }

    // Pasting can flatten bullet lists or keep only the line breaks. Accept renumbered rows on read only.
    private static let item = try? NSRegularExpression(
        pattern: #"(?m)(?:(?<!\S)[-*+•]\h++|^\h*+(?:[0-9]{1,4}[.)]\h++|[–—]\h++)?)(\p{L}.{0,511}?)(?=\h{1,32}+[-*+•]\h|\r?$)"#)

    static func read(_ text: String, into order: inout [Data]) {
        let remaining = 4096 - order.count
        guard let item, remaining > 0 else { return }
        var result = [Data]()
        let source = text as NSString
        item.enumerateMatches(in: text, range: NSRange(location: 0, length: source.length)) { match, _, stop in
            guard let range = match?.range(at: 1) else { return }
            result.append(id(source.substring(with: range)))
            if result.count == remaining { stop.pointee = true }
        }
        order += result
    }

    static func match(_ signed: [Data], in sample: [Data]) -> Int {
        guard signed.count >= minimum, sample.count >= minimum else { return 0 }
        let known = Set(signed)
        let seen = sample.filter(known.contains)
        let unique = Set(seen)
        guard seen.count >= minimum, seen.count == unique.count, signed.filter(unique.contains) == seen else { return 0 }
        return seen.count
    }
}
