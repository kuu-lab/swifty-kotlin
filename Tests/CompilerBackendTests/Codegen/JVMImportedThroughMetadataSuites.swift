@testable import CompilerCore
import Testing

@Suite
struct JVMMetadataContractTests {
    private func plan(
        callsInPlaceEffects: [Int: JVMMetadataContractInvocation],
        parameterCount: Int,
        normalReturnConditionParameter: Int?
    ) -> [JVMMetadataContractEffect] {
        jvmMetadataContractEffects(
            callsInPlaceEffects: callsInPlaceEffects,
            parameterCount: parameterCount,
            normalReturnConditionParameter: normalReturnConditionParameter,
            invocation: { $0 }
        )
    }

    @Test
    func plansKnownEffectsAndOmitsEmptyContracts() {
        #expect(plan(
            callsInPlaceEffects: [0: .unknown],
            parameterCount: 2,
            normalReturnConditionParameter: 2
        ).isEmpty)

        #expect(plan(
            callsInPlaceEffects: [0: .unknown],
            parameterCount: 2,
            normalReturnConditionParameter: -1
        ).isEmpty)

        #expect(plan(
            callsInPlaceEffects: [1: .atLeastOnce, 0: .atMostOnce],
            parameterCount: 2,
            normalReturnConditionParameter: 1
        ) == [
            .normalReturn(parameterReference: 2),
            .callsInPlace(parameterReference: 1, invocation: 0),
            .callsInPlace(parameterReference: 2, invocation: 2)
        ])

        #expect(plan(
            callsInPlaceEffects: [0: .exactlyOnce],
            parameterCount: 2,
            normalReturnConditionParameter: nil
        ) == [
            .callsInPlace(parameterReference: 1, invocation: 1)
        ])
    }

    @Test func plansContractFactsWithoutJVMFunction() {
        #expect(plan(
            callsInPlaceEffects: [:],
            parameterCount: 0,
            normalReturnConditionParameter: 0
        ).isEmpty)

        #expect(plan(
            callsInPlaceEffects: [4: .atLeastOnce, 1: .exactlyOnce, 0: .unknown, 3: .atMostOnce],
            parameterCount: 5,
            normalReturnConditionParameter: 2
        ) == [
            .normalReturn(parameterReference: 3),
            .callsInPlace(parameterReference: 2, invocation: 1),
            .callsInPlace(parameterReference: 4, invocation: 0),
            .callsInPlace(parameterReference: 5, invocation: 2)
        ])
    }

    @Test func projectsCallsBeforeReadingCountAndCondition() {
        var trace: [String] = []
        func count() -> Int { trace.append("count"); return 2 }
        func condition() -> Int? { trace.append("condition"); return 1 }
        let effects = jvmMetadataContractEffects(
            callsInPlaceEffects: [0: 42],
            parameterCount: count(),
            normalReturnConditionParameter: condition(),
            invocation: { value in
                trace.append("invocation:\(value)")
                return .exactlyOnce
            }
        )
        #expect(trace == ["invocation:42", "count", "condition"])
        #expect(effects == [
            .normalReturn(parameterReference: 2),
            .callsInPlace(parameterReference: 1, invocation: 1)
        ])
    }
}
