import Foundation

struct LambdaClosureCapturePrefixQuery {
    let lambdaExprID: Int64
    let parameterSymbols: [Int32]
    let callSiteArities: [Int]
}

extension LeanParser {
    /// Plans closure conversion from the lambda's ordered parameter symbols
    /// and all call-site arities found by symbol or synthetic name.
    static func closureLambdaCapturePrefixCounts(
        _ queries: [LambdaClosureCapturePrefixQuery]
    ) -> [Int]? {
        guard !queries.isEmpty else { return [] }
        guard queries.allSatisfy({ $0.callSiteArities.allSatisfy { $0 >= 0 } }) else { return nil }

        var words: [UInt64] = [UInt64(queries.count)]
        for query in queries {
            words.append(UInt64(bitPattern: query.lambdaExprID))
            words.append(UInt64(query.parameterSymbols.count))
            words.append(contentsOf: query.parameterSymbols.map { UInt64(bitPattern: Int64($0)) })
            words.append(UInt64(query.callSiteArities.count))
            words.append(contentsOf: query.callSiteArities.map { UInt64($0) })
        }

        guard let result = runScan(ClosureLambdaCapturePrefixInput(words: words)),
              result.captureCounts.count == queries.count
        else {
            return nil
        }

        var captureCounts: [Int] = []
        captureCounts.reserveCapacity(queries.count)
        for (rawCount, query) in zip(result.captureCounts, queries) {
            guard let captureCount = Int(exactly: rawCount), captureCount <= query.parameterSymbols.count else {
                return nil
            }
            captureCounts.append(captureCount)
        }
        return captureCounts
    }
}
