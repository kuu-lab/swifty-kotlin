#if canImport(Testing)
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite struct ImplicitReceiverMemberLookupContractTests {
    @Test(arguments: ["Boolean", "String"])
    func nearerOrdinaryMemberWinsOnlyWhenApplicable(innerParameter: String) throws {
        let ctx = try semaContext(from: """
        class Outer { fun pick(value: Boolean): Int = 1 }
        class Inner { fun pick(value: \(innerParameter)): Int = 2 }
        fun <T, R> scopeOf(receiver: T, block: T.() -> R): R = receiver.block()
        fun select(outer: Outer, inner: Inner): Int =
            scopeOf(outer) { scopeOf(inner) { pick(true) } }
        """, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let call = try #require(nameRefCallExprID(named: "pick", in: ast, interner: ctx.interner))
        let chosen = try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
        let expectedOwner = innerParameter == "Boolean" ? "Inner" : "Outer"
        #expect(sema.symbols.symbol(chosen)?.fqName.map { ctx.interner.resolve($0) } == [expectedOwner, "pick"])
    }
}
#endif
