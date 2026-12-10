#if canImport(Testing)
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct FloatingPointRangeContainsPlanLeanMigrationTests {
    private typealias Plan = LeanFloatingPointRangeContainsPlanner.Plan

    private func referencePlan(
        elementType: TypeID?,
        valueType: TypeID,
        floatType: TypeID,
        doubleType: TypeID,
        rangeOperator: BinaryOp?
    ) -> Plan? {
        guard let elementType else { return nil }
        if elementType == floatType {
            if valueType == floatType {
                return .floatDirect
            }
            guard valueType == doubleType else { return nil }
            if rangeOperator == .rangeTo || rangeOperator == .rangeUntil {
                return .promoteFloatBounds(endExclusive: rangeOperator == .rangeUntil)
            }
            return .truncateValueToFloat
        }
        if elementType == doubleType {
            guard valueType == doubleType || valueType == floatType else { return nil }
            return .doubleDirect
        }
        return nil
    }

    @Test
    func exhaustiveDecisionMatrixMatchesPreMigrationSwiftLogic() {
        let (_, _, types, _) = makeSemaModule()
        let floatType = types.floatType
        let doubleType = types.doubleType
        let otherType = types.intType
        let elementTypes: [TypeID?] = [nil, floatType, doubleType, otherType]
        let valueTypes = [floatType, doubleType, otherType]
        let operators: [BinaryOp?] = [nil, .rangeTo, .rangeUntil, .downTo, .add, .lessThan]

        for elementType in elementTypes {
            for valueType in valueTypes {
                for rangeOperator in operators {
                    let input = LeanFloatingPointRangeContainsPlanner.Input(
                        elementType: elementType,
                        valueType: valueType,
                        floatType: floatType,
                        doubleType: doubleType,
                        rangeOperator: rangeOperator
                    )
                    let expected = referencePlan(
                        elementType: elementType,
                        valueType: valueType,
                        floatType: floatType,
                        doubleType: doubleType,
                        rangeOperator: rangeOperator
                    )
                    #expect(
                        LeanFloatingPointRangeContainsPlanner.authoritativeDecision(input).plan == expected,
                        "element=\(String(describing: elementType)) value=\(valueType) op=\(String(describing: rangeOperator))"
                    )
                }
            }
        }
    }

    @Test
    func directFloatRangePromotesBoundsForInclusiveEnd() throws {
        let ctx = makeContextFromSource("""
        fun inclusive(x: Double): Boolean = x in 0.0f..1.0f
        """, includeStdlib: false)
        try runToKIR(ctx)
        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")
        let module = try #require(ctx.kir)

        let inclusiveBody = try findKIRFunctionBody(named: "inclusive", in: module, interner: ctx.interner)
        let inclusiveCallees = extractCallees(from: inclusiveBody, interner: ctx.interner)
        #expect(inclusiveCallees.contains("__kk_float_range_start"), "got: \(inclusiveCallees)")
        #expect(inclusiveCallees.contains("__kk_float_range_endInclusive"), "got: \(inclusiveCallees)")
        #expect(inclusiveCallees.filter { $0 == "__kk_float_to_double_bits" }.count == 2, "got: \(inclusiveCallees)")
        #expect(!inclusiveCallees.contains("kk_double_to_float"), "got: \(inclusiveCallees)")
        #expect(!inclusiveCallees.contains(runtimeCallee(.floatRangeContains)), "got: \(inclusiveCallees)")
        let inclusiveOps = binaryOperators(in: inclusiveBody)
        #expect(inclusiveOps.filter { $0 == .lessOrEqual }.count == 2, "got: \(inclusiveOps)")
        #expect(!inclusiveOps.contains(.lessThan), "got: \(inclusiveOps)")
    }

    @Test
    func storedFloatRangeTruncatesDoubleValueWhileOtherPlansUseRuntimeContains() throws {
        let ctx = makeContextFromSource("""
        fun stored(x: Double): Boolean {
            val range = 0.0f..1.0f
            return x in range
        }
        fun floatDirect(x: Float): Boolean = x in 0.0f..1.0f
        fun doubleWidened(x: Float): Boolean = x in 0.0..1.0
        fun doubleDirect(x: Double): Boolean = x in 0.0..1.0
        """, includeStdlib: false)
        try runToKIR(ctx)
        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")
        let module = try #require(ctx.kir)

        let storedBody = try findKIRFunctionBody(named: "stored", in: module, interner: ctx.interner)
        let storedCallees = extractCallees(from: storedBody, interner: ctx.interner)
        #expect(storedCallees.filter { $0 == "kk_double_to_float" }.count == 1, "got: \(storedCallees)")
        #expect(storedCallees.contains(runtimeCallee(.floatRangeContains)), "got: \(storedCallees)")
        #expect(!storedCallees.contains("__kk_float_range_start"), "got: \(storedCallees)")

        let floatDirectBody = try findKIRFunctionBody(named: "floatDirect", in: module, interner: ctx.interner)
        let floatDirectCallees = extractCallees(from: floatDirectBody, interner: ctx.interner)
        #expect(floatDirectCallees.contains(runtimeCallee(.floatRangeContains)), "got: \(floatDirectCallees)")
        #expect(!floatDirectCallees.contains("kk_double_to_float"), "got: \(floatDirectCallees)")
        #expect(!floatDirectCallees.contains("__kk_float_to_double_bits"), "got: \(floatDirectCallees)")

        let widenedBody = try findKIRFunctionBody(named: "doubleWidened", in: module, interner: ctx.interner)
        let widenedCallees = extractCallees(from: widenedBody, interner: ctx.interner)
        #expect(widenedCallees.filter { $0 == "__kk_float_to_double_bits" }.count == 1, "got: \(widenedCallees)")
        #expect(widenedCallees.contains(runtimeCallee(.doubleRangeContains)), "got: \(widenedCallees)")

        let doubleBody = try findKIRFunctionBody(named: "doubleDirect", in: module, interner: ctx.interner)
        let doubleCallees = extractCallees(from: doubleBody, interner: ctx.interner)
        #expect(doubleCallees.contains(runtimeCallee(.doubleRangeContains)), "got: \(doubleCallees)")
        #expect(!doubleCallees.contains("__kk_float_to_double_bits"), "got: \(doubleCallees)")
    }

    private func binaryOperators(in body: [KIRInstruction]) -> [KIRBinaryOp] {
        body.compactMap { instruction in
            guard case let .binary(op, _, _, _) = instruction else { return nil }
            return op
        }
    }
}
#endif
