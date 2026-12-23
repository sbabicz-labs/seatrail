import CryptoKit
import Foundation
import Security
import Testing
@testable import Sealtrail

func temporaryDirectory() throws -> URL {
    let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    return dir
}

@Test func differentRecipientsAndConflicts() async throws {
    let folder = try temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: folder) }
    let vault = try Vault(url: nil, create: .software)
    let text = Data("Quarterly figures\n".utf8)
    let doc = try await vault.add(Codec(text, as: .txt), name: "memo.txt")
    let a = try await vault.issue(doc, to: "Alice", options: Options())
    let b = try await vault.issue(doc, to: "Bob", options: Options(named: true))
    #expect(a.id != b.id && a.digest != b.digest)
    #expect(try await vault.original(doc).data == text)
    let url = folder.appending(path: "renamed.txt")
    try await vault.export(a, to: url)
    await #expect(throws: (any Error).self) { try await vault.export(b, to: url) }
    let permissions = try FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? Int
    #expect(permissions == 0o600)
    let link = folder.appending(path: "link.txt")
    try FileManager.default.createSymbolicLink(at: link, withDestinationURL: url)
    #expect(throws: (any Error).self) { try Data.readFile(link) }
    await #expect(throws: (any Error).self) { try await vault.export(b, to: link) }
    await #expect(throws: Problem.marked) { try await vault.add(url: url) }
    let bytes = try Data(contentsOf: url)
    #expect(bytes.range(of: Data("Alice".utf8)) == nil)
    #expect(try await vault.trace(url: url).matches == [Match(receipt: a, exact: true)])
    try (bytes + Data("edited".utf8)).write(to: url)
    #expect(try await vault.trace(url: url).matches == [Match(receipt: a, exact: false)])
    try (bytes + Data(b.id.utf8)).write(to: url)
    let conflicts = try await vault.trace(url: url)
    #expect(conflicts.matches.count == 2)
    #expect(conflicts.title == "Multiple marks found")
    try text.write(to: url)
    #expect(try await vault.trace(url: url).original == doc)
    try await vault.remove(doc)
    #expect(try await vault.library().documents.isEmpty)
    #expect(try await vault.trace(code: a.id.lowercased()).matches.first?.receipt == a)
    await #expect(throws: Problem.missing) { try await vault.issue(doc, to: "Charlie", options: Options()) }
    try await vault.remove(a)
    let forgotten = try await vault.trace(code: a.id)
    #expect(forgotten.matches.isEmpty && forgotten.unknown == [a.id])
    #expect(try await vault.library().receipts == [b])
}

@Test func receiptsAndHardware() throws {
    let modes: [Protection] = SecureEnclave.isAvailable ? [.software, .enclave] : [.software]
    for mode in modes {
        let identity = try Identity(mode)
        let stamp = try identity.generate()
        #expect(stamp.salt.count == 32 && stamp.capsule.count == 1568)
        #expect(stamp.code != (try identity.generate()).code)
        let mark = Mark(code: stamp.code, recipient: "Tester", options: Options())
        let doc = Document(id: "1", name: "demo", format: .txt, size: 2, added: Date(), digest: Data().digest)
        let receipt = Receipt(document: doc, mark: mark, issued: .now, digest: Data([1]).digest)
        let proof = try identity.sign(receipt, stamp: stamp)
        #expect(proof.signature.count == 4627)
        #expect(try identity.verify(proof) == receipt)
        #expect(throws: Problem.vault) { try identity.verify(Proof(claim: proof.claim + [0], signature: proof.signature)) }
        let wrong = try Identity(.software)
        #expect(throws: Problem.vault) { try wrong.verify(proof) }
        #expect(throws: Problem.vault) { try wrong.sign(receipt, stamp: stamp) }
    }
}

@Test func wrappingPrimitive() throws {
    for type in [kSecAttrKeyTypeECSECPrimeRandom, kSecAttrKeyTypeRSA] {
        let attributes: [CFString: Any] = [kSecAttrKeyType: type,
            kSecAttrKeySizeInBits: type == kSecAttrKeyTypeRSA ? 2048 : 256]
        let key = try #require(SecKeyCreateRandomKey(attributes as CFDictionary, nil))
        let token = try #require(TokenKey(key))
        let bytes = Data(repeating: 27, count: 32)
        let wrapped = try token.wrap(bytes)
        #expect(wrapped != bytes)
        #expect(try token.unwrap(wrapped) == bytes)
        #expect(throws: (any Error).self) { try token.unwrap(Data([1])) }
    }
}

@Test func safeOptions() throws {
    let dir = try temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: dir) }
    let req = try IssueRequest(["--to", "One", "--style", "qr", "--to", "Two", "--out", dir.path, "--named"])
    #expect(req.options == Options(style: .qr, named: true))
    #expect(req.names == ["One", "Two"])
    #expect(throws: (any Error).self) { try IssueRequest(["--to", "a", "--to", "a", "--out", dir.path]) }
    #expect(throws: (any Error).self) { try Options(style: .hidden, named: true).validate(for: .pdf) }
    #expect(throws: (any Error).self) { try Options(style: .qr).validate(for: .docx) }
    #expect(throws: (any Error).self) { try checkedName("spoof\u{202E}name") }
    #expect(throws: (any Error).self) { try checkedName("a\nb") }
    #expect(throws: (any Error).self) { try checkedName(" ") }
    #expect(throws: (any Error).self) { try Codec(Data("fake".utf8), as: .pdf).codes() }
    #expect(throws: (any Error).self) { try Codec(Data("fake".utf8), as: .png).codes() }
    #expect(throws: (any Error).self) { try Codec(Data("fake".utf8), as: .docx).codes() }
}
