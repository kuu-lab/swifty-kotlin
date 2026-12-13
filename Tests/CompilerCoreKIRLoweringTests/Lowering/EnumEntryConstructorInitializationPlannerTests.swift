import Testing
@testable import CompilerCore

@Suite("Enum entry constructor initialization planner")
struct EnumEntryConstructorInitializationPlannerTests {
    @Test("Plans named defaults beyond the mask width in parameter order")
    func namedDefaultsBeyondMaskWidth() {
        let parameterCount = 65
        var isVararg = Array(repeating: false, count: parameterCount)
        var hasDefault = Array(repeating: false, count: parameterCount)
        isVararg[63] = true
        hasDefault[1] = true
        hasDefault[64] = true

        #expect(
            LeanEnumEntryConstructorInitializationPlanner.authoritativeDefaultEvaluationOrder(
                parameterCount: parameterCount,
                suppliedParameterIndices: [62, 0],
                isVararg: isVararg,
                hasDefault: hasDefault
            ) == Array(1 ... 61) + [64]
        )
    }

    @Test("Includes only omitted parameters whose defaults are available")
    func suppliedAndVarargDefaults() {
        #expect(
            LeanEnumEntryConstructorInitializationPlanner.authoritativeDefaultEvaluationOrder(
                parameterCount: 4,
                suppliedParameterIndices: [2],
                isVararg: [false, true, false, true],
                hasDefault: [true, false, true, true]
            ) == [0, 3]
        )
    }
}
