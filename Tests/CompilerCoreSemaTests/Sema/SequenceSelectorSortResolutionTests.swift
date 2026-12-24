@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct SequenceSelectorSortResolutionTests {
    @Test
    func resolvesNullableCrossinlineSelectorDeclarationsAndLexicalOverloads() throws {
        let ctx = try semaContext(from: """
        class Row(val key: Int?)
        fun key(row: Row): Int? = row.key
        fun ascending(values: Sequence<Row>) = values.sortedBy { it.key }
        fun descending(values: Sequence<Row>) = values.sortedByDescending(::key)
        fun named(values: Sequence<Row>, selector: (Row) -> Int?) = values.sortedBy(selector = selector)
        fun local(): String {
            fun Sequence<Int>.sortedBy(label: String): String = label
            return sequenceOf(1).sortedBy(label = "local")
        }
        """, includeStdlib: true)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        var bundledCalls = 0
        var userCalls = 0
        for name in ["sortedBy", "sortedByDescending"] {
            let ids = memberCallExprIDs(named: name, in: ast, path: ctx.inputPath(), ctx: ctx, interner: ctx.interner)
            #expect(ids.count == (name == "sortedBy" ? 3 : 1))
            for id in ids {
                let binding = try #require(sema.bindings.callBinding(for: id))
                let callee = binding.chosenCallee
                let symbol = try #require(sema.symbols.symbol(callee))
                let candidateFile = sema.symbols.sourceFileID(for: callee) ?? symbol.declSite?.start.file
                let file = try #require(candidateFile)
                #expect(sema.symbols.isSourceBackedSymbol(callee))
                #expect(!sema.symbols.isSyntheticStubSymbol(callee))
                if ctx.sourceManager.origin(of: file) == .user {
                    userCalls += 1
                    #expect(sema.bindings.exprType(for: id) == sema.types.stringType)
                } else {
                    bundledCalls += 1
                    #expect(symbol.fqName.map(ctx.interner.resolve) == ["kotlin", "sequences", name])
                    #expect(symbol.flags.contains(.inlineFunction))
                    let signature = try #require(sema.symbols.functionSignature(for: callee))
                    #expect(signature.valueParameterAllowsNonLocalReturn == [false])
                    let parameter = try #require(signature.parameterTypes.first)
                    guard case let .functionType(selector) = sema.types.kind(of: parameter) else {
                        Issue.record("Expected a selector function parameter")
                        continue
                    }
                    #expect(sema.types.nullability(of: selector.returnType) == .nullable)
                }
            }
        }
        #expect(bundledCalls == 3)
        #expect(userCalls == 1)
    }

    @Test
    func rejectsInvalidKeysLabelsAndNonlocalReturns() throws {
        let ctx = try semaContext(from: """
        class NotComparable
        fun badKey(values: Sequence<Int>) = values.sortedBy { NotComparable() }
        fun badDescendingKey(values: Sequence<Int>) = values.sortedByDescending { NotComparable() }
        fun badLabel(values: Sequence<Int>) = values.sortedBy(wrong = { value: Int -> value })
        fun badReturn(values: Sequence<Int>): Int { values.sortedBy { return 7 }; return 0 }
        """, expecting: [
            .anySeverity("KSWIFTK-SEMA-BOUND", atLeast: true),
            .anySeverity("KSWIFTK-SEMA-0002", atLeast: true),
            .anySeverity("KSWIFTK-SEMA-0042", atLeast: true),
        ], includeStdlib: true)
        #expect(ctx.errorDiagnostics.filter { $0.code == "KSWIFTK-SEMA-BOUND" }.count == 2)
        #expect(ctx.errorDiagnostics.filter { $0.code == "KSWIFTK-SEMA-0002" }.count == 1)
        #expect(ctx.errorDiagnostics.filter { $0.code == "KSWIFTK-SEMA-0042" }.count == 1)
    }
}
