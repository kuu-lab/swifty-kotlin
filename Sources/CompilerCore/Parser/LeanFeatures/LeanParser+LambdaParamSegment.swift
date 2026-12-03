import Foundation

extension LeanParser {
    struct LambdaParamSegmentScan {
        var structuralValid: Bool
        var typeRanges: [(start: Int, end: Int)]
    }

    /// Token class encoding must match `LPSCls` in ParserProofs/LambdaParamSegment.lean.
    static func lambdaParamSegmentScan(
        tokenWords input: [UInt64], annotationEnds: [UInt64]
    ) -> LambdaParamSegmentScan? {
        let n = input.count
        let words = [UInt64(n)] + input + annotationEnds
        guard let result = runScan(LambdaParamSegmentInput(words: words)) else { return nil }
        let output = result.output
        guard output.count >= 2 else { return nil }
        let structuralValid = output[0] != 0
        let rangeCount = Int(output[1])
        guard output.count == 2 + rangeCount * 2 else { return nil }
        var ranges: [(Int, Int)] = []
        for index in 0 ..< rangeCount {
            ranges.append((Int(output[2 + index * 2]), Int(output[2 + index * 2 + 1])))
        }
        return LambdaParamSegmentScan(structuralValid: structuralValid, typeRanges: ranges)
    }
}
