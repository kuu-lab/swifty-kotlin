import CSHA256
import Foundation

public enum CSHA256Support {
    public static func digest(_ data: Data) -> [UInt8] {
        var out = [UInt8](repeating: 0, count: 32)
        data.withUnsafeBytes { input in
            kswiftk_sha256(input.bindMemory(to: UInt8.self).baseAddress, input.count, &out)
        }
        return out
    }

    /// Digest an already opened descriptor from its current offset to EOF.
    /// The caller retains descriptor ownership; a read failure returns nil.
    package static func digest(fileDescriptor: Int32, chunkSize: Int = 64 * 1024) -> [UInt8]? {
        guard (1 ... 64 * 1024).contains(chunkSize) else { return nil }
        var out = [UInt8](repeating: 0, count: 32)
        guard kswiftk_sha256_fd(fileDescriptor, chunkSize, &out) == 1 else { return nil }
        return out
    }

    /// Legacy checksum compatibility only; not for authentication.
    public static func compatibilitySHA1Digest(_ data: Data) -> [UInt8] {
        var out = [UInt8](repeating: 0, count: 20)
        data.withUnsafeBytes { input in
            kswiftk_sha1(input.bindMemory(to: UInt8.self).baseAddress, input.count, &out)
        }
        return out
    }
}
