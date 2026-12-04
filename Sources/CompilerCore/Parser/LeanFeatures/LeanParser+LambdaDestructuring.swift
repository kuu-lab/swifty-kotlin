import Foundation

extension LeanParser {
    struct LambdaDestructuringScan {
        var valid: Bool
        var entries: [(nameIndex: Int, hasValVar: Bool, mutable: Bool, propertyIndex: Int?)]
    }

    /// Token classes must match `LDCls` in ParserProofs/LambdaDestructuring.lean.
    static func lambdaDestructuringScan(
        tokenWords input: [UInt64], annotationEnds: [UInt64], typeBits: [UInt64]
    ) -> LambdaDestructuringScan? {
        let n = input.count
        let words = [UInt64(n)] + input + annotationEnds + typeBits
        guard let result = runScan(LambdaDestructuringInput(words: words)) else { return nil }
        let output = result.output
        guard output.count >= 2 else { return nil }
        let valid = output[0] != 0
        let entryCount = Int(output[1])
        guard output.count == 2 + entryCount * 4 else { return nil }
        var entries: [(Int, Bool, Bool, Int?)] = []
        for i in 0 ..< entryCount {
            let base = 2 + i * 4
            let property = output[base + 3]
            entries.append((
                nameIndex: Int(output[base]),
                hasValVar: output[base + 1] != 0,
                mutable: output[base + 2] != 0,
                propertyIndex: property == 0 ? nil : Int(property) - 1
            ))
        }
        return LambdaDestructuringScan(valid: valid, entries: entries)
    }
}
