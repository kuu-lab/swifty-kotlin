import Foundation

extension LeanParser {
    static func typeArgumentsEndScan(_ input: [UInt64]) -> Int? {
        guard input.count >= 2 else { return nil }
        let count = Int(input[0])
        guard input.count == 2 + count else { return nil }
        guard let result = runScan(TypeArgumentsEndInput(
            tokens: Array(input.dropFirst(2)),
            startPos: input[1]
        )) else { return nil }
        guard result.endIndex <= UInt64(Int.max) else { return nil }
        return Int(result.endIndex)
    }
}
