@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

struct FloatingRangeMembershipResolutionTests {
    @Test func rejectsIncompatibleOrMislabelledArguments() throws {
        _ = try semaContext(from: """
        fun closedMismatch(): Boolean = (0.0..1.0).contains("never")
        fun openMismatch(): Boolean = (0.0..<1.0).contains("never")
        fun closedWrongLabel(): Boolean = (0.0..1.0).contains(wrong = 0.5)
        fun openWrongLabel(): Boolean = (0.0..<1.0).contains(wrong = 0.5)
        """, expecting: [.error("KSWIFTK-SEMA-0024", containing: "contains", count: 4)],
            includeStdlib: false)
    }

    @Test func retainsDirectMembership() throws {
        let ctx = try kirContext(from: """
        fun closed(value: Double): Boolean = (0.0..1.0).contains(value = value)
        fun open(value: Float): Boolean = (0f..<1f).contains(value)
        """, includeStdlib: false)
        let module = try #require(ctx.kir)
        for (function, link) in [
            ("closed", "__kk_double_range_contains"),
            ("open", "__kk_float_range_contains"),
        ] {
            let body = try findKIRFunctionBody(named: function, in: module, interner: ctx.interner)
            #expect(body.contains { instruction in
                if case let .call(_, callee, arguments, _, _, _, _, _) = instruction {
                    return ctx.interner.resolve(callee) == link && arguments.count == 2
                }
                return false
            })
        }
    }
}

extension FloatingRangeMembershipResolutionTests {
    @Test func retainsAnApplicableUserExtension() throws {
        let ctx = try kirContext(from: [
            """
            package kotlin.ranges
            interface ClosedFloatingPointRange<T> {
                fun contains(value: T): Boolean
            }
            """,
            """
        import kotlin.ranges.ClosedFloatingPointRange
        fun ClosedFloatingPointRange<Double>.contains(word: String): String = word
        fun check(): String = (0.0..1.0).contains("extension")
        """,
        ], includeStdlib: false)
        let sema = try #require(ctx.sema)
        let candidates = sema.symbols.lookupAll(fqName: [ctx.interner.intern("contains")])
        let symbol = try #require(candidates.first)
        #expect(sema.bindings.callBindings.values.contains { $0.chosenCallee == symbol })
        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "check", in: module, interner: ctx.interner)
        #expect(body.contains { instruction in
            if case let .call(chosen, _, _, _, _, _, _, _) = instruction { return chosen == symbol }
            return false
        })
    }
}
