@testable import CompilerCore
import Testing

@Suite
struct KlibCallArgumentPlanTests {
    @Test
    func usesCurrentThenPre240ThenLegacyArguments() {
        let type = TypeID(rawValue: 0)
        let signature = FunctionSignature(
            parameterTypes: Array(repeating: type, count: 4),
            returnType: type,
            valueParameterHasDefaultValues: [false, true],
            valueParameterIsVararg: [false, true, true]
        )
        let missing = KlibIrExpression(
            kind: .missingExpression, typeIndex: -1, globalCoordinates: nil, localCoordinates: nil
        )
        var access = KlibMemberAccess(
            dispatchReceiver: constant(4),
            extensionReceiver: constant(5),
            regularArguments: [constant(11), nil, nil, nil, nil],
            argumentsPre240: [constant(2), constant(3), constant(10), nil, nil, nil],
            arguments: [constant(1), missing, constant(9), missing, missing, missing]
        )

        let current = LeanKlibCallArgumentPlan.plan(access, signature: signature)
        #expect(current.receivers.map(\.typeIndex) == [1])
        #expect(current.regular.map(actionName) == ["argument 9", "default", "vararg", "missing required"])

        access.arguments = []
        let pre240 = LeanKlibCallArgumentPlan.plan(access, signature: signature)
        #expect(pre240.receivers.map(\.typeIndex) == [2, 3])
        #expect(pre240.regular.map(actionName) == ["argument 10", "default", "vararg", "missing required"])

        access.argumentsPre240 = []
        let legacy = LeanKlibCallArgumentPlan.plan(access, signature: signature)
        #expect(legacy.receivers.map(\.typeIndex) == [4, 5])
        #expect(legacy.regular.map(actionName) == ["argument 11", "default", "vararg", "missing required", "missing parameter"])

        let noSignature = LeanKlibCallArgumentPlan.plan(access, signature: nil)
        #expect(noSignature.receivers.map(\.typeIndex) == [4, 5])
        #expect(noSignature.regular.map(actionName) == ["argument 11"] + Array(repeating: "missing parameter", count: 4))
    }

    @Test
    func plansPackedSlotsWithoutInventingMissingTrailingArguments() {
        let type = TypeID(rawValue: 0)
        let signature = FunctionSignature(parameterTypes: [type, type], returnType: type)
        let access = KlibMemberAccess(
            dispatchReceiver: constant(2), extensionReceiver: nil,
            regularArguments: [], argumentsPre240: [constant(1)], arguments: []
        )

        let short = LeanKlibCallArgumentPlan.plan(access, signature: signature)
        #expect(short.receivers.isEmpty)
        #expect(short.regular.map(actionName) == ["argument 1"])

        let unknown = LeanKlibCallArgumentPlan.plan(access, signature: nil)
        #expect(unknown.receivers.map(\.typeIndex) == [1])
        #expect(unknown.regular.isEmpty)
    }

    private func constant(_ marker: Int32) -> KlibIrExpression {
        KlibIrExpression(kind: .constInt(marker), typeIndex: marker, globalCoordinates: nil, localCoordinates: nil)
    }

    private func actionName(_ value: LeanKlibCallArgumentPlan.Value) -> String {
        switch value {
        case .supplied(let expression): "argument \(expression.typeIndex)"
        case .useDefault: "default"
        case .emptyVararg: "vararg"
        case .missingParameter: "missing parameter"
        case .missingRequired: "missing required"
        }
    }
}
