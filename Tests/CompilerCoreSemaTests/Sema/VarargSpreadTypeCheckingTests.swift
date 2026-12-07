@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct VarargSpreadTypeCheckingTests {
    @Test
    func acceptsPrimitiveArraySpreadArgument() throws {
        let ctx = try semaContext(from: """
        fun f(vararg v: Int) = v.size
        fun use(values: IntArray) { f(*values) }
        """, allowDefaultStdlibLibrary: true)

        #expect(!ctx.diagnostics.hasError, "Expected IntArray spread to be accepted, got: \(ctx.diagnostics.diagnostics)")
    }

    @Test
    func rejectsSpreadOfNonArrayArgument() throws {
        let ctx = try semaContext(from: """
        fun f(vararg v: Int) = v.size
        fun use() { f(*5) }
        """, expecting: [.error(atLeast: true)], allowDefaultStdlibLibrary: true)

        #expect(ctx.diagnostics.hasError, "Expected `f(*5)` to be rejected")
    }
}
