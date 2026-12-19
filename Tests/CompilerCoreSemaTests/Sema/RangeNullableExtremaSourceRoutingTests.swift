@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

struct RangeNullableExtremaSourceRoutingTests {
    @Test func keepsSelectedUserExtensions() throws {
        let ctx = try kirContext(from: [
            """
            package kotlin.ranges
            class LongRange
            class CharRange
            """,
            """
            import kotlin.ranges.LongRange
            import kotlin.ranges.CharRange

            fun LongRange.firstOrNull(): String = "custom-first"
            fun CharRange.lastOrNull(): String = "custom-last"
            fun runLong(range: LongRange): String = range.firstOrNull()
            fun runChar(range: CharRange): String = range.lastOrNull()
            """,
        ], includeStdlib: false)
        let sema = try #require(ctx.sema)
        let module = try #require(ctx.kir)
        for (function, extensionName) in [("runLong", "firstOrNull"), ("runChar", "lastOrNull")] {
            let callee = ctx.interner.intern(extensionName)
            let selected = try #require(sema.symbols.lookup(fqName: [callee]))
            #expect(sema.bindings.callBindings.values.contains { $0.chosenCallee == selected })
            let body = try findKIRFunctionBody(named: function, in: module, interner: ctx.interner)
            #expect(body.contains { instruction in
                if case let .call(symbol, name, _, _, _, _, _, _) = instruction {
                    return symbol == selected && name == callee
                }
                return false
            })
        }
    }
}
