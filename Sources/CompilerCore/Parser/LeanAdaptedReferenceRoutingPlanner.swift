import Foundation

enum LeanAdaptedReferenceRoutingPlanner {
    enum RouteKind: Int {
        case missingDefault = 0
        case varargSpread = 1
        case varargSingle = 2
        case direct = 3
        case unfilled = 4
    }

    static func routes(
        inputCount: Int, paramCount: Int, targetOf: [Int?], hasDefault: [Bool], isVararg: [Bool]
    ) -> [RouteKind]? {
        var input: [UInt64] = [UInt64(inputCount), UInt64(paramCount)]
        for inputIndex in 0 ..< inputCount {
            input.append(targetOf[inputIndex].map { UInt64($0 + 1) } ?? 0)
        }
        for paramIndex in 0 ..< paramCount {
            var flags: UInt64 = 0
            if hasDefault[paramIndex] { flags |= 1 }
            if isVararg[paramIndex] { flags |= 2 }
            input.append(flags)
        }
        guard let output = LeanParser.adaptedReferenceRouting(input, paramCount: paramCount),
              output.count == paramCount
        else { return nil }
        let routes = output.compactMap { Int(exactly: $0).flatMap(RouteKind.init(rawValue:)) }
        return routes.count == output.count ? routes : nil
    }

    static func authoritativeRoutes(
        inputCount: Int, paramCount: Int, targetOf: [Int?], hasDefault: [Bool], isVararg: [Bool]
    ) -> [RouteKind] {
        requireLeanResult(routes(inputCount: inputCount, paramCount: paramCount, targetOf: targetOf, hasDefault: hasDefault, isVararg: isVararg))
    }
}
