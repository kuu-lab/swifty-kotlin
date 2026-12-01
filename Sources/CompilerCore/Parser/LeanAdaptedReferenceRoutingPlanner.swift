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
        return output.map { RouteKind(rawValue: Int($0)) ?? .unfilled }
    }

    static func fallbackRoutes(
        inputCount: Int, paramCount: Int, targetOf: [Int?], hasDefault: [Bool], isVararg: [Bool]
    ) -> [RouteKind] {
        (0 ..< paramCount).map { param in
            let provided = (0 ..< inputCount).filter { targetOf[$0] == param }
            if provided.isEmpty {
                if hasDefault[param] { return .missingDefault }
                return isVararg[param] ? .varargSpread : .unfilled
            }
            if isVararg[param] {
                return provided.count == 1 ? .varargSingle : .varargSpread
            }
            return provided.count == 1 ? .direct : .unfilled
        }
    }

    static func authoritativeRoutes(
        inputCount: Int, paramCount: Int, targetOf: [Int?], hasDefault: [Bool], isVararg: [Bool]
    ) -> [RouteKind] {
        routes(inputCount: inputCount, paramCount: paramCount, targetOf: targetOf, hasDefault: hasDefault, isVararg: isVararg)
            ?? fallbackRoutes(inputCount: inputCount, paramCount: paramCount, targetOf: targetOf, hasDefault: hasDefault, isVararg: isVararg)
    }
}
