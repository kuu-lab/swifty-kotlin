import Foundation

extension LeanParser {
    static func prefixUnaryDispatch(_ input: [UInt64]) -> UInt64? {
        guard input.count == 3 else { return nil }
        guard let result = runWordBatch([PrefixUnaryDispatchInput(
            current: input[1],
            next: input[2]
        )])?.first else { return nil }
        return result.action
    }
}
