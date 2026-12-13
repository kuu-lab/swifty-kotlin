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
}
