@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct FlattenOrdinaryResolutionTests {
    @Test
    func nestedReceiversUseKotlinDeclarationsAndLexicalPriority() throws {
        let ctx = try semaContext(from: """
        class Fixed<T> : Iterable<String?> {
            override fun iterator(): Iterator<String?> = listOf(null, "xy").iterator()
        }
        class FixedSeq<T> : Sequence<String?> {
            override fun iterator(): Iterator<String?> = listOf(null, "zz").iterator()
        }
        fun lists(items: List<List<Int>>): List<Int> = items.flatten()
        fun inheritedIterable(items: List<Fixed<Boolean>>): List<String?> = items.flatten()
        fun seqIterable(items: Sequence<Iterable<String?>>): Sequence<String?> = items.flatten()
        fun seqSequence(items: Sequence<Sequence<String?>>): Sequence<String?> = items.flatten()
        fun inheritedSequence(items: Sequence<FixedSeq<Boolean>>): Sequence<String?> = items.flatten()
        fun arrays(items: Array<Array<Int>>): List<Int> = items.flatten()
        fun lexical(items: Sequence<Sequence<String?>>): List<Int> {
            fun Sequence<Sequence<String?>>.flatten(): List<Int> = listOf(100)
            return items.flatten()
        }
        """, includeStdlib: true, allowDefaultStdlibLibrary: false)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let calls = memberCallExprIDs(named: "flatten", in: ast, path: ctx.inputPath(), ctx: ctx, interner: ctx.interner)
        let expectedOwners = [
            "kotlin.collections", "kotlin.collections", "kotlin.sequences",
            "kotlin.sequences", "kotlin.sequences", "kotlin.collections",
        ]
        #expect(calls.count == expectedOwners.count + 1)
        for (id, expectedOwner) in zip(calls, expectedOwners) {
            let target = try #require(sema.bindings.callBinding(for: id)?.chosenCallee)
            let symbol = try #require(sema.symbols.symbol(target))
            #expect(sema.symbols.isSourceBackedSymbol(target))
            #expect(sema.symbols.externalLinkName(for: target) == nil)
            #expect(symbol.fqName.dropLast().map(ctx.interner.resolve).joined(separator: ".") == expectedOwner)
        }
        let nullableString = sema.types.makeNullable(sema.types.stringType)
        for id in calls.dropFirst().prefix(4) {
            let binding = try #require(sema.bindings.callBinding(for: id))
            #expect(binding.substitutedTypeArguments == [nullableString])
        }
        let lexicalTarget = try #require(calls.last.flatMap { sema.bindings.callBinding(for: $0)?.chosenCallee })
        #expect(sema.symbols.symbol(lexicalTarget)?.flags.contains(.localFunction) == true)
    }

    @Test
    func incompatibleReceiverAndAmbiguousNestedReceiverAreNotAccepted() throws {
        _ = try semaContext(from: """
        class Both : Iterable<Int>, Sequence<Int> {
            override fun iterator(): Iterator<Int> = listOf(1).iterator()
        }
        fun scalar(items: Sequence<Int>) = items.flatten()
        fun nullable(items: Sequence<Sequence<Int>?>) = items.flatten()
        fun ambiguous(items: Sequence<Both>) = items.flatten()
        fun extraArgument(items: Sequence<Sequence<Int>>) = items.flatten(1)
        """, expecting: [
            .anySeverity("KSWIFTK-SEMA-0002", atLeast: true),
            .anySeverity("KSWIFTK-SEMA-0003", atLeast: true),
        ], includeStdlib: true, allowDefaultStdlibLibrary: false)
    }
}
