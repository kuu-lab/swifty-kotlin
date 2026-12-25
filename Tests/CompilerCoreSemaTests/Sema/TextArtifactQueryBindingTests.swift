@testable import CompilerCore
@testable import CompilerTestSupport
import TestStdlibCache
import Testing

@Suite(.serialized)
struct TextRemovalAndMatchBindingTests {
    @Test
    func artifactTextRemovalAndRegexMatchingKeepDeclaredOverloads() throws {
        let source = """
        package golden.sema

        fun removePrefix(source: CharSequence): CharSequence = source.removePrefix("A")

        fun removeSuffix(source: CharSequence): CharSequence = source.removeSuffix("C")

        fun removeSurroundingDelimiter(source: CharSequence): CharSequence =
            source.removeSurrounding("A")

        fun removeSurroundingPair(source: CharSequence): CharSequence =
            source.removeSurrounding("A", "C")

        fun removeRangeIndices(source: CharSequence): CharSequence = source.removeRange(1, 3)

        fun removeRangeIntRange(source: CharSequence): CharSequence = source.removeRange(1..2)

        fun removeRangeStringAsCharSequence(): CharSequence {
            val source: CharSequence = "A😀BC"
            return source.removeRange(1, 3)
        }

        fun removeRangeStringBuilderAsCharSequence(): CharSequence {
            val source: CharSequence = StringBuilder("A😀BC")
            return source.removeRange(1..2)
        }

        fun removeRangeEmpty(source: CharSequence): CharSequence = source.removeRange(2, 2)

        fun charSequenceMatches(value: CharSequence, regex: Regex): Boolean =
            value.matches(regex)

        fun charSequenceMatchesInfix(value: CharSequence, regex: Regex): Boolean =
            value matches regex

        fun charSequenceMatchesNamed(value: CharSequence): Boolean =
            value.matches(regex = Regex("^alpha$"))

        fun stringMatches(value: String, regex: Regex): Boolean =
            value.matches(regex)

        fun stringBuilderMatches(value: StringBuilder, regex: Regex): Boolean =
            value matches regex
        """
        TestStdlibCache.shared.prepare()
        let artifact = try #require(CompilerOptions.defaultStdlibLibraryPath)
        let ctx = try semaContext(from: source, includeStdlib: true, stdlibLibraryPath: artifact)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        func nominal(_ name: String) throws -> TypeID {
            let decl = try #require(ctx.symbol(name))
            return sema.types.make(.classType(ClassType(classSymbol: decl, args: [], nullability: .nonNull)))
        }
        let sequence = try nominal("kotlin.CharSequence")
        let range = try nominal("kotlin.ranges.IntRange")
        let regex = try nominal("kotlin.text.Regex")
        let string = sema.types.stringType
        let int = sema.types.intType
        let bool = sema.types.booleanType

        func verify(_ call: ExprID, _ fqName: [String], _ receiver: TypeID, _ result: TypeID,
                    _ params: [TypeID], _ labels: [String]) throws {
            let target = try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
            let declaration = try #require(sema.symbols.symbol(target))
            let signature = try #require(sema.symbols.functionSignature(for: target))
            #expect(declaration.fqName.map(ctx.interner.resolve) == fqName)
            #expect(signature.receiverType == receiver)
            #expect(sema.bindings.exprType(for: call) == result)
            #expect(signature.returnType == result)
            #expect(signature.parameterTypes == params)
            #expect(!signature.valueParameterHasDefaultValues.contains(true))
            #expect(signature.valueParameterSymbols.compactMap { parameter in
                sema.symbols.symbol(parameter).map { ctx.interner.resolve($0.name) }
            } == labels)
        }
        let bounds = (params: [int, int], labels: ["startIndex", "endIndex"])
        let withRange = (params: [range], labels: ["range"])
        for (name, shapes) in [
            ("removePrefix", [([sequence], ["prefix"])]),
            ("removeSuffix", [([sequence], ["suffix"])]),
            ("removeSurrounding", [([sequence], ["delimiter"]), ([sequence, sequence], ["prefix", "suffix"])]),
            ("removeRange", [bounds, withRange, bounds, withRange, bounds]),
        ] {
            let calls = memberCallExprIDs(named: name, in: ast, interner: ctx.interner)
                .filter { isUserSourceExpr($0, in: ctx) }
            try #require(calls.count == shapes.count)
            for (call, shape) in zip(calls, shapes) {
                try verify(call, ["kotlin", "text", name], sequence, sequence, shape.0, shape.1)
            }
        }
        let matches = memberCallExprIDs(named: "matches", in: ast, interner: ctx.interner)
            .filter { isUserSourceExpr($0, in: ctx) }
        try #require(matches.count == 5)
        for (call, receiver) in zip(matches, [sequence, sequence, sequence, string, sequence]) {
            try verify(call, ["kotlin", "text", "matches"], receiver, bool, [regex], ["regex"])
        }

        let rangeCalls = ast.arena.exprs.indices.compactMap { index -> ExprID? in
            let id = ExprID(rawValue: Int32(index))
            guard isUserSourceExpr(id, in: ctx), case .binary(.rangeTo, _, _, _) = ast.arena.expr(id)
            else { return nil }
            return id
        }
        try #require(rangeCalls.count == 2)
        for call in rangeCalls { try verify(call, ["kotlin", "ranges", "rangeTo"], int, range, [int], ["to"]) }
        let regexConstructor = try #require(firstExprID(in: ast) { id, expr in
            guard isUserSourceExpr(id, in: ctx), case let .call(callee, _, _, _) = expr,
                  case let .nameRef(name, _) = ast.arena.expr(callee) else { return false }
            return ctx.interner.resolve(name) == "Regex"
        })
        try verify(regexConstructor, ["kotlin", "text", "Regex", "<init>"], regex, regex, [string], ["pattern"])
    }
}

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

@Suite(.serialized)
struct CharSequenceQueryBindingTests {
    @Test
    func queriesBindToArtifactExtensionsWithExactSignatures() throws {
        let source = #"""
        package golden.sema

        fun charSequenceAny(cs: CharSequence): Boolean = cs.any()

        fun stringAny(): Boolean = "x".any()

        fun emptyAny(): Boolean = "".any()

        fun charSequenceCount(source: CharSequence): Int = source.count()

        fun stringCount(): Int = "A😀".count()

        fun stringBuilderCount(): Int = StringBuilder("A😀").count()

        fun emptyCount(): Int = "".count()

        class CountingCharSequence(private val value: String) : CharSequence {
            var lengthReads: Int = 0

            override val length: Int
                get() {
                    lengthReads++
                    return value.length
                }

            override operator fun get(index: Int): Char = value[index]

            override fun subSequence(startIndex: Int, endIndex: Int): CharSequence =
                value.substring(startIndex, endIndex)
        }

        fun customCount(source: CountingCharSequence): Int = source.count()

        fun charSequenceHasSurrogatePairAt(cs: CharSequence, index: Int): Boolean =
            cs.hasSurrogatePairAt(index)

        fun stringHasSurrogatePairAt(): Boolean = "\uD83D\uDE00".hasSurrogatePairAt(0)

        fun emptyHasSurrogatePairAt(): Boolean = "".hasSurrogatePairAt(0)

        fun charSequenceIndices(value: CharSequence): IntRange = value.indices

        fun stringIndices(): IntRange = "abc".indices

        fun emptyStringIndices(): IntRange = "".indices

        """#
        TestStdlibCache.shared.prepare()
        let artifact = try #require(CompilerOptions.defaultStdlibLibraryPath)
        let ctx = try semaContext(from: source, includeStdlib: true, stdlibLibraryPath: artifact)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let charSequence = try #require(ctx.symbol("kotlin.CharSequence"))
        let intRange = try #require(ctx.symbol("kotlin.ranges.IntRange"))
        let intRangeType = sema.types.make(.classType(ClassType(classSymbol: intRange, args: [], nullability: .nonNull)))

        for (name, arity, count, expectedType) in [
            ("any", 0, 3, sema.types.booleanType),
            ("count", 0, 5, sema.types.intType),
            ("indices", 0, 3, intRangeType),
            ("hasSurrogatePairAt", 1, 3, sema.types.booleanType),
        ] {
            let calls = memberCallExprIDs(named: name, in: ast, interner: ctx.interner).filter { id in
                guard isUserSourceExpr(id, in: ctx),
                      case let .memberCall(_, _, _, args, _) = ast.arena.expr(id)
                else { return false }
                return args.count == arity
            }
            try #require(calls.count == count, "Unexpected call count for \(name)/\(arity)")
            for call in calls {
                let target = try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
                let declaration = try #require(sema.symbols.symbol(target))
                let signature = try #require(sema.symbols.functionSignature(for: target))
                let fqName = ["kotlin", "text", name] + (name == "indices" ? ["$get"] : [])
                #expect(declaration.fqName.map(ctx.interner.resolve) == fqName)
                let receiver = try #require(signature.receiverType)
                guard case let .classType(owner) = sema.types.kind(of: receiver) else {
                    Issue.record("Expected a CharSequence receiver for \(name)")
                    continue
                }
                #expect(owner.classSymbol == charSequence)
                #expect(sema.bindings.exprType(for: call) == expectedType)
                #expect(signature.returnType == expectedType)
                #expect(signature.parameterTypes.count == arity)
                if name == "hasSurrogatePairAt" {
                    #expect(signature.parameterTypes == [sema.types.intType])
                    let parameter = try #require(signature.valueParameterSymbols.first)
                    #expect(sema.symbols.symbol(parameter).map { ctx.interner.resolve($0.name) } == "index")
                }
            }
        }
    }
}
