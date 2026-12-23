import CArchive
import Foundation

// No entry is ever extracted to the filesystem.
struct OfficeArchive {
    var parts: [String: Data]
    init(parts: [String: Data]) { self.parts = parts }

    init(_ data: Data) throws {
        guard data.starts(with: [0x50, 0x4b, 0x03, 0x04]), let reader = archive_read_new() else {
            throw Problem.invalid
        }
        parts = [:]
        try data.withUnsafeBytes { buffer in
            defer { archive_read_free(reader) }
            guard archive_read_support_format_zip_seekable(reader) == 0,
                  archive_read_open_memory(reader, buffer.baseAddress, buffer.count) == 0 else {
                throw Problem.invalid
            }
            var total: Int64 = 0
            var names = Set<String>()
            while true {
                var entry: OpaquePointer?
                let status = archive_read_next_header(reader, &entry)
                if status == 1 { break }
                guard status == 0, let entry, let raw = archive_entry_pathname(entry),
                      let path = String(validatingCString: raw), path.utf8.count <= 512,
                      !path.hasPrefix("/"), !path.contains("\\"), !path.contains(":"),
                      !path.split(separator: "/").contains(where: { $0 == "." || $0 == ".." }),
                      path.rangeOfCharacter(from: .controlCharacters) == nil,
                      names.insert(path.lowercased()).inserted, archive_entry_is_encrypted(entry) == 0,
                      archive_entry_hardlink(entry) == nil, archive_entry_symlink(entry) == nil
                else { throw Problem.invalid }
                guard names.count <= 4096 else { throw Problem.tooLarge }
                let type = archive_entry_filetype(entry)
                if type == S_IFDIR { continue }
                guard type == S_IFREG else { throw Problem.invalid }
                let size = archive_entry_size(entry)
                guard size >= 0, size <= 32 << 20, total + size <= 96 << 20 else { throw Problem.tooLarge }
                total += size
                var body = Data(count: Int(size))
                try body.withUnsafeMutableBytes { bytes in
                    var offset = 0
                    while offset < bytes.count {
                        let n = archive_read_data(reader, bytes.baseAddress?.advanced(by: offset), bytes.count - offset)
                        guard n > 0 else { throw Problem.invalid }
                        offset += n
                    }
                    var extra: UInt8 = 0
                    guard archive_read_data(reader, &extra, 1) == 0 else { throw Problem.invalid }
                }
                parts[path] = body
            }
        }
    }

    func encoded() throws -> Data {
        var bytes = Data(count: min(Data.fileLimit, parts.values.reduce(0) { $0 + $1.count } + (2 << 20)))
        var used = 0
        try bytes.withUnsafeMutableBytes { buffer in
            guard let writer = archive_write_new() else { throw Problem.invalid }
            try withUnsafeMutablePointer(to: &used) { size in
                defer { archive_write_free(writer) }
                guard archive_write_set_format_zip(writer) == 0, archive_write_set_bytes_per_block(writer, 0) == 0,
                      archive_write_open_memory(writer, buffer.baseAddress, buffer.count, size) == 0 else {
                    throw Problem.invalid
                }
                for path in parts.keys.sorted() {
                    guard let body = parts[path], let entry = archive_entry_new() else { throw Problem.invalid }
                    defer { archive_entry_free(entry) }
                    archive_entry_set_pathname(entry, path)
                    archive_entry_set_filetype(entry, UInt32(S_IFREG))
                    archive_entry_set_perm(entry, 0o644)
                    archive_entry_set_size(entry, Int64(body.count))
                    guard archive_write_header(writer, entry) == 0,
                          body.withUnsafeBytes({ archive_write_data(writer, $0.baseAddress, $0.count) }) == body.count
                    else { throw Problem.tooLarge }
                }
                guard archive_write_close(writer) == 0 else { throw Problem.tooLarge }
            }
        }
        bytes.count = used
        return bytes
    }
}
