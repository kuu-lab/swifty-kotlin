import Foundation

extension LeanParser {
    static func jvmClassfileAccessDecision(
        access: Int,
        hasKotlinMetadata: Bool,
        hasMetroAnnotation: Bool,
        owner: String,
        name: String,
        descriptor: String
    ) -> Int? {
        var payload: [UInt8] = []
        func appendUInt64LE(_ value: UInt64) {
            for shift in stride(from: 0, through: 56, by: 8) {
                payload.append(UInt8(truncatingIfNeeded: value >> UInt64(shift)))
            }
        }
        func appendString(_ value: String) {
            appendUInt64LE(UInt64(value.utf8.count))
            payload.append(contentsOf: value.utf8)
        }
        appendString(owner)
        appendString(name)
        appendString(descriptor)
        let flags = (hasKotlinMetadata ? 1 : 0) | (hasMetroAnnotation ? 2 : 0)
        guard let result = runScan(
            JVMClassfileAccessInput(bytes: payload, access: UInt64(access), flags: UInt64(flags)),
            capacityBoost: 8
        ), result.words.count == 2, result.words[0] == 1, result.words[1] <= UInt64(Int.max) else { return nil }
        return Int(result.words[1])
    }

    static func jvmClassfileAccessBit(_ bits: Int, _ position: Int) -> Bool {
        bits & (1 << position) != 0
    }
}
