@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct SequenceComparatorSortResolutionTests {
    @Test
    func retainedSequenceComparatorAndOwnArraySortRemainSeparate() throws {
        let ctx = try semaContext(from: """
            package kotlin
            fun interface Comparator<T> { fun compare(a: T, b: T): Int }
            fun typed(xs: Sequence<Int>, cmp: Comparator<Int>): Sequence<Int> = xs.sortedWith(cmp)
            fun contextual(xs: Sequence<Int>): Sequence<Int> = xs.sortedWith { a: Int, b: Int -> a - b }
            fun List<String>.sortedArrayWith(order: (String, String) -> Int): String = "local"
            fun lexical(xs: List<String>): String = xs.sortedArrayWith { a, b -> a.length - b.length }
            fun Array<Int>.sortedArrayWith(order: Int): String = "array"
            fun arrayOwn(xs: Array<Int>): String = xs.sortedArrayWith(1)
            """, includeStdlib: false)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let sortCalls = memberCallExprIDs(named: "sortedWith", in: ast, path: ctx.inputPath(), ctx: ctx, interner: ctx.interner)
        #expect(sortCalls.count == 2)
        for id in sortCalls {
            let result = try #require(sema.bindings.exprType(for: id))
            guard case let .classType(type) = sema.types.kind(of: result) else {
                Issue.record("Expected Sequence result")
                continue
            }
            #expect(sema.symbols.symbol(type.classSymbol)?.fqName.map(ctx.interner.resolve) == ["kotlin", "sequences", "Sequence"])
            #expect(type.args.first?.projectionComponents.type == sema.types.intType)
        }
        let arrayCalls = memberCallExprIDs(named: "sortedArrayWith", in: ast, path: ctx.inputPath(), ctx: ctx, interner: ctx.interner)
        #expect(arrayCalls.count == 2)
        for id in arrayCalls {
            let binding = try #require(sema.bindings.callBinding(for: id))
            #expect(sema.symbols.isSourceBackedSymbol(binding.chosenCallee))
            #expect(!sema.symbols.isSyntheticStubSymbol(binding.chosenCallee))
            #expect(sema.symbols.symbol(binding.chosenCallee)?.fqName.map(ctx.interner.resolve) == ["kotlin", "sortedArrayWith"])
            #expect(sema.bindings.exprType(for: id) == sema.types.stringType)
        }
    }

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
