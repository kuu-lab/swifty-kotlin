import Foundation

extension LeanParser {
    static func serializerMask(count: Int, flags: [Bool]) -> (all: UInt64, optional: UInt64, required: UInt64)? {
        guard flags.count >= count else { return nil }
        guard let result = runScan(SerializerMaskInput(flags: flags.prefix(count).map { $0 ? 1 : 0 })) else { return nil }
        return (result.allMask, result.optionalMask, result.requiredMask)
    }
}
