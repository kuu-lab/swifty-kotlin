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

    /// Legacy checksum compatibility only; not for authentication.
    public static func compatibilitySHA1Digest(_ data: Data) -> [UInt8] {
        var out = [UInt8](repeating: 0, count: 20)
        data.withUnsafeBytes { input in
            kswiftk_sha1(input.bindMemory(to: UInt8.self).baseAddress, input.count, &out)
        }
        return out
    }
}
