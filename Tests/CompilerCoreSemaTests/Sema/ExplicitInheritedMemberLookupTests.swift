@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct ExplicitInheritedMemberLookupTests {
    @Test
    func inheritedOwnersKeepNearestOverrideAndSameArityOverload() throws {
        let ctx = makeContextFromSource("""
        interface Root {
            fun choose(value: String): String
            fun choose(value: Int): Int
        }
        interface Left : Root
        interface Right : Root
        open class Base : Left, Right {
            override fun choose(value: String): String = value
            override fun choose(value: Int): Int = value
            private fun hidden(): Int = 0
        }
        class Child : Base() {
            override fun choose(value: String): String = value
        }
        fun readText(receiver: Child): String = receiver.choose("text")
        fun readNumber(receiver: Child): Int = receiver.choose(4)
        """, includeStdlib: false)
        try runSema(ctx)

        #expect(ctx.diagnostics.diagnostics.isEmpty)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let child = try #require(ctx.symbol("Child"))
        let base = try #require(ctx.symbol("Base"))
        let root = try #require(ctx.symbol("Root"))
        let receiver = sema.types.make(.classType(ClassType(classSymbol: child, args: [], nullability: .nonNull)))
        let helpers = TypeCheckHelpers()
        let name = ctx.interner.intern("choose")

        let visible = helpers.collectMemberFunctionCandidates(
            named: name, receiverType: receiver, sema: sema, interner: ctx.interner
        )
        #expect(visible.count == 2)
        #expect(visible.map { sema.symbols.parentSymbol(for: $0) } == [child, base])
        #expect(visible.map { sema.symbols.functionSignature(for: $0)?.parameterTypes } == [
            [sema.types.stringType], [sema.types.intType],
        ])
        // Filtering intermediate owners must still traverse the diamond.
        let onlyRoot = helpers.collectMemberFunctionCandidates(
            named: name, receiverType: receiver, sema: sema, allowedOwnerSymbols: [root], interner: ctx.interner
        )
        #expect(onlyRoot.count == 2)
        #expect(Set(onlyRoot).count == 2)
        #expect(onlyRoot.allSatisfy { sema.symbols.parentSymbol(for: $0) == root })
        #expect(helpers.collectMemberFunctionCandidates(
            named: ctx.interner.intern("hidden"), receiverType: receiver, sema: sema, interner: ctx.interner
        ).isEmpty)

        let calls = memberCallExprIDs(named: "choose", in: ast, interner: ctx.interner)
            .filter { isUserSourceExpr($0, in: ctx) }
        #expect(calls.count == 2)
        #expect(Set(calls.compactMap { sema.bindings.callBinding(for: $0)?.chosenCallee }) == Set(visible))
    }
}
