@testable import CompilerCore
@testable import CompilerTestSupport
import TestStdlibCache
import Testing
import Foundation

@Suite(.serialized)
struct TextSliceOverloadTests {
    @Test
    func artifactSlicingPreservesRangeAndIndexOverloadBindings() throws {
        let source = """
        package golden.sema

        fun charSequenceSubSequenceRange(source: CharSequence): CharSequence =
            source.subSequence(1..3)

        fun charSequenceSubSequenceEmpty(source: CharSequence): CharSequence =
            source.subSequence(2 until 2)

        fun charSequenceSubstringDefault(source: CharSequence): String =
            source.substring(1)

        fun charSequenceSubstringBounded(source: CharSequence): String =
            source.substring(startIndex = 1, endIndex = 3)

        fun charSequenceSubstringRange(source: CharSequence): String =
            source.substring(1..3)

        fun charSequenceSubstringNamedRange(source: CharSequence): String =
            source.substring(range = 1..3)

        fun stringSubstringRange(source: String): String =
            source.substring(1..3)

        fun charSequenceSliceRange(source: CharSequence): CharSequence =
            source.slice(1..3)

        fun charSequenceSliceIterable(
            source: CharSequence,
            indices: Iterable<Int>
        ): CharSequence = source.slice(indices)

        class RegionSequence(private val value: String) : CharSequence {
            override val length: Int get() = value.length
            override fun get(index: Int): Char = value[index]
            override fun subSequence(startIndex: Int, endIndex: Int): CharSequence = value.substring(startIndex, endIndex)
        }

        fun regionMatchesDirect(source: CharSequence, other: CharSequence): Boolean =
            source.regionMatches(0, other, 2, 2)

        fun regionMatchesDefault(source: CharSequence, other: CharSequence): Boolean =
            source.regionMatches(0, other, 0, 2)

        fun regionMatchesNamed(source: CharSequence, other: CharSequence): Boolean =
            source.regionMatches(
                thisOffset = 1,
                other = other,
                otherOffset = 1,
                length = 2,
                ignoreCase = true
            )

        fun regionMatchesString(): Boolean {
            val source: CharSequence = "A😀BC"
            val other: CharSequence = "a😀bc"
            return source.regionMatches(0, other, 0, 5, true)
        }

        fun regionMatchesBuilder(): Boolean {
            val source: CharSequence = StringBuilder("Ab")
            return source.regionMatches(0, "aB", 0, 2, true)
        }

        fun regionMatchesCustom(): Boolean {
            val source: CharSequence = RegionSequence("Ab")
            val other: CharSequence = RegionSequence("aB")
            return source.regionMatches(0, other, 0, 2, true)
        }

        fun regionMatchesEmpty(source: CharSequence): Boolean =
            source.regionMatches(source.length, source, source.length, 0)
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
        let range = try nominal("kotlin.ranges.IntRange")
        let string = sema.types.stringType
        let int = sema.types.intType
        let indices = try nominal("kotlin.collections.Iterable", args: [.invariant(int)])

        func verify(_ call: ExprID, _ fqName: [String], _ receiver: TypeID, _ result: TypeID,
                    _ params: [TypeID], _ labels: [String], defaults: [Bool]? = nil) throws {
            let target = try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
            let declaration = try #require(sema.symbols.symbol(target))
            let signature = try #require(sema.symbols.functionSignature(for: target))
            #expect(declaration.fqName.map(ctx.interner.resolve) == fqName)
            #expect(signature.receiverType == receiver)
            #expect(signature.returnType == result)
            #expect(sema.bindings.exprType(for: call) == result)
            #expect(signature.parameterTypes == params)
            #expect(signature.valueParameterHasDefaultValues == defaults ?? Array(repeating: false, count: params.count))
            #expect(signature.valueParameterSymbols.compactMap { parameter in
                sema.symbols.symbol(parameter).map { ctx.interner.resolve($0.name) }
            } == labels)
        }
        func calls(_ name: String, count: Int) throws -> [ExprID] {
            let found = memberCallExprIDs(named: name, in: ast, interner: ctx.interner)
                .filter { isUserSourceExpr($0, in: ctx) }
            try #require(found.count == count)
            return found
        }

        for call in try calls("regionMatches", count: 7) {
            try verify(call, ["kotlin", "text", "regionMatches"], sequence, sema.types.booleanType,
                       [int, sequence, int, int, sema.types.booleanType],
                       ["thisOffset", "other", "otherOffset", "length", "ignoreCase"],
                       defaults: [false, false, false, false, true])
        }
        for call in try calls("subSequence", count: 2) {
            try verify(call, ["kotlin", "text", "subSequence"], sequence, sequence, [range], ["range"])
        }
        for (index, call) in try calls("substring", count: 6).enumerated() {
            let bounded = index < 2 || index == 5
            try verify(call, ["kotlin", "text", "substring"], index == 5 ? string : sequence, string,
                       bounded ? [int, int] : [range], bounded ? ["startIndex", "endIndex"] : ["range"],
                       defaults: index < 2 ? [false, true] : nil)
        }
        for (index, call) in try calls("length", count: 3).enumerated() {
            if index == 0 {
                try verify(call, ["kotlin", "length", "$get"], string, int, [], [])
            } else {
                let target = try #require(sema.bindings.identifierSymbol(for: call))
                let declaration = try #require(sema.symbols.symbol(target))
                #expect(declaration.kind == .property)
                #expect(declaration.fqName.map(ctx.interner.resolve) == ["kotlin", "CharSequence", "length"])
                #expect(sema.bindings.exprType(for: call) == int)
            }
        }
        for (call, input) in zip(try calls("slice", count: 2), [range, indices]) {
            try verify(call, ["kotlin", "text", "slice"], sequence, sequence, [input], ["indices"])
        }
        for call in try calls("until", count: 1) {
            try verify(call, ["kotlin", "ranges", "until"], int, range, [int], ["to"])
        }
        let rangeOperators = ast.arena.exprs.indices.compactMap { index -> ExprID? in
            let id = ExprID(rawValue: Int32(index))
            guard isUserSourceExpr(id, in: ctx), case .binary(.rangeTo, _, _, _) = ast.arena.expr(id)
            else { return nil }
            return id
        }
        try #require(rangeOperators.count == 5)
        for call in rangeOperators {
            try verify(call, ["kotlin", "ranges", "rangeTo"], int, range, [int], ["to"])
        }
    }
}

@Suite
struct StringSubstringOverloadTests {
    @Test(arguments: [false, true])
    func structuralStringUsesOrdinaryNumericOverloads(lexical: Bool) throws {
        let context = makeSubstringContext(
            source: lexical
                ? """
                package custom
                fun String.substring(startIndex: Int): String = "local"
                fun oneIndex(input: String): String = input.substring(1)
                fun twoIndices(input: String): String = input.substring(startIndex = 1, endIndex = 2)
                fun nullable(input: String?): String? = input?.substring(1)
                """
                : """
                fun oneIndex(input: String): String = input.substring(1)
                fun twoIndices(input: String): String = input.substring(startIndex = 1, endIndex = 2)
                fun nullable(input: String?): String? = input?.substring(1)
                """,
            includeSourceDeclarations: true
        )
        try runToLowering(context)
        try #require(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
        let sema = try #require(context.sema)
        let kir = try #require(context.kir)
        for (caller, arity) in [("oneIndex", 1), ("twoIndices", 2), ("nullable", 1)] {
            let function = try #require(kir.arena.declarations.compactMap { declaration -> KIRFunction? in
                guard case let .function(function) = declaration,
                      function.name == context.interner.intern(caller) else { return nil }
                return function
            }.first)
            let resolved = function.body.compactMap { instruction -> SymbolID? in
                guard case let .call(symbol?, _, operands, _, _, _, _, _) = instruction,
                      operands.count == arity + 1,
                      sema.symbols.symbol(symbol)?.name == context.interner.intern("substring") else {
                    return nil
                }
                return symbol
            }
            let callee = try #require(resolved.count == 1 ? resolved.first : nil)
            let expected = lexical && arity == 1
                ? ["custom", "substring"] : ["kotlin", "text", "substring"]
            #expect(sema.symbols.symbol(callee)?.fqName == expected.map(context.interner.intern))
            #expect(sema.symbols.functionSignature(for: callee)?.parameterTypes == Array(repeating: sema.types.intType, count: arity))
        }
    }

    @Test(arguments: [false, true])
    func unsupportedSubstringRetainsOrdinaryDiagnostics(bundledSource: Bool) throws {
        let context = makeSubstringContext(
            source: bundledSource
                ? "fun invalid(input: String): String = input.substring(\"not an index\")"
                : "fun absent(input: String): String = input.substring(1)",
            includeSourceDeclarations: bundledSource
        )
        try runFrontendSyntaxPhases(context)
        try SemaPhase().run(context)
        let expectedCode = bundledSource ? "KSWIFTK-SEMA-0473" : "KSWIFTK-SEMA-0024"
        #expect(context.diagnostics.diagnostics.contains { $0.code == expectedCode })
    }

    private func makeSubstringContext(source: String, includeSourceDeclarations: Bool) -> CompilationContext {
        let path = "substring-user.kt"
        let manager = SourceManager()
        _ = manager.addFile(path: path, contents: Data(source.utf8))
        if includeSourceDeclarations {
            // Keep the bundled numeric overload shapes, without pulling in their implementation dependencies.
            _ = manager.addFile(path: "__bundled_kotlin/text/StringSubstringSlice.kt", contents: Data("""
            package kotlin.text

            public fun String.substring(startIndex: Int): String = "one"
            public fun String.substring(startIndex: Int, endIndex: Int): String = "two"
            """.utf8), origin: .bundledStdlib)
        }
        return CompilationContext(
            options: CompilerOptions(moduleName: "StringSubstringOverloadTests", inputs: [path],
                outputPath: "unused.kir", emit: .kirDump, target: .hostDefault(),
                includeStdlib: false, allowDefaultStdlibLibrary: false),
            sourceManager: manager, diagnostics: DiagnosticEngine(), interner: StringInterner()
        )
    }
}
