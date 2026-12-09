import Foundation

extension LeanParser {
    static func jvmNameHashSuffix(utf8Bytes: [UInt8]) -> String? {
        var input: [UInt64] = [UInt64(utf8Bytes.count)]
        input.reserveCapacity(1 + utf8Bytes.count)
        input.append(contentsOf: utf8Bytes.map(UInt64.init))
        guard let result = runScan(
            JVMNameHashInput(words: input),
            capacityBoost: 16
        ), result.valid != 0, result.bytes.count == 7 else { return nil }
        let bytes = result.bytes.map { UInt8(truncatingIfNeeded: $0) }
        return String(decoding: bytes, as: UTF8.self)
    }
}
