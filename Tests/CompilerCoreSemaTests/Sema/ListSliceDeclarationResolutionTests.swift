@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct ListSliceOverloadResolutionTests {
    private static let rangeShape = "package kotlin.ranges; class IntRange"
    private static let sliceDeclarations = """
    package kotlin.collections

    fun <T> List<T>.slice(indices: IntRange): List<T> = this
    fun <T> List<T>.slice(indices: Iterable<Int>): List<T> = this
    """

    @Test
    func doesNotIgnoreAnUndeclaredSliceArgumentLabel() throws {
        let ctx = try semaContext(from: [Self.rangeShape, Self.sliceDeclarations, """
        fun invalid(list: List<Int>, indices: IntRange): List<Int> = list.slice(wrong = indices)
        """], expecting: [.error(atLeast: true)])
        let sema = try #require(ctx.sema)
        let slice = ["kotlin", "collections", "slice"].map(ctx.interner.intern)
        #expect(!sema.bindings.callBindings.values.contains { binding in
            sema.symbols.symbol(binding.chosenCallee)?.fqName == slice
        })
    }

    @Test
    func distinguishesDeclaredRangeAndIterableSliceParameters() throws {
        let ctx = try semaContext(from: [Self.rangeShape, Self.sliceDeclarations, """
        fun ranged(list: List<String>, indices: IntRange): List<String> = list.slice(indices = indices)
        fun many(list: List<String>, indices: Iterable<Int>): List<String> = list.slice(indices)
        """])
        let sema = try #require(ctx.sema)
        let fqName = ["kotlin", "collections", "slice"].map(ctx.interner.intern)
        let chosen = sema.bindings.callBindings.values.map(\.chosenCallee).filter {
            sema.symbols.symbol($0)?.fqName == fqName
        }
        #expect(Set(chosen).count == 2)
        let names = chosen.compactMap { id -> String? in
            guard let parameter = sema.symbols.functionSignature(for: id)?.parameterTypes.first,
                  case let .classType(classType) = sema.types.kind(of: parameter),
                  let symbol = sema.symbols.symbol(classType.classSymbol)
            else { return nil }
            return ctx.interner.resolve(symbol.name)
        }
        #expect(Set(names) == ["IntRange", "Iterable"])
    }

    @Test(arguments: [
        "fun invalid(list: List<Int>, indices: Iterable<Int>): List<Int> = list.slice(indices)",
        "fun invalid(list: MutableList<Int>): List<Int> = list.slice(0..1)",
        "fun invalid(list: List<Int>?, indices: Iterable<Int>): List<Int>? = list?.slice(indices)",
    ])
    func undeclaredSliceReportsAnUnresolvedMember(source: String) throws {
        let ctx = try semaContext(from: [source], expecting: [.error(atLeast: true)])
        #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0024" })
    }

    @Test
    func lexicalListSliceStillResolvesWithoutStdlib() throws {
        let ctx = try semaContext(from: ["""
        fun List<Int>.slice(marker: String): String = marker
        fun selected(list: List<Int>): String = list.slice(marker = "local")
        """])
        let sema = try #require(ctx.sema)
        let name = ctx.interner.intern("slice")
        #expect(sema.bindings.callBindings.values.contains { binding in
            sema.symbols.symbol(binding.chosenCallee)?.fqName == [name]
        })
    }

}

@Suite
struct ListSubListDeclarationTests {
    @Test
    func doesNotInventSubListWithoutAnAvailableDeclaration() throws {
        _ = try semaContext(from: """
        fun readOnly(values: List<Int>): List<Int> = values.subList(0, 1)
        fun mutable(values: MutableList<Int>): MutableList<Int> = values.subList(0, 1)
        """, expecting: [.error("KSWIFTK-SEMA-0024", count: 2)], includeStdlib: false)
    }

    @Test
    func usesVisibleExtensionWhenThereIsNoApplicableMember() throws {
        _ = try semaContext(from: """
        private fun List<Int>.subList(label: String): String = label
        fun select(values: List<Int>): String = values.subList(label = "lexical")
        """, includeStdlib: false)
    }
}
