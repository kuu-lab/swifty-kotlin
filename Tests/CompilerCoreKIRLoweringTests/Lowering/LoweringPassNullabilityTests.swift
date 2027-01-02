#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

extension LoweringPassRegressionTests {
    @Test
    func testNullAssertOnNonNullUnboxedValueClassSkipsProbe() throws {
        let source = """
        value class V(val x: String?)
        fun read(v: V): String? = (v!!).x
        """
        let callees = try loweredCallees(for: source, function: "read", includeStdlib: false)
        #expect(!callees.contains("kk_op_notnull"), "v!! on a non-null unboxed value class must not probe the raw payload slot: \(callees)")
    }

    @Test
    func testNullAssertOnSentinelCollidingValueClassSkipsProbe() throws {
        let source = """
        value class VL(val x: Long)
        fun read(v: VL): Long = (v!!).x
        """
        let callees = try loweredCallees(for: source, function: "read", includeStdlib: false)
        #expect(!callees.contains("kk_op_notnull"), "v!! on a value class whose flat payload can collide with the null sentinel (Long.MIN_VALUE) must not probe it: \(callees)")
    }

    @Test
    func testNullAssertOnNonNullPrimitiveSkipsProbe() throws {
        let source = """
        fun read(v: Long): Long = v!!
        """
        let callees = try loweredCallees(for: source, function: "read", includeStdlib: false)
        #expect(!callees.contains("kk_op_notnull"), "v!! on a non-null primitive must not probe the raw slot (Long.MIN_VALUE is a valid value): \(callees)")
    }

    private func loweredCallees(for source: String, function functionName: String, includeStdlib: Bool = true) throws -> [String] {
        var callees: [String] = []
        try withTemporaryFiles(contents: [source]) { paths in
            let ctx = makeCompilationContext(inputs: paths, emit: .object, includeStdlib: includeStdlib)
            try runToLowering(ctx)

            for path in paths {
                let errors = diagnosticsForPath(path, in: ctx).filter { $0.severity == .error }
                #expect(errors.isEmpty, "Unexpected errors for \(path): \(errors.map(\.message))")
            }

            let module: KIRModule = try #require(ctx.kir)
            let interner = ctx.interner
            let function = try findKIRFunction(named: functionName, in: module, interner: interner)
            callees = extractCallees(from: function.body, interner: interner)
        }
        return callees
    }
}

extension LoweringPassRegressionTests {
    @Test(arguments: ["x == null", "null == x"])
    func testAnyOperandNullLiteralUsesRawNullCheck(comparison: String) throws {
        let source = """
        fun check(x: Any?): Boolean = \(comparison)
        """
        let callees = try loweredCallees(for: source, function: "check", includeStdlib: false)
        #expect(!callees.contains(RuntimeCall.structuralEq.name), "`\(comparison)` must not consult Any.equals, got: \(callees)")
    }

    @Test
    func testAnyOperandNotNullLiteralUsesRawNullCheck() throws {
        let source = """
        fun check(x: Any?): Boolean = x != null
        """
        let callees = try loweredCallees(for: source, function: "check", includeStdlib: false)
        #expect(!callees.contains(RuntimeCall.structuralNe.name), "`x != null` must not consult Any.equals, got: \(callees)")
    }

    @Test
    func testClassOperandNullLiteralUsesRawNullCheck() throws {
        let source = """
        class C
        fun check(c: C?): Boolean = c == null
        """
        let callees = try loweredCallees(for: source, function: "check", includeStdlib: false)
        #expect(!callees.contains(RuntimeCall.structuralEq.name), "class `== null` must not consult Any.equals, got: \(callees)")
    }

    @Test
    func testNullablePrimitiveNullLiteralKeepsSentinelSafeComparison() throws {
        let source = """
        fun check(x: Long?): Boolean = x == null
        """
        let callees = try loweredCallees(for: source, function: "check", includeStdlib: false)
        #expect(!callees.contains(RuntimeCall.opEq.name), "`Long? == null` must not use raw kk_op_eq, got: \(callees)")
    }

}

extension LoweringPassRegressionTests {
    @Test
    func testSetOfMixedLongLiteralBoxesBothElementsAsLong() throws {
        let source = """
        fun main() {
            val values = setOf(1, 1L)
            println(values.size)
        }
        """
        let callees = try loweredCallees(for: source, function: "main")
        let boxCallees = callees.filter { $0.hasPrefix("kk_box_") || $0.hasPrefix("__kk_box_") }
        #expect(!boxCallees.contains(RuntimeCall.boxIntStatic.name), "No set element should be boxed as Int: \(boxCallees)")
    }

    @Test(arguments: ["mutableListOf", "arrayListOf", "listOfNotNull"])
    func testMutableListFactoriesBoxExplicitLongLiteralAsLong(factory: String) throws {
        let source = """
        fun main() {
            val values = \(factory)<Long>(1)
            println(values[0])
        }
        """
        let callees = try loweredCallees(for: source, function: "main")
        let boxCallees = callees.filter { $0.hasPrefix("kk_box_") || $0.hasPrefix("__kk_box_") }
        #expect(
            !boxCallees.contains { $0.hasPrefix("kk_box_int") || $0.hasPrefix("__kk_box_int") },
            "\(factory)<Long>(1) must not box its element as Int: \(boxCallees)"
        )
    }

    @Test(arguments: ["mutableListOf", "arrayListOf", "listOfNotNull"])
    func testMutableListFactoriesBoxMixedLiteralsAsInferredLong(factory: String) throws {
        let source = """
        fun main() {
            val values = \(factory)(1, 1L)
            println(values[0])
        }
        """
        let callees = try loweredCallees(for: source, function: "main")
        let boxCallees = callees.filter { $0.hasPrefix("kk_box_") || $0.hasPrefix("__kk_box_") }
        #expect(
            !boxCallees.contains { $0.hasPrefix("kk_box_int") || $0.hasPrefix("__kk_box_int") },
            "\(factory)(1, 1L) must not box an element as Int: \(boxCallees)"
        )
    }

    @Test
    func testGenericCallsBoxContextualLongIntegerLiteralsAsLong() throws {
        let source = """
        fun <T> eq(a: T, b: T): Boolean = a == b
        fun longResult(): Long = 0L

        fun main() {
            eq(0, 0L)
            eq(0, longResult())
            val value: Long = 0
            eq(0, value)
        }
        """
        let callees = try loweredCallees(for: source, function: "main", includeStdlib: false)
        #expect(!callees.contains(RuntimeCall.boxIntStatic.name), "A Long-context integer literal must not be boxed as Int: \(callees)")
    }

    @Test
    func testNullableValueClassReturnPreservesTypedLongBox() throws {
        let source = """
        value class Counter(val raw: Long)
        fun sentinelNullableReturn(c: Counter): Counter? = c
        """
        let callees = try loweredCallees(for: source, function: "sentinelNullableReturn", includeStdlib: false)
        #expect(!callees.contains(RuntimeCall.boxLongNonnullStatic.name))
    }

    @Test
    func testNullableValueClassReturnPassesPrimitiveBoxFlags() throws {
        let source = """
        value class Counter(val raw: Long)
        value class UnsignedCounter(val raw: ULong)
        fun sentinelLongReturn(c: Counter): Counter? = c
        fun sentinelULongReturn(c: UnsignedCounter): UnsignedCounter? = c
        """
        let flags = try loweredValueClassPrimitiveBoxFlags(
            for: source,
            functions: ["sentinelLongReturn", "sentinelULongReturn"]
        )
        #expect(flags["sentinelLongReturn"] == [[0, 1]], "Long boxing must be signed and static: \(flags)")
        #expect(flags["sentinelULongReturn"] == [[1, 1]], "ULong boxing must be unsigned and static: \(flags)")
    }

    @Test(arguments: ["c == expected", "expected == c", "c != expected", "expected != c"])
    func testNullableValueClassEqualityUsesSentinelSafeComparison(comparison: String) throws {
        let source = """
        value class Counter(val raw: Long)
        fun sentinelEquality(c: Counter?, expected: Counter): Boolean = \(comparison)
        """
        let callees = try loweredCallees(for: source, function: "sentinelEquality", includeStdlib: false)
        #expect(!callees.contains(RuntimeCall.structuralEq.name))
        #expect(!callees.contains(RuntimeCall.structuralNe.name))
    }

    private func loweredValueClassPrimitiveBoxFlags(
        for source: String,
        functions functionNames: [String]
    ) throws -> [String: [[Int64]]] {
        var flagsByFunction: [String: [[Int64]]] = [:]
        let ctx = try loweringContext(from: source, includeStdlib: false)
        let module: KIRModule = try #require(ctx.kir)
        for functionName in functionNames {
            let function = try findKIRFunction(named: functionName, in: module, interner: ctx.interner)
            let calls = function.body.compactMap { instruction -> [KIRExprID]? in
                guard case let .call(_, _, arguments, result?, _, _, _, _) = instruction,
                      function.body.contains(.returnValue(result))
                else { return nil }
                return arguments
            }
            #expect(calls.count == 1, "Expected one primitive value-class box call in \(functionName): \(calls)")
            flagsByFunction[functionName] = calls.map { arguments in
                #expect(arguments.count == 4, "Primitive value-class box call must have four arguments: \(arguments)")
                return arguments.suffix(2).compactMap { argument in
                    guard case let .intLiteral(value)? = module.arena.expr(argument) else { return nil }
                    return value
                }
            }
        }
        return flagsByFunction
    }

    @Test
    func testNullableBooleanEqualsLiteralUsesStructuralEquality() throws {
        let source = """
        fun checkNullableBooleanEqualsFalse(b: Boolean?): Boolean {
            return b == false
        }
        """
        let callees = try loweredCallees(for: source, function: "checkNullableBooleanEqualsFalse")
        #expect(!callees.contains(RuntimeCall.opEq.name), "Boolean? == false must not fall back to raw kk_op_eq, got: \(callees)")
    }

    @Test
    func testNullableBooleanNotEqualsLiteralUsesStructuralEquality() throws {
        let source = """
        fun checkNullableBooleanNotEqualsFalse(b: Boolean?): Boolean {
            return b != false
        }
        """
        let callees = try loweredCallees(for: source, function: "checkNullableBooleanNotEqualsFalse")
        #expect(!callees.contains(RuntimeCall.opNe.name), "Boolean? != false must not fall back to raw kk_op_ne, got: \(callees)")
    }

    @Test
    func testNullableIntEqualsLiteralUsesStructuralEquality() throws {
        let source = """
        fun checkNullableIntEqualsZero(i: Int?): Boolean {
            return i == 0
        }
        """
        let callees = try loweredCallees(for: source, function: "checkNullableIntEqualsZero")
        #expect(!callees.contains(RuntimeCall.opEq.name), "Int? == 0 must not fall back to raw kk_op_eq, got: \(callees)")
    }

    @Test
    func testNonNullBooleanEqualityKeepsRawOpPath() throws {
        let source = """
        fun checkNonNullBooleanEqualsFalse(b: Boolean): Boolean {
            return b == false
        }
        """
        let callees = try loweredCallees(for: source, function: "checkNonNullBooleanEqualsFalse")
        #expect(!callees.contains(RuntimeCall.structuralEq.name), "Non-null Boolean == false should not need structural equality, got: \(callees)")
    }

    @Test
    func testNonNullIntInequalityKeepsRawOpPath() throws {
        let source = """
        fun checkNonNullIntNotEqualsZero(i: Int): Boolean {
            return i != 0
        }
        """
        let callees = try loweredCallees(for: source, function: "checkNonNullIntNotEqualsZero")
        #expect(!callees.contains(RuntimeCall.structuralNe.name), "Non-null Int != 0 should not need structural equality, got: \(callees)")
    }

    // Long?/ULong?/Double?/Float? are the only primitives whose full raw
    // (unboxed) value range coincides with the runtime null sentinel
    // (Long.MIN_VALUE, ULong 2^63, -0.0's bit pattern). kk_structural_eq/ne's
    // "raw value equals the sentinel implies null" guess cannot distinguish
    // a genuine null from a genuine value sharing that bit pattern, so these
    // route through kk_nullable_primitive_eq/ne instead, which resolves
    // nullness from each operand's own static-type-known boxing state.

    @Test
    func testNullableLongEqualsLiteralUsesNullablePrimitiveEquality() throws {
        let source = """
        fun checkNullableLongEqualsZero(l: Long?): Boolean {
            return l == 0L
        }
        """
        let callees = try loweredCallees(for: source, function: "checkNullableLongEqualsZero")
        #expect(!callees.contains(RuntimeCall.structuralEq.name), "Long? == 0L must not use the sentinel-ambiguous kk_structural_eq, got: \(callees)")
        #expect(!callees.contains(RuntimeCall.opEq.name), "Long? == 0L must not fall back to raw kk_op_eq, got: \(callees)")
    }

    @Test
    func testNullableDoubleNotEqualsLiteralUsesNullablePrimitiveEquality() throws {
        let source = """
        fun checkNullableDoubleNotEqualsZero(d: Double?): Boolean {
            return d != 0.0
        }
        """
        let callees = try loweredCallees(for: source, function: "checkNullableDoubleNotEqualsZero")
        #expect(!callees.contains(RuntimeCall.opDne.name), "Double? != 0.0 must not fall back to the fixed-IEEE kk_op_dne, got: \(callees)")
    }

    @Test
    func testNonNullDoubleInequalityKeepsIEEEPath() throws {
        let source = """
        fun checkNonNullDoubleNotEqualsZero(d: Double): Boolean {
            return d != 0.0
        }
        """
        let callees = try loweredCallees(for: source, function: "checkNonNullDoubleNotEqualsZero")
        #expect(!callees.contains(RuntimeCall.nullablePrimitiveNe.name), "Non-null Double != 0.0 should not need null-aware equality, got: \(callees)")
    }

    @Test(arguments: ["a == b", "b == a", "a != b", "b != a"])
    func testNonNullDoubleEqualityAgainstAnyBoxesFloatingOperand(comparison: String) throws {
        let source = """
        fun compare(a: Double, b: Any?): Boolean = \(comparison)
        """
        let callees = try loweredCallees(for: source, function: "compare", includeStdlib: false)
        #expect(!callees.contains("kk_op_deq"), "Double/Any? equality must not use numeric equality, got: \(callees)")
    }

}
#endif
