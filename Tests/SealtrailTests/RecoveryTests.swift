import AppKit
import CryptoKit
import Testing
@testable import Sealtrail

let passage = """
Harbor researchers meet at the boathouse each morning before the tide turns.
The team follows the northern shoreline and records the height of every wave.
Further along the coast volunteers collect fresh samples from sheltered coves.
Each crew keeps separate field notes so the measurements can be compared later.
When heavy weather arrives the vessels return early to the nearest safe port.
On clear evenings walkers often stop beside the old lighthouse to watch birds.
The final report brings these observations together with maps from local archives.
Readers can compare the summer survey with earlier work along the same route.
"""

func newPlan() -> LayerPlan {
    LayerPlan(secret: SymmetricKey(size: .bits256), salt: Data(repeating: 5, count: 32))
}

func scan(_ text: String) -> LayerEvidence {
    var evidence = LayerEvidence()
    WordSpacing.read(text, into: &evidence)
    return evidence
}

func wordsOnly(_ text: String) -> [String] {
    text.split(whereSeparator: \.isWhitespace).map(String.init)
}

@Test func proseEvidence() throws {
    let plan = newPlan()
    let text = WordSpacing.marked(passage, plan: plan, markdown: false)
    let signed = try plan.checked(scan(text))
    #expect(wordsOnly(text) == wordsOnly(passage))
    let mid = text.split(separator: "\n")[2...5].reversed().joined(separator: "\n")
    #expect(signed.compare(scan(mid)).sufficient)
    let normalized = text.precomposedStringWithCompatibilityMapping
    let result = signed.compare(scan(normalized))
    #expect(result.sufficient && result.pairs >= 48 && result.spaces == 0)
    #expect(!signed.compare(scan(wordsOnly(normalized).joined(separator: " "))).found)
    #expect(!signed.compare(scan(passage)).found)
    #expect(!signed.compare(scan(String(repeating: text.split(separator: "\n")[0] + "\n", count: 50))).found)
    let another = WordSpacing.marked(passage, plan: newPlan(), markdown: false)
    #expect(!signed.compare(scan(another)).found)
    #expect(!signed.compare(scan(another + "\n" + text)).found)
    #expect(!signed.compare(scan("Other matter from another source")).found)
}

@Test func avoidMarkup() throws {
    let sample = "---\r\nTitle for the project\r\n---\r\n```swift\r\nlet value = true\r\n```\r\n" +
        "A line with `code here` stays intact\r\nAn example https://example.org stays intact\r\n" +
        " | Table title | More text |\r\n    indented plain code\r\n" +
        "~~~~\r\n~~~\r\nCode with shorter fence stays untouched\r\n~~~~\r\n"
    let protected = WordSpacing.marked(sample + passage, plan: newPlan(), markdown: true)
    #expect(protected.hasPrefix(sample))
    #expect(protected != sample + passage)
}

@Test func enoughIndependentSignals() throws {
    let plan = newPlan()
    let text = WordSpacing.marked(String(repeating: "one two ", count: 120), plan: plan, markdown: false)
    #expect(throws: (any Error).self) { try plan.checked(scan(text)) }
    var complete = LayerEvidence()
    var observed = LayerEvidence()
    for index in 0..<64 {
        complete.record(index, channel: LayerEvidence.space, high: index.isMultiple(of: 2))
        observed.record(index, channel: LayerEvidence.space, high: index.isMultiple(of: 2))
        #expect(complete.compare(observed).sufficient == (index >= 47))
    }
    observed.record(0, channel: LayerEvidence.space, high: false)
    #expect(complete.compare(observed).sufficient)
    observed.record(1, channel: LayerEvidence.space, high: true)
    #expect(!complete.compare(observed).sufficient)
}

@Test func layeredTextIssuance() async throws {
    let folder = try temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: folder) }
    let args = ["--to", "Harbor", "--out", folder.path, "--layered", "--style", "hidden"]
    let hidden = try IssueRequest(args).options
    #expect(hidden == Options(style: .hidden, layered: true))
    #expect(throws: (any Error).self) { try IssueRequest(args + ["--layered"]) }
    #expect(throws: (any Error).self) { try Options(style: .hidden).validate(for: .txt) }
    for format in [Format.txt, .md, .rtf] {
        let text = format == .rtf ? "{\\rtf1\\ansi " + passage.replacingOccurrences(of: "\n", with: "\\par ") + "}" : passage
        let vault = try Vault(url: nil, create: .software)
        let original = try await vault.add(Codec(Data(text.utf8), as: format), name: "Report")
        let a = try await vault.issue(original, to: "First", options: hidden)
        let b = try await vault.issue(original, to: "Second", options: Options(layered: true))
        let url = folder.appending(path: a.filename)
        try await vault.export(a, to: url)
        let bytes = try Data(contentsOf: url)
        #expect(bytes.range(of: Data("First".utf8)) == nil)
        #expect(try Codec(url: url).codes().isEmpty)
        #expect(try await vault.trace(url: url).matches == [Match(receipt: a, exact: true)])
        await #expect(throws: Problem.marked) { try await vault.add(url: url) }
        let body: String
        if format == .rtf {
            body = try #require(NSAttributedString(rtf: bytes, documentAttributes: nil)).string
            #expect((a.recovery?.tracking ?? 0) >= 48)
        } else {
            body = String(decoding: bytes, as: UTF8.self)
            #expect((a.recovery?.pairs ?? 0) >= 48)
        }
        #expect(wordsOnly(body) == wordsOnly(passage))
        let clip = Data(body.split(separator: "\n").dropLast().joined(separator: "\n").utf8)
        let traced = try await vault.trace(excerpt: clip)
        #expect(traced.matches.map(\.receipt) == [a])
        #expect(traced.matches.first?.recovery?.sufficient == true)
        #expect(traced.matches.first?.codeMatched == false)
        let json = String(decoding: try JSONEncoder().encode(traced), as: UTF8.self)
        #expect(!json.contains("slots") && !json.contains("capsule") && !json.contains("salt"))
        let mixed = try await vault.trace(excerpt: clip + Data(("\n" + b.id).utf8))
        #expect(mixed.title == "Multiple marks found" && mixed.matches.count == 2)
        let stranger = try Vault(url: nil, create: .software)
        #expect(try await stranger.trace(excerpt: clip).matches.isEmpty)
        try await vault.remove(a)
        #expect(try await vault.trace(excerpt: clip).matches.isEmpty)
    }
    let vault = try Vault(url: nil, create: .software)
    let short = try await vault.add(Codec(Data("Short notice".utf8), as: .txt), name: "Notice")
    await #expect(throws: (any Error).self) { try await vault.issue(short, to: "Test", options: hidden) }
    #expect(try await vault.library().receipts.isEmpty)
    await #expect(throws: Problem.invalid) { try await vault.trace(excerpt: Data([0])) }
}

@Test func layeredCommand() async throws {
    let folder = try temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: folder) }
    let location = folder.appending(path: "library.sqlite3")
    #expect(try await Sealtrail.run(["demo"], location: location) == 0)
    #expect(!FileManager.default.fileExists(atPath: location.path))
    let vault = try Vault(url: nil, create: .software)
    let source = try await vault.add(Codec(Data(passage.utf8), as: .txt), name: "Report.txt")
    let status = try await Sealtrail.execute(["issue", source.id, "--to", "Team", "--style", "hidden",
                                              "--layered", "--out", folder.path], in: vault)
    #expect(status == 0)
    let copy = try #require(try await vault.library().receipts.first)
    let path = folder.appending(path: copy.filename)
    let text = try String(contentsOf: path, encoding: .utf8)
    try text.precomposedStringWithCompatibilityMapping.write(to: path, atomically: true, encoding: .utf8)
    #expect(try await Sealtrail.execute(["trace", path.path], in: vault) == 0)
    try passage.write(to: path, atomically: true, encoding: .utf8)
    #expect(try await Sealtrail.execute(["trace", path.path], in: vault) == 2)
}

@Test func unorderedListRecovery() async throws {
    let entries = (1...24).map { "- Equipment for field station \($0)" }
    let list = entries.joined(separator: "\r\n")
    let front = "---\r\nname: Unordered inventory\r\n---\r\n\r\n"
    let text = front + list + "\r\n\r\nEnd of inventory.\r\n"
    let options = Options(style: .hidden, layered: true, shuffleList: true)
    #expect(throws: (any Error).self) { try options.validate(for: .docx) }
    let dir = try temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: dir) }
    let args = ["--style", "hidden", "--shuffle-list", "--to", "Test", "--out", dir.path]
    #expect(throws: (any Error).self) { try IssueRequest(args) }
    #expect(try IssueRequest(args + ["--layered"]).options == options)
    let vault = try Vault(url: nil, create: .software)
    let doc = try await vault.add(Codec(Data(text.utf8), as: .md), name: "Inventory.md")
    let stamp = try await vault.stamp()
    let mark = Mark(code: stamp.code, recipient: "Test", options: options)
    let preview = try await vault.preview(doc, mark: mark, stamp: stamp)
    let first = try await vault.issue(doc, to: "Test", options: options, stamp: stamp)
    let second = try await vault.issue(doc, to: "Other", options: options)
    #expect(first.digest != second.digest && first.recovery?.listItems == 24)
    let url = dir.appending(path: first.filename)
    try await vault.export(first, to: url)
    let output = try String(contentsOf: url, encoding: .utf8)
    let shown = output.components(separatedBy: "\r\n").filter { $0.hasPrefix("- ") }.joined(separator: "\n")
    #expect(preview.1 == shown && preview.2 == first.recovery)
    #expect(output.hasPrefix(front) && output.components(separatedBy: "\r\n").count == text.components(separatedBy: "\r\n").count)
    let normalized = output.components(separatedBy: "\r\n").filter { $0.hasPrefix("- ") }.map { wordsOnly($0).joined(separator: " ") }
    #expect(normalized != entries && Set(normalized) == Set(entries))
    let clip = Data(normalized.dropFirst(4).joined(separator: " ").utf8)
    let match = try await vault.trace(excerpt: clip)
    let renamed = dir.appending(path: "renamed.bin")
    try clip.write(to: renamed)
    #expect(try await vault.trace(url: renamed) == match)
    #expect(match.matches.map(\.receipt) == [first])
    #expect(match.matches.first?.recovery?.listItems == 20)
    let bare = normalized.map { String($0.dropFirst(2)) }
    let numbered = bare.enumerated().map { "\($0 + 1). \($1)" }
    for lines in [bare, numbered] {
        let clipped = Data(lines.dropFirst(4).joined(separator: "\n").utf8)
        #expect(try await vault.trace(excerpt: clipped) == match)
    }
    let paragraphs = bare.joined(separator: "</w:t></w:r></w:p><w:p><w:r><w:t>")
    let pasted = try officeFixture(.docx, text: paragraphs).encoded()
    let word = dir.appending(path: "Pasted.docx")
    try pasted.write(to: word)
    #expect(try await vault.trace(url: word).matches.first?.recovery?.listItems == 24)
    #expect(try await vault.trace(excerpt: Data(bare.sorted().joined(separator: "\n").utf8)).matches.isEmpty)
    #expect(try await vault.trace(excerpt: Data(normalized.dropFirst(5).joined(separator: "\n").utf8)).matches.isEmpty)
    #expect(try await vault.trace(excerpt: Data(normalized.reversed().joined(separator: "\n").utf8)).matches.isEmpty)
    #expect(try await vault.trace(excerpt: Data((normalized + normalized).joined(separator: "\n").utf8)).matches.isEmpty)
    #expect(try await vault.trace(excerpt: Data(text.utf8)).matches.isEmpty)
    for invalid in ["~~~\n" + list + "\n~~~", list.replacingOccurrences(of: "- ", with: "1. "),
                    list + "\n  - Nested", list + "\n- Equipment for field station 1"] {
        #expect(throws: (any Error).self) { try ListOrder.shuffled(invalid, plan: newPlan(), markdown: true) }
    }
}

@Test func preExistingTypography() throws {
    let value = NSMutableAttributedString(string: passage, attributes: [.kern: 0.1])
    let plan = newPlan()
    WordSpacing.markRTF(value, plan: plan)
    #expect(value.string == passage)
    #expect(plan.intended.isEmpty)
    var sample = LayerEvidence()
    WordSpacing.readRTF(value, into: &sample)
    #expect(throws: (any Error).self) { try plan.checked(sample) }

    var unmarked = LayerEvidence()
    var issued = LayerEvidence()
    for i in 0..<100 {
        issued.record(i, channel: LayerEvidence.pair, high: false)
        unmarked.record(i, channel: LayerEvidence.pair, high: false)
    }
    unmarked.record(200, channel: LayerEvidence.pair, high: true)
    #expect(!issued.compare(unmarked).found)
}

@Test func signedLayerEvidence() throws {
    let key = try Identity(.software)
    let stamp = try key.generate()
    let plan = try key.layers(for: stamp)
    let mark = Mark(code: stamp.code, recipient: "Test", options: Options(style: .hidden, layered: true))
    let source = try Codec(Data(passage.utf8), as: .txt)
    let doc = Document(id: "1", name: "Test", format: .txt, size: source.data.count, added: .now, digest: source.data.digest)
    let bytes = try source.marked(mark, plan: plan)
    let sample = scan(String(decoding: bytes, as: UTF8.self))
    let evidence = try plan.checked(sample)
    var receipt = Receipt(document: doc, mark: mark, issued: .now, digest: bytes.digest)
    receipt.recovery = evidence.compare(evidence)
    let proof = try key.sign(receipt, stamp: stamp, evidence: evidence)
    var altered = try key.checkedClaim(proof)
    altered.evidence = nil
    let tampered = Proof(claim: try JSONEncoder().encode(altered), signature: proof.signature)
    #expect(throws: Problem.vault) { try key.checkedClaim(tampered) }
    let incomplete = try key.sign(receipt, stamp: stamp)
    #expect(throws: Problem.vault) { try key.checkedClaim(incomplete) }
    #expect(throws: Problem.vault) { try source.marked(mark) }
}
