@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct SequenceComparatorSortResolutionTests {
    @Test
    func declaredComparatorSortInfersNestedSamAndUsesLexicalOverloads() throws {
        let ctx = try semaContext(from: """
        fun normal(values: Sequence<Int>): Sequence<Int> =
            values.sortedWith(Comparator { a, b -> a.compareTo(b) })
        fun named(values: Sequence<String>): Sequence<String> =
            values.sortedWith(comparator = Comparator { a, b -> b.length.compareTo(a.length) })
        fun typed(values: Sequence<Int>, cmp: Comparator<Int>): Sequence<Int> = values.sortedWith(cmp)
        fun local(): String {
            fun Sequence<Int>.sortedWith(label: String): String = label
            return sequenceOf(1, 2).sortedWith(label = "local")
        }
        """, includeStdlib: true)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let ids = memberCallExprIDs(named: "sortedWith", in: ast, path: ctx.inputPath(), ctx: ctx, interner: ctx.interner)
        #expect(ids.count == 4)
        var bundledCalls = 0
        var userCalls = 0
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
                #expect(symbol.fqName.map(ctx.interner.resolve) == ["kotlin", "sequences", "sortedWith"])
            }
        }
        #expect(bundledCalls == 3)
        #expect(userCalls == 1)
    }

    @Test
    func rejectsInvalidComparatorBodyTypeAndArgumentLabelDuringSema() throws {
        let ctx = try semaContext(from: """
        fun badBody() = sequenceOf(1).sortedWith(Comparator { a, b -> a.notThere() })
        fun badType() = sequenceOf(1).sortedWith(Comparator<String> { a, b -> a.compareTo(b) })
        fun badLabel() = sequenceOf(1).sortedWith(wrong = Comparator<Int> { a, b -> a.compareTo(b) })
        """, expecting: [
            .anySeverity("KSWIFTK-SEMA-0473", atLeast: true),
            .anySeverity("KSWIFTK-TYPE-0001", atLeast: true),
            .anySeverity("KSWIFTK-SEMA-0002", atLeast: true),
        ], includeStdlib: true)
        #expect(ctx.errorDiagnostics.contains { $0.code == "KSWIFTK-SEMA-0473" })
        #expect(ctx.errorDiagnostics.contains { $0.code == "KSWIFTK-TYPE-0001" })
        #expect(ctx.errorDiagnostics.contains { $0.code == "KSWIFTK-SEMA-0002" })
    }
}
