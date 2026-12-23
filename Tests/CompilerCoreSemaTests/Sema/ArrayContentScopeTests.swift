@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct ArrayContentScopeTests {
    @Test(arguments: [false, true])
    func nullablePrimitiveArrayContentUsesOrdinaryExtensionScope(useLocal: Bool) throws {
        let local = useLocal ? """
        private fun IntArray?.contentToString(): String = "local"
        private fun IntArray?.contentHashCode(): Int = 42
        """ : ""
        let ctx = try semaContext(from: [
            """
            package kotlin.collections
            fun IntArray?.contentToString(): String = "library"
            fun IntArray?.contentHashCode(): Int = 0
            """,
            """
            package witness
            \(local)
            fun text(value: IntArray?): String = value.contentToString()
            fun hash(value: IntArray?): Int = value.contentHashCode()
            """,
        ], includeStdlib: false)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        for name in ["contentToString", "contentHashCode"] {
            let call = try #require(memberCallExprIDs(named: name, in: ast, interner: ctx.interner)
                .first { isUserSourceExpr($0, in: ctx) })
            let binding = try #require(sema.bindings.callBinding(for: call))
            let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
            let owner = useLocal ? ["witness"] : ["kotlin", "collections"]
            #expect(symbol.fqName == (owner + [name]).map(ctx.interner.intern))
        }
    }
}
