@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct CollectionPredicateSliceResolutionTests {
    @Test
    func takeWhileAndDropWhileUseDeclaredPredicatesAcrossReceivers() throws {
        let context = try kirContext(from: """
        fun list(value: List<Int>): List<Int> = value.takeWhile(predicate = { it > 0 })
        fun iterable(value: Iterable<String>): List<String> = value.dropWhile(predicate = { it.isEmpty() })
        fun set(value: Set<Int>): List<Int> = value.takeWhile(predicate = { it > 0 })
        fun sequence(value: Sequence<Int>?): Sequence<Int>? = value?.dropWhile(predicate = { it > 0 })
        fun array(value: Array<out Int>): List<Int> = value.takeWhile(predicate = { it > 0 })
        fun primitive(value: IntArray): List<Int> = value.dropWhile(predicate = { it > 0 })
        fun typed(value: Sequence<Int>, predicate: (Int) -> Boolean): Sequence<Int> =
            value.takeWhile(predicate = predicate)
        """, includeStdlib: true, allowDefaultStdlibLibrary: true)
        let ast = try #require(context.ast)
        let sema = try #require(context.sema)
        let ids = allExprIDs(in: ast, path: context.inputPath(), ctx: context) { _, expression in
            switch expression {
            case let .memberCall(_, callee, _, _, _), let .safeMemberCall(_, callee, _, _, _):
                return ["takeWhile", "dropWhile"].contains(context.interner.resolve(callee))
            default:
                return false
            }
        }
        #expect(ids.count == 7)
        for id in ids {
            let binding = try #require(sema.bindings.callBinding(for: id))
            #expect(sema.symbols.isSourceBackedSymbol(binding.chosenCallee))
            #expect(!sema.symbols.isSyntheticStubSymbol(binding.chosenCallee))
            #expect(binding.parameterMapping == [0: 0])
        }
    }

    @Test
    func invalidPredicateAndMissingDeclarationAreRejected() throws {
        _ = try semaContext(from: """
        fun wrongLabel(value: List<Int>) = value.dropWhile(wrong = { x: Int -> x > 0 })
        fun wrongResult(value: Sequence<Int>) = value.takeWhile { it.toString() }
        """, expecting: [.error(count: 2)], includeStdlib: true, allowDefaultStdlibLibrary: true)
        _ = try semaContext(from: """
        fun noDeclaration(value: List<Int>) = value.takeWhile { x: Int -> x > 0 }
        """, expecting: [.error("KSWIFTK-SEMA-0024", containing: "takeWhile")])
    }
}
