import Foundation

/// Only the two context digests and the issued choice go into the signed proof.
struct WordChoice: Codable, Equatable {
    let original: Data
    let alternate: Data
    var changed = false

    static func digest(_ left: String, _ word: String, _ right: String) -> Data {
        let text = [left, word, right].joined(separator: "\0").lowercased().precomposedStringWithCanonicalMapping
        return Data(text.utf8).digest.prefix(16)
    }
}

/// A short-lived approval bound to the source. Offsets never come from the rules file.
struct Wording: Equatable {
    struct Site: Equatable {
        let block: Int
        let range: NSRange
        let left, word, right, replacement: String
        let before, after: String
        var choice: WordChoice {
            WordChoice(original: WordChoice.digest(left, word, right),
                       alternate: WordChoice.digest(left, replacement, right))
        }
    }
    let digest: Data
    let rules: String
    let sites: [Site]
    let choices: [WordChoice]

    init(_ rules: String, digest: Data, blocks: [String], markdown: Bool) throws {
        guard rules.utf8.count <= 8192 else { throw Problem("Use up to 8 KiB of word pairs.") }
        var replacements = [String: String]()
        var used = Set<String>()
        for row in rules.split(whereSeparator: \.isNewline) {
            let pair = row.components(separatedBy: "|").map { $0.trimmingCharacters(in: .whitespaces) }
            guard pair.count == 2, pair.allSatisfy({ Self.word($0) && used.insert($0.lowercased()).inserted }),
                  replacements.count < 64 else {
                throw Problem("Use up to 64 pairs, one per line. Enter two distinct words of 2–48 letters separated by |. Use each word only once.")
            }
            replacements[pair[0]] = pair[1]
        }
        guard !replacements.isEmpty else { throw Problem("Enter at least one word pair.") }

        var sites = [Site]()
        var choices = [WordChoice]()
        var seen = Set<Data>()
        var remaining = 65_536
        var original = Sample()
        for (index, block) in blocks.enumerated() {
            original.read(block)
            let source = block as NSString
            var cursor = 0
            var markup = MarkdownBlocks()
            while cursor < source.length, remaining > 0, sites.count <= 512 {
                var end = 0, content = 0
                source.getLineStart(nil, end: &end, contentsEnd: &content, for: NSRange(location: cursor, length: 0))
                let range = NSRange(location: cursor, length: content - cursor)
                let line = source.substring(with: range)
                defer { cursor = end }
                if markdown && markup.skip(line.trimmingCharacters(in: .whitespaces), first: cursor == 0) { continue }
                guard WordSpacing.isProse(line) else { continue }
                let row = line as NSString
                Self.windows(line, remaining: &remaining) { a, b, c in
                    guard sites.count <= 512, b.location == NSMaxRange(a) + 1, c.location == NSMaxRange(b) + 1,
                          row.character(at: b.location - 1) == 32, row.character(at: c.location - 1) == 32 else { return }
                    let word = row.substring(with: b)
                    guard let alternate = replacements[word] else { return }
                    let left = row.substring(with: a), right = row.substring(with: c)
                    guard Self.word(left), Self.word(right), replacements[left] == nil, replacements[right] == nil else { return }
                    guard let slice = Range(b, in: line) else { return }
                    let position = NSRange(location: range.location + b.location, length: b.length)
                    let start = line[..<slice.lowerBound].suffix(64)
                    let end = line[slice.upperBound...].prefix(76)
                    let before = start.startIndex == line.startIndex ? String(start) :
                        "…" + start.drop(while: { !$0.isWhitespace })
                    let after = end.endIndex == line.endIndex ? String(end) :
                        String(end[..<(end.lastIndex(where: \.isWhitespace) ?? end.endIndex)]) + "…"
                    let site = Site(block: index, range: position, left: left, word: word, right: right,
                                    replacement: alternate, before: String(before), after: after)
                    sites.append(site)
                    if seen.insert(site.choice.original).inserted { choices.append(site.choice) }
                }
            }
            guard remaining > 0, sites.count <= 512 else {
                throw Problem("Use fewer than 65,536 words and at most 512 eligible positions for approved wording.")
            }
        }
        guard Set(sites.map(\.word)) == Set(replacements.keys), choices.count >= 2 else {
            throw Problem("Use every source word in prose, with two or more distinct contexts in total. Each needs a word on either side. Check capitalization and avoid adjacent substitutions.")
        }
        guard !original.containsAlternative(choices) else {
            throw Problem("The document already uses both words in the same context. Choose a different pair.")
        }
        self.digest = digest
        self.rules = rules
        self.sites = sites
        self.choices = choices
    }

    private static func word(_ value: String) -> Bool {
        (2...48).contains(value.utf16.count) && value.allSatisfy(\.isLetter)
    }

    // Each site refers to a range in the original, so replace from the end of each block.
    func apply(_ blocks: inout [String], selected: Set<Data>) throws {
        for site in sites.reversed() where selected.contains(site.choice.original) {
            guard blocks.indices.contains(site.block), let range = Range(site.range, in: blocks[site.block]),
                  blocks[site.block][range] == site.word else { throw Problem.vault }
            blocks[site.block].replaceSubrange(range, with: site.replacement)
        }
    }

    private static func windows(_ text: String, remaining: inout Int,
                                visit: (NSRange, NSRange, NSRange) -> Void) {
        guard remaining > 0, let words = WordSpacing.words else { return }
        var first: NSRange?, second: NSRange?
        var budget = remaining
        withoutActuallyEscaping(visit) { visit in
            words.enumerateMatches(in: text, range: NSRange(text.startIndex..., in: text)) { match, _, stop in
                guard let range = match?.range else { return }
                defer { first = second; second = range }
                budget -= 1
                if budget == 0 { stop.pointee = true }
                guard let a = first, let b = second, a.length <= 48, b.length <= 48, range.length <= 48 else { return }
                visit(a, b, range)
            }
        }
        remaining = budget
    }

    /// Transient observations for copied prose, Office text, PDF text and OCR lines.
    struct Sample: Equatable {
        private var remaining = 131_072
        private var fragments = Set<Data>()
        var usable: Bool { fragments.count >= 48 }

        mutating func read(_ text: String) {
            let source = text as NSString
            Wording.windows(text, remaining: &remaining) { a, b, c in
                fragments.insert(WordChoice.digest(source.substring(with: a), source.substring(with: b), source.substring(with: c)))
            }
        }

        func containsAlternative(_ choices: [WordChoice]) -> Bool {
            choices.contains { fragments.contains($0.alternate) }
        }

        func match(_ choices: [WordChoice]) -> Int {
            var changed = 0, unchanged = 0
            for choice in choices {
                let original = fragments.contains(choice.original), alternate = fragments.contains(choice.alternate)
                if choice.changed ? original : alternate { return 0 }
                if alternate { changed += 1 }
                if original { unchanged += 1 }
            }
            // Neither an untouched source nor uniformly replacing every word should qualify.
            guard changed > 0, unchanged > 0 else { return 0 }
            let count = changed + unchanged
            if count >= 48 && min(changed, unchanged) < 12 { return 0 }
            return count
        }
    }
}
