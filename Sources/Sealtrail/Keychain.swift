import CryptoKit
import Foundation
import Security

struct TokenKey {
    let id: String
    let key: SecKey
    let algorithm: SecKeyAlgorithm

    init?(_ key: SecKey) {
        guard let pub = SecKeyCopyPublicKey(key),
              let raw = SecKeyCopyExternalRepresentation(pub, nil) as Data?,
              let algorithm = [SecKeyAlgorithm.eciesEncryptionCofactorX963SHA256AESGCM, .rsaEncryptionOAEPSHA256]
                .first(where: { SecKeyIsAlgorithmSupported(key, .decrypt, $0) &&
                    SecKeyIsAlgorithmSupported(pub, .encrypt, $0) }),
              SecKeyGetBlockSize(key) >= (algorithm == .rsaEncryptionOAEPSHA256 ? 256 : 32) else { return nil }
        self.key = key
        self.algorithm = algorithm
        id = raw.digest.hex
    }

    static func available() throws -> [TokenKey] {
        let query: [CFString: Any] = [
            kSecClass: kSecClassKey, kSecAttrKeyClass: kSecAttrKeyClassPrivate,
            kSecAttrAccessGroup: kSecAttrAccessGroupToken, kSecUseDataProtectionKeychain: true,
            kSecMatchLimit: kSecMatchLimitAll, kSecReturnRef: true
        ]
        var items: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &items)
        if status == errSecItemNotFound { return [] }
        guard status == errSecSuccess, let keys = items as? [SecKey] else {
            throw Problem("macOS could not read smart-card keys (\(status)). Check the PIV certificate and token access.")
        }
        return keys.compactMap(TokenKey.init)
    }

    func wrap(_ bytes: Data) throws -> Data {
        guard let pub = SecKeyCopyPublicKey(key),
              let wrapped = SecKeyCreateEncryptedData(pub, algorithm, bytes as CFData, nil) as Data?,
              try unwrap(wrapped) == bytes else { throw Problem("This PIV key cannot protect the vault.") }
        return wrapped
    }

    func unwrap(_ data: Data) throws -> Data {
        guard let value = SecKeyCreateDecryptedData(key, algorithm, data as CFData, nil) as Data?,
              value.count == 32 else {
            throw Problem("PIV unlock failed. Check the token, PIN and touch request before retrying.")
        }
        return value
    }
}

struct Keychain {
    let account: String
    private var query: [CFString: Any] {
        // Ad-hoc builds have no provisioned keychain access group. Use the login keychain ACL.
        [kSecClass: kSecClassGenericPassword, kSecAttrService: "io.github.sbabicz-labs.sealtrail",
         kSecAttrAccount: account, kSecAttrSynchronizable: false]
    }

    private struct Record: Codable {
        let token: String?
        let bytes: Data
    }

    func save(_ key: SymmetricKey, token: TokenKey?) throws {
        let bytes = key.withUnsafeBytes { Data($0) }
        let record = try Record(token: token?.id, bytes: token?.wrap(bytes) ?? bytes)
        var input = query
        input[kSecValueData] = try JSONEncoder().encode(record)
        input[kSecAttrLabel] = "Sealtrail vault"
        let status = SecItemAdd(input as CFDictionary, nil)
        guard status == errSecSuccess else {
            throw Problem("Could not create the vault key in your login keychain (\(status)).")
        }
    }

    func load() throws -> SymmetricKey {
        var input = query
        input[kSecReturnData] = true
        var item: CFTypeRef?
        let status = SecItemCopyMatching(input as CFDictionary, &item)
        guard status == errSecSuccess, let data = item as? Data else {
            throw Problem("Unlock your original login keychain and try again (\(status)). No replacement key was created.")
        }
        let record = try JSONDecoder().decode(Record.self, from: data)
        if let token = record.token {
            guard let matched = try TokenKey.available().first(where: { $0.id == token }) else {
                throw Problem("Connect the original PIV token (\(token.prefix(12))) and unlock again.")
            }
            return try SymmetricKey(data: matched.unwrap(record.bytes))
        }
        guard record.bytes.count == 32 else { throw Problem.vault }
        return SymmetricKey(data: record.bytes)
    }
}
