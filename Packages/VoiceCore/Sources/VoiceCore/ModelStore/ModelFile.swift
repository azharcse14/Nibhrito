import CryptoKit
import Foundation
import zlib

enum ModelFile {
    /// Streams the file, so a multi-gigabyte model never sits in memory.
    static func verify(_ url: URL, sizeBytes: Int64, sha256: String) throws {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        guard try handle.seekToEnd() == UInt64(sizeBytes) else { throw ModelStoreError.corrupted }
        try handle.seek(toOffset: 0)
        var hash = SHA256()
        while try autoreleasepool(invoking: {
            guard let chunk = try handle.read(upToCount: 1 << 20), !chunk.isEmpty else { return false }
            hash.update(data: chunk)
            return true
        }) {}
        guard hash.finalize().map({ String(format: "%02x", $0) }).joined() == sha256.lowercased() else {
            throw ModelStoreError.corrupted
        }
    }

    static func gunzip(_ source: URL, to target: URL, expectedBytes: Int64?) throws {
        guard let input = gzopen(source.path, "rb") else { throw ModelStoreError.storage }
        defer { gzclose(input) }
        guard FileManager.default.createFile(atPath: target.path, contents: nil) else { throw ModelStoreError.storage }
        let output = try FileHandle(forWritingTo: target)
        defer { try? output.close() }
        var buffer = [UInt8](repeating: 0, count: 1 << 20)
        var total: Int64 = 0
        while true {
            let count = gzread(input, &buffer, UInt32(buffer.count))
            guard count >= 0 else { throw ModelStoreError.corrupted }
            if count == 0 { break }
            total += Int64(count)
            if let expectedBytes, total > expectedBytes { throw ModelStoreError.corrupted }
            try output.write(contentsOf: buffer[..<Int(count)])
        }
        if let expectedBytes, total != expectedBytes { throw ModelStoreError.corrupted }
    }
}
