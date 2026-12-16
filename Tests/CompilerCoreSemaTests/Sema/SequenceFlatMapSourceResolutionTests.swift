@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct SequenceFlatMapSourceResolutionTests {
    @Test
    func selectsSourceOverloadsFromReceiverAndCallbackTypes() throws {
        let ctx = try semaContext(from: """
        class Fixed<T> : Sequence<String?> {
            override fun iterator(): Iterator<String?> = listOf(null, "abc").iterator()
        }
        class Both : Sequence<String?>, Iterable<String?> {
            override fun iterator(): Iterator<String?> = listOf(null, "both").iterator()
        }
        fun convert(value: Int): Sequence<String?> = sequenceOf(null, value.toString())
        fun inherited(input: Fixed<Boolean>): Sequence<Int> = input.flatMap { listOf(it?.length ?: -1) }
        fun iterable(input: Sequence<Int>): Sequence<String?> = input.flatMap { listOf(null, it.toString()) }
        fun sequence(input: Sequence<Int>): Sequence<String?> = input.flatMap { sequenceOf(null, it.toString()) }
        fun reference(input: Sequence<Int>): Sequence<String?> = input.flatMap(::convert)
        fun tied(input: Sequence<Int>): Sequence<String?> = input.flatMap { Both() }
        fun local(input: Sequence<Int>): List<Int> {
            fun Sequence<Int>.flatMap(block: (Int) -> List<Int>): List<Int> = block(100)
            return input.flatMap { listOf(it + 1) }
        }
        """, includeStdlib: true, allowDefaultStdlibLibrary: false)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let calls = memberCallExprIDs(named: "flatMap", in: ast, path: ctx.inputPath(), ctx: ctx, interner: ctx.interner)
        let expectedReturnClasses = ["Iterable", "Iterable", "Sequence", "Sequence", "Sequence"]
        #expect(calls.count == expectedReturnClasses.count + 1)
        for (id, expectedReturn) in zip(calls, expectedReturnClasses) {
            let binding = try #require(sema.bindings.callBinding(for: id))
            let target = binding.chosenCallee
            let symbol = try #require(sema.symbols.symbol(target))
            #expect(sema.symbols.isSourceBackedSymbol(target))
            #expect(symbol.fqName.map(ctx.interner.resolve) == ["kotlin", "sequences", "flatMap"])
            #expect(sema.symbols.externalLinkName(for: target) == nil)
            let signature = try #require(sema.symbols.functionSignature(for: target))
            let callbackType = try #require(signature.parameterTypes.first)
            guard case let .functionType(callback) = sema.types.kind(of: callbackType),
                  case let .classType(callbackReturn) = sema.types.kind(of: callback.returnType)
            else {
                Issue.record("Expected a callback with a nominal return")
                continue
            }
            let returnSymbol = try #require(sema.symbols.symbol(callbackReturn.classSymbol))
            #expect(ctx.interner.resolve(returnSymbol.name) == expectedReturn)
            if case let .memberCall(_, _, _, args, _) = ast.arena.expr(id),
               let argument = args.first
            {
                #expect(!sema.bindings.isCollectionHOFLambdaExpr(argument.expr))
            }
        }
        let target = try #require(calls.last.flatMap { sema.bindings.callBinding(for: $0)?.chosenCallee })
        #expect(sema.symbols.symbol(target)?.flags.contains(.localFunction) == true)
    }
}
