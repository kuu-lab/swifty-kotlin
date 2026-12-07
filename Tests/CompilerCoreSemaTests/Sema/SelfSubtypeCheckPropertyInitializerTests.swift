#if canImport(Testing)
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct SelfSubtypeCheckPropertyInitializerTests {
    @Test
    func narrowsThisInPropertyInitializerWhenCheckingItsOwnSubtype() throws {
        let source = """
        open class Variable {
            val lightVar: LightVariable = if (this is LightVariable) this else LightVariable()
        }

        class LightVariable() : Variable()

        fun box(): String {
            Variable()
            return "OK"
        }
        """
        let ctx = try semaContext(from: source, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "got: \(ctx.diagnostics.diagnostics)")
    }
}
#endif
