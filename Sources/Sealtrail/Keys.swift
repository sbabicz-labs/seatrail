import CryptoKit
import Foundation
import Security

enum Protection: String, Codable, CaseIterable, Identifiable {
    case software, enclave, piv
    var id: Self { self }
    var title: String {
        switch self {
        case .software: "Mac Keychain"
        case .enclave: "Secure Enclave"
        case .piv: "YubiKey · PIV"
        }
    }
    var symbol: String {
        switch self {
        case .software: "key.horizontal"
        case .enclave: "cpu"
        case .piv: "key.card"
        }
    }
}

// Only the copy marks and an optional visible name travel with the document.
struct Stamp: Codable, Equatable {
    let salt: Data
    let capsule: Data
    let code: String

    fileprivate static func code(secret: SymmetricKey, salt: Data) -> String {
        let value = HKDF<SHA256>.deriveKey(inputKeyMaterial: secret, salt: salt,
            info: Data("Sealtrail trace v1".utf8), outputByteCount: 12)
        return Mark.format(value.withUnsafeBytes { Data($0).hex })
    }
}

struct Proof: Codable {
    struct Claim: Codable {
        let receipt: Receipt
        let stamp: Stamp
        var evidence: LayerEvidence?
    }
    let claim: Data
    let signature: Data
}

struct Identity: Codable {
    let mode: Protection
    private let kem: Data
    private let signer: Data
    private static let context = Data("Sealtrail issuance v1".utf8)

    init(_ mode: Protection) throws {
        self.mode = mode
        if mode == .enclave {
            guard SecureEnclave.isAvailable else { throw Problem("This Mac has no available Secure Enclave.") }
            kem = try SecureEnclave.MLKEM1024.PrivateKey().dataRepresentation
            signer = try SecureEnclave.MLDSA87.PrivateKey().dataRepresentation
        } else {
            kem = try MLKEM1024.PrivateKey.generate().integrityCheckedRepresentation
            signer = try MLDSA87.PrivateKey().integrityCheckedRepresentation
        }
    }

    private var publicKEM: MLKEM1024.PublicKey {
        get throws {
            if mode == .enclave {
                return try SecureEnclave.MLKEM1024.PrivateKey(dataRepresentation: kem).publicKey
            }
            return try MLKEM1024.PrivateKey(integrityCheckedRepresentation: kem).publicKey
        }
    }

    private var publicSigner: MLDSA87.PublicKey {
        get throws {
            if mode == .enclave {
                return try SecureEnclave.MLDSA87.PrivateKey(dataRepresentation: signer).publicKey
            }
            return try MLDSA87.PrivateKey(integrityCheckedRepresentation: signer).publicKey
        }
    }

    var fingerprint: String {
        get throws { try (publicKEM.rawRepresentation + publicSigner.rawRepresentation).digest.hex }
    }

    func generate() throws -> Stamp {
        var bytes = [UInt8](repeating: 0, count: 32)
        guard SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) == errSecSuccess else {
            throw Problem("The system random source failed. No copy was created.")
        }
        let salt = Data(bytes)
        let result = try publicKEM.encapsulate()
        return Stamp(salt: salt, capsule: result.encapsulated, code: Stamp.code(secret: result.sharedSecret, salt: salt))
    }

    func layers(for stamp: Stamp) throws -> LayerPlan {
        try LayerPlan(secret: validate(stamp), salt: stamp.salt)
    }

    func sign(_ receipt: Receipt, stamp: Stamp, evidence: LayerEvidence? = nil) throws -> Proof {
        _ = try validate(stamp)
        guard receipt.id == stamp.code else { throw Problem.vault }
        let claim = try JSONEncoder().encode(Proof.Claim(receipt: receipt, stamp: stamp, evidence: evidence))
        let signature: Data
        if mode == .enclave {
            let key = try SecureEnclave.MLDSA87.PrivateKey(dataRepresentation: signer)
            signature = try key.signature(for: claim, context: Self.context)
        } else {
            let key = try MLDSA87.PrivateKey(integrityCheckedRepresentation: signer)
            signature = try key.signature(for: claim, context: Self.context)
        }
        return Proof(claim: claim, signature: signature)
    }

    func verify(_ proof: Proof) throws -> Receipt {
        try checkedClaim(proof).receipt
    }

    func checkedClaim(_ proof: Proof) throws -> Proof.Claim {
        guard try publicSigner.isValidSignature(proof.signature, for: proof.claim, context: Self.context) else {
            throw Problem.vault
        }
        let claim = try JSONDecoder().decode(Proof.Claim.self, from: proof.claim)
        guard claim.receipt.id == claim.stamp.code else { throw Problem.vault }
        _ = try validate(claim.stamp)
        let options = claim.receipt.mark.options
        guard (try? options.validate(for: claim.receipt.document.format)) != nil else { throw Problem.vault }
        if let evidence = claim.evidence {
            guard evidence.valid, options.layered == true,
                  evidence.wording == nil || claim.receipt.document.format.supportsWording,
                  (claim.receipt.mark.options.shuffleList == true) == !evidence.order.isEmpty,
                  options.usesMargin == (claim.receipt.recovery?.printMargin == true),
                  options.usesGlyphWidths == ((claim.receipt.recovery?.glyphs ?? 0) >= 48),
                  options.printPDF != true || claim.receipt.recovery?.sufficient == true,
                  claim.receipt.recovery == evidence.compare(evidence), claim.receipt.recovery?.found == true
            else { throw Problem.vault }
        } else if claim.receipt.mark.options.layered == true || claim.receipt.mark.options.shuffleList == true || claim.receipt.recovery != nil {
            throw Problem.vault
        }
        return claim
    }

    private func validate(_ stamp: Stamp) throws -> SymmetricKey {
        let secret: SymmetricKey
        if mode == .enclave {
            let key = try SecureEnclave.MLKEM1024.PrivateKey(dataRepresentation: kem)
            secret = try key.decapsulate(stamp.capsule)
        } else {
            let key = try MLKEM1024.PrivateKey(integrityCheckedRepresentation: kem)
            secret = try key.decapsulate(stamp.capsule)
        }
        guard stamp.salt.count == 32, Stamp.code(secret: secret, salt: stamp.salt) == stamp.code else {
            throw Problem.vault
        }
        return secret
    }
}
