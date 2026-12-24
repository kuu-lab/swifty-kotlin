@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct DistinctDeclarationResolutionTests {
    @Test
    func declarationsPreserveElementTypesAcrossReceiverFamilies() throws {
        let context = try kirContext(from: """
        fun list(value: List<Int>): List<Int> = value.distinct()
        fun iterable(value: Iterable<String>): List<String> = value.distinct()
        fun set(value: Set<String>): List<String> = value.distinct()
        fun sequence(value: Sequence<Int>?): Sequence<Int>? = value?.distinct()
        fun array(value: Array<out String>): List<String> = value.distinct()
        fun primitive(value: IntArray): List<Int> = value.distinct()
        """, includeStdlib: true, allowDefaultStdlibLibrary: true)
        let ast = try #require(context.ast)
        let sema = try #require(context.sema)
        let ids = allExprIDs(in: ast, path: context.inputPath(), ctx: context) { _, expression in
            switch expression {
            case let .memberCall(_, callee, _, _, _), let .safeMemberCall(_, callee, _, _, _):
                return callee == context.interner.intern("distinct")
            default:
                return false
            }
        }
        #expect(ids.count == 6)
        for id in ids {
            let binding = try #require(sema.bindings.callBinding(for: id))
            #expect(sema.symbols.isSourceBackedSymbol(binding.chosenCallee))
            #expect(!sema.symbols.isSyntheticStubSymbol(binding.chosenCallee))
            #expect(binding.parameterMapping.isEmpty)
        }
    }

    @Test
    func noStdlibDoesNotFabricateAListDistinctDeclaration() throws {
        _ = try semaContext(from: """
        fun missing(value: List<Int>) = value.distinct()
        """, expecting: [.error("KSWIFTK-SEMA-0024", containing: "distinct")])
    }

    @Test
    func invalidDistinctShapesAndNonIterableReceiverAreRejected() throws {
        _ = try semaContext(from: """
        fun a(value: List<Int>) = value.distinct(42)
        fun b(value: Sequence<Int>) = value.distinct(callback = { x: Int -> x })
        fun c(value: Map<Int, Int>) = value.distinct()
        """, expecting: [.error(count: 3)], includeStdlib: true, allowDefaultStdlibLibrary: true)
    }
}
