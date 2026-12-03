import Foundation

extension LeanParser {
    private typealias LambdaDestructuringEntry = @convention(c) (UnsafePointer<UInt64>?, Int, UnsafeMutablePointer<UInt64>?, Int) -> UInt64

    private static let lambdaDestructuringEntry = featureSymbol(
        "kswiftk_lean_parser_lambda_destructuring", as: LambdaDestructuringEntry.self
    )

    struct LambdaDestructuringScan {
        var valid: Bool
        var entries: [(nameIndex: Int, hasValVar: Bool, mutable: Bool, propertyIndex: Int?)]
    }

    /// Token classes must match `LDCls` in ParserProofs/LambdaDestructuring.lean.
    static func lambdaDestructuringScan(
        tokenWords input: [UInt64], annotationEnds: [UInt64], typeBits: [UInt64]
    ) -> LambdaDestructuringScan? {
        guard let entry = lambdaDestructuringEntry else { return nil }
        let n = input.count
        var words = [UInt64(n)] + input + annotationEnds + typeBits
        let capacity = 2 + 4 * (n + 1)
        var output = [UInt64](repeating: 0, count: capacity)
        let written = words.withUnsafeBufferPointer { inBuf in
            output.withUnsafeMutableBufferPointer { outBuf in
                entry(inBuf.baseAddress, words.count, outBuf.baseAddress, capacity)
            }
        }
        guard written != UInt64.max, written >= 2, written <= UInt64(capacity) else { return nil }
        let valid = output[0] != 0
        let entryCount = Int(output[1])
        guard written == UInt64(2 + entryCount * 4) else { return nil }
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
