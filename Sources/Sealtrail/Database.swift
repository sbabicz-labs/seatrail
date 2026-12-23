import CryptoKit
import Foundation
import SQLite3

// Only the schema, a random Keychain locator, row types and lengths are public.
final class Database {
    private let handle: OpaquePointer
    private let key: SymmetricKey
    private static let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    init(at url: URL?, creating identity: Identity? = nil, token: TokenKey? = nil) throws {
        if identity != nil, let url {
            let folder = url.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true,
                                                   attributes: [.posixPermissions: 0o700])
            let file = open(url.path, O_CREAT | O_EXCL | O_WRONLY | O_NOFOLLOW, 0o600)
            guard file >= 0 else { throw Problem("A vault already exists or the folder is read-only.") }
            close(file)
        }
        var ready = false
        defer {
            if !ready, identity != nil, let url { try? FileManager.default.removeItem(at: url) }
        }
        var db: OpaquePointer?
        let flags = SQLITE_OPEN_READWRITE | SQLITE_OPEN_NOFOLLOW | (url == nil ? SQLITE_OPEN_CREATE : 0)
        guard sqlite3_open_v2(url?.path ?? ":memory:", &db, flags, nil) == SQLITE_OK, let db else {
            sqlite3_close(db)
            throw Problem("Could not open the local SQLite library. Use a folder without symbolic links.")
        }
        handle = db
        let account: String
        do {
            sqlite3_busy_timeout(db, 5000)
            sqlite3_limit(db, SQLITE_LIMIT_LENGTH, Int32(Data.fileLimit + 65536))
            try Self.run(db, "PRAGMA trusted_schema=OFF; PRAGMA temp_store=MEMORY; PRAGMA secure_delete=ON")
            if identity != nil {
                account = UUID().uuidString
                try Self.run(db, """
                    BEGIN IMMEDIATE;
                    CREATE TABLE vault (account TEXT NOT NULL);
                    CREATE TABLE item (
                        kind TEXT NOT NULL, id BLOB NOT NULL, info BLOB NOT NULL, content BLOB NOT NULL,
                        PRIMARY KEY (kind, id)
                    ) WITHOUT ROWID;
                    """)
                try Self.statement(db, "INSERT INTO vault VALUES (?)") { query in
                    sqlite3_bind_text(query, 1, account, -1, Self.transient)
                    try Self.finish(query)
                }
                key = SymmetricKey(size: .bits256)
            } else {
                account = try Self.statement(db, "SELECT account FROM vault") { query in
                    guard sqlite3_step(query) == SQLITE_ROW, let text = sqlite3_column_text(query, 0),
                          let uuid = UUID(uuidString: String(cString: text)) else { throw Problem.vault }
                    return uuid.uuidString
                }
                key = try Keychain(account: account).load()
            }
        } catch {
            sqlite3_close(db)
            throw error
        }
        if let identity {
            try insert("keys", id: "current", info: identity)
            try Self.run(db, "COMMIT")
            if url != nil { try Keychain(account: account).save(key, token: token) }
        }
        ready = true
    }

    deinit { sqlite3_close(handle) }

    private static func run(_ db: OpaquePointer, _ sql: String) throws {
        guard sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK else { throw Problem.vault }
    }

    private static func statement<T>(_ db: OpaquePointer, _ sql: String, _ body: (OpaquePointer) throws -> T) throws -> T {
        var query: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &query, nil) == SQLITE_OK, let query else { throw Problem.vault }
        defer { sqlite3_finalize(query) }
        return try body(query)
    }

    private static func finish(_ query: OpaquePointer) throws {
        guard sqlite3_step(query) == SQLITE_DONE else { throw Problem.vault }
    }

    private static func bind(_ query: OpaquePointer, _ position: Int32, _ data: Data) throws {
        let status = data.withUnsafeBytes {
            sqlite3_bind_blob(query, position, $0.baseAddress, Int32($0.count), transient)
        }
        guard status == SQLITE_OK else { throw Problem.vault }
    }

    private func blob(_ query: OpaquePointer, _ column: Int32) throws -> Data {
        let length = Int(sqlite3_column_bytes(query, column))
        guard length > 0, length <= Data.fileLimit + 1024, let bytes = sqlite3_column_blob(query, column)
        else { throw Problem.vault }
        return Data(bytes: bytes, count: length)
    }

    private func index(_ kind: String, _ id: String) -> Data {
        let indexKey = HKDF<SHA256>.deriveKey(inputKeyMaterial: key, info: Data("Sealtrail index v1".utf8),
                                              outputByteCount: 32)
        return Data(HMAC<SHA256>.authenticationCode(for: Data("\(kind)/\(id)".utf8), using: indexKey))
    }

    private func encrypt(_ data: Data, _ context: Data) throws -> Data {
        guard let combined = try AES.GCM.seal(data, using: key, authenticating: context).combined else {
            throw Problem.vault
        }
        return combined
    }

    private func decrypt(_ data: Data, _ context: Data) throws -> Data {
        do {
            return try AES.GCM.open(AES.GCM.SealedBox(combined: data), using: key, authenticating: context)
        } catch { throw Problem.vault }
    }

    func insert<T: Encodable>(_ kind: String, id: String, info: T, content: Data = Data()) throws {
        guard content.count <= Data.fileLimit else { throw Problem.tooLarge }
        let ref = index(kind, id)
        let context = Data(kind.utf8) + ref
        try Self.statement(handle, "INSERT INTO item VALUES (?, ?, ?, ?)") { query in
            sqlite3_bind_text(query, 1, kind, -1, Self.transient)
            try Self.bind(query, 2, ref)
            try Self.bind(query, 3, encrypt(JSONEncoder().encode(info), context + [0]))
            try Self.bind(query, 4, encrypt(content, context + [1]))
            try Self.finish(query)
        }
    }

    func list<T: Decodable>(_ kind: String, as type: T.Type) throws -> [T] {
        try Self.statement(handle, "SELECT id, info FROM item WHERE kind = ?") { query in
            sqlite3_bind_text(query, 1, kind, -1, Self.transient)
            var result = [T]()
            while true {
                let status = sqlite3_step(query)
                if status == SQLITE_DONE { return result }
                guard status == SQLITE_ROW else { throw Problem.vault }
                let context = try Data(kind.utf8) + blob(query, 0)
                let data = try decrypt(blob(query, 1), context + [0])
                result.append(try JSONDecoder().decode(T.self, from: data))
            }
        }
    }

    func content(_ kind: String, id: String) throws -> Data {
        let ref = index(kind, id)
        return try Self.statement(handle, "SELECT content FROM item WHERE kind = ? AND id = ?") { query in
            sqlite3_bind_text(query, 1, kind, -1, Self.transient)
            try Self.bind(query, 2, ref)
            guard sqlite3_step(query) == SQLITE_ROW else { throw Problem.missing }
            return try decrypt(blob(query, 0), Data(kind.utf8) + ref + [1])
        }
    }

    func delete(_ kind: String, id: String) throws {
        try Self.statement(handle, "DELETE FROM item WHERE kind = ? AND id = ?") { query in
            sqlite3_bind_text(query, 1, kind, -1, Self.transient)
            try Self.bind(query, 2, index(kind, id))
            try Self.finish(query)
            guard sqlite3_changes(handle) == 1 else { throw Problem.missing }
        }
    }
}
