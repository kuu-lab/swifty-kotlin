@testable import CompilerCore
@testable import CompilerTestSupport
import TestStdlibCache
import Testing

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
