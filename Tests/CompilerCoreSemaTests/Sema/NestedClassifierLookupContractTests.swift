@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite struct NestedClassifierLookupContractTests {
    @Test func sameShortNameNestedClassifiersRetainTheirQualifiedOwners() throws {
        let ctx = try semaContext(from: """
        class First { class Entry(val value: Int) }
        class Second { class Entry(val value: Int) }
        object Namespace { object Entry }
        object OtherNamespace { object Entry }
        fun construct(): First.Entry = First.Entry(1)
        fun singleton(): Namespace.Entry = Namespace.Entry
        """, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let expectedClass = try #require(ctx.symbol("First.Entry"))
        let expectedObject = try #require(ctx.symbol("Namespace.Entry"))
        let calls = allExprIDs(in: ast, path: ctx.inputPath(), ctx: ctx) { _, expr in
            guard case let .memberCall(_, name, _, _, _) = expr else { return false }
            return ctx.interner.resolve(name) == "Entry"
        }
        #expect(calls.count == 2)
        for call in calls {
            if ast.arena.isExplicitCall(call) {
                let selected = try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
                #expect(sema.symbols.symbol(selected)?.kind == .constructor)
                #expect(sema.symbols.parentSymbol(for: selected) == expectedClass)
            } else {
                #expect(sema.bindings.identifierSymbol(for: call) == expectedObject)
                #expect(sema.bindings.callBinding(for: call) == nil)
            }
        }
    }
}
