import Foundation

extension LeanParser {
    private typealias LambdaParamSegmentEntry = @convention(c) (UnsafePointer<UInt64>?, Int, UnsafeMutablePointer<UInt64>?, Int) -> UInt64

    private static let lambdaParamSegmentEntry = featureSymbol(
        "kswiftk_lean_parser_lambda_param_segment", as: LambdaParamSegmentEntry.self
    )

    struct LambdaParamSegmentScan {
        var structuralValid: Bool
        var typeRanges: [(start: Int, end: Int)]
    }

    /// Token class encoding must match `LPSCls` in ParserProofs/LambdaParamSegment.lean.
    static func lambdaParamSegmentScan(
        tokenWords input: [UInt64], annotationEnds: [UInt64]
    ) -> LambdaParamSegmentScan? {
        guard let entry = lambdaParamSegmentEntry else { return nil }
        let n = input.count
        var words = [UInt64(n)] + input + annotationEnds
        let capacity = 2 + 2 * (n + 1)
        var output = [UInt64](repeating: 0, count: capacity)
        let written = words.withUnsafeBufferPointer { inBuf in
            output.withUnsafeMutableBufferPointer { outBuf in
                entry(inBuf.baseAddress, words.count, outBuf.baseAddress, capacity)
            }
        }
        guard written != UInt64.max, written >= 2, written <= UInt64(capacity) else { return nil }
        let structuralValid = output[0] != 0
        let rangeCount = Int(output[1])
        guard written == UInt64(2 + rangeCount * 2) else { return nil }
        var ranges: [(Int, Int)] = []
        for index in 0 ..< rangeCount {
            ranges.append((Int(output[2 + index * 2]), Int(output[2 + index * 2 + 1])))
        }
        return LambdaParamSegmentScan(structuralValid: structuralValid, typeRanges: ranges)
    }
}
