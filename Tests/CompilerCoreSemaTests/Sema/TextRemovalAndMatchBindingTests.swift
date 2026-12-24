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
