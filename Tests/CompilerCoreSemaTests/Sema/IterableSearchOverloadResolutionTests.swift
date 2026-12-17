@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct IterableSearchOverloadResolutionTests {
    @Test(arguments: ["indexOf", "lastIndexOf"], ["Iterable", "Collection"])
    func infersDeclaredCollectionSearchOverloads(name: String, receiver: String) throws {
        let stdlibSurface = """
        package kotlin.collections
        fun <T> \(receiver)<T>.\(name)(element: T): Int = 0
        """
        let source = """
        package test
        private fun \(receiver)<Int>.\(name)(element: String): String = element

        fun custom(values: \(receiver)<Int>): String = values.\(name)("custom")
        fun standard(values: \(receiver)<Int>): Int = values.\(name)(42)
        """
        let ctx = try semaContext(
            from: [stdlibSurface, source], includeStdlib: false, allowDefaultStdlibLibrary: false
        )
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let calls = memberCallExprIDs(named: name, in: ast, path: ctx.options.inputs[1], ctx: ctx, interner: ctx.interner)
        #expect(calls.count == 2)
        let chosenPaths = try calls.map { expr -> String in
            let call = try #require(sema.bindings.callBindings[expr])
            let file = try #require(sema.symbols.sourceFileID(for: call.chosenCallee))
            return ctx.sourceManager.path(of: file)
        }
        #expect(chosenPaths == [ctx.options.inputs[1], ctx.options.inputs[0]])
    }
}
