@testable import CompilerCore
@testable import CompilerTestSupport
import TestStdlibCache
import Testing

@Suite(.serialized)
struct TextViewAndElementBindingTests {
    @Test
    func artifactTextViewsAndElementQueriesResolveExactOverloads() throws {
        let source = """
        package golden.sema

        import kotlin.random.Random

        fun charSequenceRepeat(source: CharSequence, count: Int): String = source.repeat(count)

        fun charSequenceRepeatBuilder(source: StringBuilder): String = source.repeat(2)

        fun charSequenceRepeatEmpty(source: CharSequence): String = source.repeat(0)

        fun stringRepeat(): String = "x".repeat(2)

        fun charSequenceReversed(source: CharSequence): CharSequence = source.reversed()

        fun charSequenceReversedBuilder(source: StringBuilder): CharSequence = source.reversed()

        fun stringReversed(): String = "abc".reversed()

        fun charSequenceAsIterable(value: CharSequence): Iterable<Char> = value.asIterable()

        fun charSequenceAsSequence(value: CharSequence): Sequence<Char> = value.asSequence()

        fun randomOnCharSequence(value: CharSequence): Char = value.random()

        fun randomOnCharSequenceSeeded(value: CharSequence, random: Random): Char = value.random(random)

        fun randomOrNullOnCharSequence(value: CharSequence): Char? = value.randomOrNull()

        fun randomOrNullOnCharSequenceSeeded(value: CharSequence, random: Random): Char? = value.randomOrNull(random)

        fun randomOnString(): Char = "abc".random()

        fun randomOnStringSeeded(random: Random): Char = "abc".random(random)

        fun randomOrNullOnString(): Char? = "abc".randomOrNull()

        fun randomOrNullOnStringSeeded(random: Random): Char? = "abc".randomOrNull(random)

        """
        TestStdlibCache.shared.prepare()
        let artifact = try #require(CompilerOptions.defaultStdlibLibraryPath)
        let ctx = try semaContext(from: source, includeStdlib: true, stdlibLibraryPath: artifact)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        func nominal(_ name: String, args: [TypeArg] = []) throws -> TypeID {
            let decl = try #require(ctx.symbol(name))
            return sema.types.make(.classType(ClassType(classSymbol: decl, args: args, nullability: .nonNull)))
        }
        let sequence = try nominal("kotlin.CharSequence")
        let random = try nominal("kotlin.random.Random")
        let string = sema.types.stringType
        let int = sema.types.intType
        let char = sema.types.charType
        let charOrNull = sema.types.makeNullable(char)
        let iterable = try nominal("kotlin.collections.Iterable", args: [.invariant(char)])
        let lazy = try nominal("kotlin.sequences.Sequence", args: [.invariant(char)])
        typealias Shape = (receiver: TypeID, result: TypeID, parameters: [TypeID], labels: [String])
        func verify(_ name: String, _ shapes: [Shape]) throws {
            let calls = memberCallExprIDs(named: name, in: ast, interner: ctx.interner)
                .filter { isUserSourceExpr($0, in: ctx) }
            try #require(calls.count == shapes.count)
            for (call, expected) in zip(calls, shapes) {
                let target = try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
                let declaration = try #require(sema.symbols.symbol(target))
                let signature = try #require(sema.symbols.functionSignature(for: target))
                #expect(declaration.fqName.map(ctx.interner.resolve) == ["kotlin", "text", name])
                #expect(signature.receiverType == expected.receiver)
                #expect(signature.returnType == expected.result)
                #expect(sema.bindings.exprType(for: call) == expected.result)
                #expect(signature.parameterTypes == expected.parameters)
                #expect(signature.valueParameterSymbols.compactMap { parameter in
                    sema.symbols.symbol(parameter).map { ctx.interner.resolve($0.name) }
                } == expected.labels)

            }
        }
        try verify("repeat", Array(repeating: (sequence, string, [int], ["n"]), count: 3)
                   + [(string, string, [int], ["count"])])
        try verify("reversed", [(sequence, sequence, [], []), (sequence, sequence, [], []), (string, string, [], [])])
        try verify("asIterable", [(sequence, iterable, [], [])])
        try verify("asSequence", [(sequence, lazy, [], [])])
        for (name, result) in [("random", char), ("randomOrNull", charOrNull)] {
            let calls: [Shape] = [(sequence, result, [], []), (sequence, result, [random], ["random"])]
            try verify(name, calls + calls)
        }

    }
}
