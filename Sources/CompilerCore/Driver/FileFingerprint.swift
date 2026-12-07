import CSHA256
import Foundation

#if canImport(CryptoKit)
import CryptoKit
#elseif canImport(Crypto)
import Crypto
#endif

public struct FileFingerprint: Equatable, Codable {
    public let path: String

    public let contentHash: String

    public let mtimeNanos: Int64

    public init(path: String, contentHash: String, mtimeNanos: Int64) {
        self.path = path
        self.contentHash = contentHash
        self.mtimeNanos = mtimeNanos
    }

    public static func compute(for path: String) -> FileFingerprint? {
        let url = URL(fileURLWithPath: path)
        guard let data = try? Data(contentsOf: url) else {
            return nil
        }
        return compute(for: path, contents: data)
    }

    public static func compute(for path: String, contents: Data) -> FileFingerprint {
        let hash = sha256Hex(contents)
        let mtimeNanos = fileMtimeNanos(path: path)
        return FileFingerprint(path: path, contentHash: hash, mtimeNanos: mtimeNanos)
    }

    public func contentChanged(from other: FileFingerprint) -> Bool {
        contentHash != other.contentHash
    }

    static func sha256Hex(_ data: Data) -> String {
        let bytes = sha256Bytes(data)
        let hexChars: [Character] = Array("0123456789abcdef")
        var out = String()
        out.reserveCapacity(bytes.count * 2)
        for byte in bytes {
            out.append(hexChars[Int(byte >> 4)])
            out.append(hexChars[Int(byte & 0x0F)])
        }
        return out
    }

    static func sha256Bytes(_ data: Data) -> [UInt8] {
#if canImport(CryptoKit) || canImport(Crypto)
        return Array(SHA256.hash(data: data))
#else
#if DEBUG
        return cSHA256(data)
#else
        return LeanParser.fileSHA256(data)
#endif
#endif
    }

    static func cSHA256(_ data: Data) -> [UInt8] {
        var digest = [UInt8](repeating: 0, count: 32)
        data.withUnsafeBytes { input in
            kswiftk_sha256(input.bindMemory(to: UInt8.self).baseAddress, input.count, &digest)
        }
        return digest
    }

    private static func fileMtimeNanos(path: String) -> Int64 {
        let url = URL(fileURLWithPath: path)
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
              let date = attrs[.modificationDate] as? Date
        else {
            return 0
        }
        return Int64(date.timeIntervalSince1970 * 1_000_000_000)
    }
}
