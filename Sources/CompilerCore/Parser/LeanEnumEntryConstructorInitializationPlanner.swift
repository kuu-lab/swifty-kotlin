import Foundation

enum LeanEnumEntryConstructorInitializationPlanner {
    static func defaultEvaluationOrder(
        parameterCount: Int,
        suppliedParameterIndices: [Int],
        isVararg: [Bool],
        hasDefault: [Bool]
    ) -> [Int]? {
        guard parameterCount >= 0,
              isVararg.count == parameterCount,
              hasDefault.count == parameterCount
        else { return nil }

        var suppliedParameters = Array(repeating: false, count: parameterCount)
        for index in suppliedParameterIndices {
            guard suppliedParameters.indices.contains(index) else { return nil }
            suppliedParameters[index] = true
        }
        return LeanParser.enumEntryConstructorDefaultEvaluationOrder(
            suppliedParameters: suppliedParameters,
            isVararg: isVararg,
            hasDefault: hasDefault
        )
    }

    static func authoritativeDefaultEvaluationOrder(
        parameterCount: Int,
        suppliedParameterIndices: [Int],
        isVararg: [Bool],
        hasDefault: [Bool]
    ) -> [Int] {
        requireLeanResult(defaultEvaluationOrder(
            parameterCount: parameterCount,
            suppliedParameterIndices: suppliedParameterIndices,
            isVararg: isVararg,
            hasDefault: hasDefault
        ))
    }
}
