#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct FoldOrdinaryResolutionTests {
    @Test
    func collectionFoldUsesDeclaredReceiverAndAccumulator() throws {
        let ctx = try semaContext(from: ["""
        class Fixed<U> : Iterable<String?> {
            override fun iterator(): Iterator<String?> = listOf(null, "xy").iterator()
        }
        fun nullable(items: List<Int>): Int? =
            items.fold(null) { acc, value -> (acc ?: 0) + value }
        fun set(items: Set<Int>): Int? =
            items.fold(null) { acc, value -> (acc ?: 0) + value }
        fun sequence(items: Sequence<Int>): Int? =
            items.fold(null) { acc, value -> (acc ?: 0) + value }
        fun inherited(items: Fixed<Boolean>): Int? =
            items.fold(null) { acc, value -> (acc ?: 0) + (value?.length ?: 0) }
        fun named(items: List<Int>): Int =
            items.fold(operation = { acc, value -> acc + value }, initial = 10)
        fun lexical(items: List<Int>): Int {
            fun List<Int>.fold(seed: Int, op: (Int, Int) -> Int): Int = op(seed, 100)
            return items.fold(10) { acc, value -> acc + value }
        }
        fun nonLocal(items: List<Int>): Int {
            items.fold(10) { acc, value -> if (value == 2) return acc; acc + value }
            return -1
        }
        """], includeStdlib: true, allowDefaultStdlibLibrary: false)
        #expect(ctx.errorDiagnostics.isEmpty, "\(ctx.errorDiagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let paths = Set(ctx.options.inputs)
        let nullableInt = sema.types.makeNullable(sema.types.intType)
        var sourceBindings = 0
        var lexicalBindings = 0
        var nullableBindings = 0
        for index in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(index))
            guard case let .memberCall(_, name, _, _, _) = ast.arena.expr(id),
                  ctx.interner.resolve(name) == "fold",
                  let range = ast.arena.exprRange(id),
                  paths.contains(ctx.sourceManager.path(of: range.start.file))
            else { continue }
            let binding = try #require(sema.bindings.callBinding(for: id))
            let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
            #expect(sema.symbols.externalLinkName(for: symbol.id) == nil)
            if symbol.flags.contains(.localFunction) {
                lexicalBindings += 1
            } else {
                #expect(sema.symbols.isSourceBackedSymbol(symbol.id))
                sourceBindings += 1
                if sema.bindings.exprType(for: id) == nullableInt {
                    nullableBindings += 1
                    #expect(binding.substitutedTypeArguments.last == nullableInt)
                }
            }
        }
        #expect(sourceBindings == 6)
        #expect(lexicalBindings == 1)
        #expect(nullableBindings == 4)
    }
}
#endif
