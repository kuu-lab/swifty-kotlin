#if canImport(Testing)
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct ContextParameterDefaultArgumentTests {
    @Test
    func namedContextParameterIsInDefaultValueScope() throws {
        let ctx = try semaContext(
            from: """
        class C(val value: Int)

        context(ctx: C)
        fun topLevel(value: C = ctx) = value.value

        fun enclosing() {
            context(ctx: C)
            fun local(value: C = ctx) = value.value
        }
        """,
            frontendFlags: ["opt-in=kotlin.ExperimentalContextParameters"],
            includeStdlib: false
        )

        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }
}
#endif
