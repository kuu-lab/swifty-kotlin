#if canImport(Testing)
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct FloatingPointRangeContainsPlanLeanMigrationTests {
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
        #expect(kirCalls(to: .doubleToFloat, in: inclusiveBody, interner: ctx.interner).isEmpty)
        #expect(!inclusiveCallees.contains(runtimeCallee(.floatRangeContains)), "got: \(inclusiveCallees)")
        let inclusiveOps = binaryOperators(in: inclusiveBody)
        #expect(inclusiveOps.filter { $0 == .lessOrEqual }.count == 2, "got: \(inclusiveOps)")
        #expect(!inclusiveOps.contains(.lessThan), "got: \(inclusiveOps)")
    }

    @Test
    func rangeMembershipDoesNotUseTheWrongPrecisionConversions() throws {
        let ctx = makeContextFromSource("""
        fun stored(x: Double): Boolean {
            val range = 0.0f..1.0f
            return x in range
        }
        fun floatDirect(x: Float): Boolean = x in 0.0f..1.0f
        fun doubleDirect(x: Double): Boolean = x in 0.0..1.0
        """, includeStdlib: false)
        try runToKIR(ctx)
        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")
        let module = try #require(ctx.kir)

        let interner = ctx.interner
        let checks: [(function: String, prohibited: [KIRRuntimeFunction])] = [
            ("stored", [.floatRangeStart]),
            ("floatDirect", [.doubleToFloat, .floatToDoubleBits]),
            ("doubleDirect", [.floatToDoubleBits]),
        ]
        for check in checks {
            let body = try findKIRFunctionBody(named: check.function, in: module, interner: interner)
            for prohibited in check.prohibited {
                #expect(kirCalls(to: prohibited, in: body, interner: interner).isEmpty,
                        "Unexpected precision bridge in \(check.function)")
            }
        }
    }

    private func binaryOperators(in body: [KIRInstruction]) -> [KIRBinaryOp] {
        body.compactMap { instruction in
            guard case let .binary(op, _, _, _) = instruction else { return nil }
            return op
        }
    }
}
#endif
