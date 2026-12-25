@testable import CompilerTestSupport
import Testing
@testable import CompilerCore

@Suite
struct ListDropLastWhileDeclarationTests {
    @Test
    func doesNotInventADropLastWhileDeclaration() throws {
        _ = try semaContext(from: """
        fun tail(values: List<Int>): List<Int> = values.dropLastWhile { it < 3 }
        """, expecting: [.error("KSWIFTK-SEMA-0024")], includeStdlib: false)
    }

    @Test
    func resolvesAVisibleOverloadWithItsOwnParameterAndResultTypes() throws {
        _ = try semaContext(from: """
        private fun List<Int>.dropLastWhile(label: String): String = label
        fun tail(values: List<Int>): String = values.dropLastWhile(label = "local")
        """, includeStdlib: false)
    }
}

@Suite
struct ListTakeLastWhileDeclarationTests {
    @Test
    func doesNotInventATakeLastWhileDeclaration() throws {
        _ = try semaContext(from: """
        fun tail(values: List<Int>): List<Int> = values.takeLastWhile { it < 3 }
        """, expecting: [.error("KSWIFTK-SEMA-0024")], includeStdlib: false)
    }

    @Test
    func resolvesAVisibleOverloadWithItsOwnParameterAndResultTypes() throws {
        _ = try semaContext(from: """
        private fun List<Int>.takeLastWhile(label: String): String = label
        fun tail(values: List<Int>): String = values.takeLastWhile(label = "local")
        """, includeStdlib: false)
    }

    @Test
    func ordinaryPredicateOverloadDoesNotUseDeferredHOFMarker() throws {
        let context = try semaContext(from: """
        package sample
        private fun List<Int>.takeLastWhile(predicate: (Int) -> Boolean): String =
            if (predicate(1)) "yes" else "no"
        fun tail(values: List<Int>): String = values.takeLastWhile { it < 3 }
        fun safe(values: List<Int>?): String? = values?.takeLastWhile { it < 3 }
        """, includeStdlib: false)
        let ast = try #require(context.ast)
        let sema = try #require(context.sema)
        let calls = allExprIDs(in: ast, path: context.inputPath(), ctx: context) { _, expression in
            switch expression {
            case let .memberCall(_, name, _, _, _), let .safeMemberCall(_, name, _, _, _):
                return context.interner.resolve(name) == "takeLastWhile"
            default:
                return false
            }
        }
        #expect(calls.count == 2)
        for call in calls {
            let args: [CallArgument]
            switch ast.arena.expr(call) {
            case let .memberCall(_, _, _, values, _), let .safeMemberCall(_, _, _, values, _):
                args = values
            default:
                continue
            }
            let binding = try #require(sema.bindings.callBinding(for: call))
            let selected = try #require(sema.symbols.symbol(binding.chosenCallee))
            #expect(selected.fqName.map(context.interner.resolve) == ["sample", "takeLastWhile"])
            #expect(!sema.bindings.isCollectionHOFLambdaExpr(args[0].expr))
        }
    }
}
