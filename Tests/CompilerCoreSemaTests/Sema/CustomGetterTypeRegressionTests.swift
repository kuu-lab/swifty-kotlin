#if canImport(Testing)
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct CustomGetterTypeRegressionTests {
    @Test
    func blockGetterPreservesDeclaredPropertyTypeAtCallSite() throws {
        let ctx = try semaContext(from: """
        class C(val p: String) {
            val c: String get() { return p }
        }
        fun main() { println(C("/a").c.length) }
        """)
        #expect(ctx.diagnostics.diagnostics.isEmpty, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func blockGetterReturnTypeIsAvailableWithoutExpectedType() throws {
        let ctx = try semaContext(from: """
        val allDone get(): Boolean { return true }
        fun inferred() = allDone
        fun negated() = !allDone
        fun stringified() = allDone.toString()
        """)

        #expect(ctx.diagnostics.diagnostics.isEmpty, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let property = try #require(ctx.symbol("allDone"))
        #expect(sema.symbols.propertyType(for: property) == sema.types.booleanType)
    }

    @Test
    func trailingLambdaGetterPreservesCallAndDeclaredPropertyType() throws {
        let ctx = try semaContext(from: """
        class C(private val p: String) {
            val c: List<String> get() = p.split("/").filter { it.isNotEmpty() }
        }
        fun main() { println(C("/a/b").c.size) }
        """)
        #expect(ctx.diagnostics.diagnostics.isEmpty, "\(ctx.diagnostics.diagnostics)")
    }
}
#endif
