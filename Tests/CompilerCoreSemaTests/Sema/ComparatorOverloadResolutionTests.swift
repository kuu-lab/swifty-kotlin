#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

/// Sema-level overload resolution tests for Comparator composition APIs (STDLIB-COMP-002).
/// Covers: compareBy { } single-selector, compareBy(selector1, selector2, ...) multi-selector,
/// thenBy / thenByDescending chained on Comparator, Comparator.reversed(),
/// naturalOrder() / reverseOrder(), nullsFirst() / nullsLast() wrapping.
@Suite
struct ComparatorOverloadResolutionTests {
    @Test func userComparatorLookalikeNamesUseOrdinaryResolution() throws {
        let ctx = try semaContext(from: """
        package custom
        fun compareBy(selector: (Int) -> Int): Int = selector(1)
        fun compareByDescending(selector: (Int) -> Int): Int = selector(2)
        fun test(): Int = compareBy { it } + compareByDescending { it }
        """, includeStdlib: false)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let names = KnownCompilerNames(interner: ctx.interner)
        for name in [names.compareBy, names.compareByDescending] {
            let call = try #require(firstExprID(in: ast, path: ctx.inputPath(), ctx: ctx) { _, expr in
                guard case let .call(callee, _, _, _) = expr,
                      case let .nameRef(calleeName, _) = ast.arena.expr(callee)
                else { return false }
                return calleeName == name
            })
            let binding = try #require(sema.bindings.callBinding(for: call))
            let chosen = try #require(sema.symbols.symbol(binding.chosenCallee))
            #expect(chosen.fqName == [ctx.interner.intern("custom"), name])
            #expect(sema.bindings.exprType(for: call) == sema.types.intType)
        }
    }


    private static let comparatorDeclaration = """
    package kotlin
    fun interface Comparator<in T> { fun compare(a: T, b: T): Int }
    """

    private static let reversedDeclaration = """
    package kotlin.comparisons
    fun <T> Comparator<T>.reversed(): Comparator<T> = this
    """

    @Test
    func reversedUsesOrdinaryGenericReceiverSubstitution() throws {
        let ctx = makeContextFromSources([
            Self.comparatorDeclaration, Self.reversedDeclaration,
            """
            fun concrete(c: Comparator<String>): Comparator<String> = c.reversed()
            fun safe(c: Comparator<String>?): Comparator<String>? = c?.reversed()
            fun <T> generic(c: Comparator<T>): Comparator<T> = c.reversed()
            """,
        ], includeStdlib: false)
        try runSema(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let name = ctx.interner.intern("reversed")
        var count = 0
        for offset in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(offset))
            switch ast.arena.expr(id) {
            case let .memberCall(_, callee, _, _, _)?,
                 let .safeMemberCall(_, callee, _, _, _)?:
                guard callee == name else { continue }
            default: continue
            }
            let binding = try #require(sema.bindings.callBinding(for: id))
            let chosen = try #require(sema.symbols.symbol(binding.chosenCallee))
            #expect(chosen.fqName.map(ctx.interner.resolve) == ["kotlin", "comparisons", "reversed"])
            #expect(binding.substitutedTypeArguments.count == 1)
            #expect(binding.parameterMapping.isEmpty)
            count += 1
        }
        #expect(count == 3)
    }

    @Test
    func reversedRespectsNearerSourceDeclaration() throws {
        let ctx = makeContextFromSources([
            Self.comparatorDeclaration, Self.reversedDeclaration,
            """
            package user
            fun Comparator<String>.reversed(): String = "local"
            fun read(c: Comparator<String>): String = c.reversed()
            """,
        ], includeStdlib: false)
        try runSema(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let call = try #require(firstExprID(in: ast) { _, expr in
            guard case let .memberCall(_, callee, _, _, _) = expr else { return false }
            return ctx.interner.resolve(callee) == "reversed"
        })
        let binding = try #require(sema.bindings.callBinding(for: call))
        let chosen = try #require(sema.symbols.symbol(binding.chosenCallee))
        #expect(chosen.fqName.map(ctx.interner.resolve) == ["user", "reversed"])
        #expect(sema.bindings.exprType(for: call) == sema.types.stringType)
    }

    @Test
    func reversedCannotRecoverFilePrivatePackageDeclaration() throws {
        try withTemporaryFiles(contents: [
            Self.comparatorDeclaration,
            Self.reversedDeclaration.replacingOccurrences(of: "fun <T>", with: "private fun <T>") + """

            fun owner(c: Comparator<String>): Comparator<String> = c.reversed()
            """,
            """
            package reader
            fun read(c: Comparator<String>): Comparator<String> = c.reversed()
            """,
        ]) { paths in
            let ctx = makeCompilationContext(inputs: paths, includeStdlib: false)
            try? runSema(ctx)
            let ownerErrors = diagnosticsForPath(paths[1], in: ctx).filter { $0.severity == .error }
            let readerErrors = diagnosticsForPath(paths[2], in: ctx).filter { $0.severity == .error }
            #expect(ownerErrors.isEmpty)
            #expect(readerErrors.count == 1)
            #expect(readerErrors.contains {
                $0.code == "KSWIFTK-SEMA-0024" && $0.message.contains("reversed")
            })
        }
    }

    // MARK: - Helpers

    private func sourceBackedComparatorExtension(
        named name: InternedString,
        parameterCount: Int? = nil,
        sema: SemaModule,
        interner: StringInterner
    ) -> SymbolID? {
        let names = KnownCompilerNames(interner: interner)
        let fqName = [names.kotlin, names.comparisons, name]
        guard let comparator = sema.symbols.lookup(fqName: names.kotlinComparatorFQName) else {
            return nil
        }
        return sema.symbols.lookupAll(fqName: fqName).first { symbolID in
            guard sema.symbols.externalLinkName(for: symbolID) == nil,
                  let signature = sema.symbols.functionSignature(for: symbolID),
                  let receiver = signature.receiverType,
                  case let .classType(classType) = sema.types.kind(of: sema.types.makeNonNullable(receiver)),
                  classType.classSymbol == comparator
            else {
                return false
            }
            guard let parameterCount else {
                return true
            }
            return signature.parameterTypes.count == parameterCount
        }
    }

    // MARK: - Consolidated overload resolution tests

    @Test(arguments: [
        "compareBy<P>(first, second)",
        "compareBy<P>(first, { it.s })",
        "compareBy<P>({ it.g }, second)",
        "compareBy<P>(first, second, first)",
        "compareBy<P, Int>(keyComparator, first)",
    ])
    func testStoredSelectorsChooseFunctionParameters(call: String) throws {
        let source = """
        data class P(val g: Int, val s: Int)
        fun main() {
            val first: (P) -> Int = { it.g }
            val second: (P) -> Int = { it.s }
            val keyComparator = naturalOrder<Int>()
            val comparator = \(call)
            println(comparator.compare(P(2, 1), P(1, 2)))
        }
        """
        let ctx = try semaContext(from: source, includeStdlib: true)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let names = KnownCompilerNames(interner: ctx.interner)
        #expect(!ctx.diagnostics.hasError)
        let callID = try #require(firstExprID(in: ast) { id, expr in
            guard isUserSourceExpr(id, in: ctx),
                  case let .call(callee, _, _, _) = expr,
                  case let .nameRef(name, _) = ast.arena.expr(callee)
            else { return false }
            return name == names.compareBy
        })
        let binding = try #require(sema.bindings.callBindings[callID])
        let chosen = binding.chosenCallee
        let signature = try #require(sema.symbols.functionSignature(for: chosen))
        let hasComparatorArgument = call.contains("keyComparator")
        #expect(binding.parameterMapping == Dictionary(uniqueKeysWithValues: signature.parameterTypes.indices.map { ($0, $0) }))
        #expect(binding.substitutedTypeArguments.count == (hasComparatorArgument ? 2 : 1))
        if hasComparatorArgument {
            #expect(binding.substitutedTypeArguments.last == sema.types.intType)
        }
        #expect(sema.bindings.callableTarget(for: callID) == .symbol(chosen))
        for (index, type) in signature.parameterTypes.enumerated() {
            if index == 0 && hasComparatorArgument {
                guard case .classType = sema.types.kind(of: type) else {
                    Issue.record("The key comparator must retain the comparator-taking overload.")
                    return
                }
            } else {
                guard case let .functionType(functionType) = sema.types.kind(of: type) else {
                    Issue.record("A stored selector must bind to a function parameter, not Comparator.")
                    return
                }
                #expect(functionType.params.count == 1)
            }
        }
    }

    @Test
    func testComparatorOverloadResolutions() throws {

        let sources: [String] = [
            """
            fun noop() {}
            """,
            """
            fun sample0() {
                val cmp = compareBy<Int> { it * 2 }
                listOf(3, 1, 2).sortedWith(cmp)
            }
            """,
            """
            fun sample1() {
                val cmp = compareBy<String> { it.length }
                listOf("banana", "apple").sortedWith(cmp)
            }
            """,
            """
            fun sample2() {
                val cmp = compareBy<String>({ it.length }, { it })
                listOf("banana", "apple", "fig").sortedWith(cmp)
            }
            """,
            """
            fun sample3() {
                val cmp = compareBy<String>({ it.length }, { it.first() }, { it.last() })
                listOf("banana", "apple", "fig").sortedWith(cmp)
            }
            """,
            """
            fun sample4() {
                val cmp = compareBy<Int>({ it / 100 }, { it % 100 / 10 }, { it % 10 }, { -it })
                listOf(231, 132, 121, 221).sortedWith(cmp)
            }
            """,
            """
            fun sample6() {
                val cmp = compareBy<String> { it.length }.thenBy { it }
                listOf("banana", "apple").sortedWith(cmp)
            }
            """,
            """
            fun sample8() {
                val cmp = compareBy<String> { it.length }.thenByDescending { it }
                listOf("banana", "apple").sortedWith(cmp)
            }
            """,
            """
            fun sample9() {
                val cmp = compareBy<Int> { it % 10 }.thenByDescending { it / 10 }
                listOf(231, 114, 123).sortedWith(cmp)
            }
            """,
            """
            fun sample11() {
                val cmp = compareBy<Int> { it }.reversed()
                listOf(3, 1, 2).sortedWith(cmp)
            }
            """,
            """
            fun sample12() {
                val cmp = compareBy<Int> { it }.reversed()
                listOf(3, 1, 2).sortedWith(cmp)
            }
            """,
            """
            fun sample15() {
                val cmp = naturalOrder<Int>()
                listOf(3, 1, 2).sortedWith(cmp)
            }
            """,
            """
            fun sample16() {
                val cmp = reverseOrder<Int>()
                listOf(3, 1, 2).sortedWith(cmp)
            }
            """,
            """
            fun sample21() {
                val cmp = compareBy<Int> { it }.nullsFirst()
                listOf(3, 1, 2).sortedWith(cmp)
            }
            """,
            """
            fun sample22() {
                val cmp = compareBy<Int> { it }.nullsLast()
                listOf(3, 1, 2).sortedWith(cmp)
            }
            """,
            """
            fun sample25() {
                val cmp = compareBy<Int> { it % 10 }
                    .thenBy { it / 10 }
                    .reversed()
                listOf(231, 114, 123).sortedWith(cmp)
            }
            """,
            """
            fun sample26() {
                val a = compareBy<Int> { it }.nullsFirst()
                val b = compareBy<Int> { it }.nullsLast()
                listOf(3, 1, 2).sortedWith(a)
                listOf(3, 1, 2).sortedWith(b)
            }
            """,
            """
            fun sample27(values: List<Int?>) {
                val a = compareBy<Int?> { it }.nullsFirst()
                val b = compareBy<Int?> { it }.nullsLast()
                values.sortedWith(a)
                values.sortedWith(b)
            }
            """,
        ]

        try withTemporaryFiles(contents: sources) { paths in
            let ctx = makeCompilationContext(inputs: paths, includeStdlib: true)
            try runSema(ctx)

            #expect(!ctx.diagnostics.hasError, "Expected comparator tests to type-check without diagnostics: \(ctx.diagnostics.diagnostics)")
            let userDiagnostics = ctx.diagnostics.diagnostics.filter { diagnostic in
                guard let range = diagnostic.primaryRange else { return true }
                return isUserSourceRange(range, in: ctx)
            }

            let ast = try #require(ctx.ast)
            let sema = try #require(ctx.sema)
            let interner = ctx.interner
            let names = KnownCompilerNames(interner: interner)
            let comparator = try #require(sema.symbols.lookup(fqName: names.kotlinComparatorFQName))
            let thenBy = interner.intern("thenBy")
            let thenByDescending = interner.intern("thenByDescending")
            let naturalOrder = interner.intern("naturalOrder")
            let reverseOrder = interner.intern("reverseOrder")
            let nullsFirst = interner.intern("nullsFirst")
            let nullsLast = interner.intern("nullsLast")
            // paths[0] is the noop source; paths[1...] map to the original sample sources.

            // === testCompareByLambdaOverloadSelectsSourceBackedVariant ===

            do {

                           let callExpr = try #require(firstExprID(in: ast, path: paths[1], ctx: ctx) { _, expr in
                               guard case let .call(calleeExpr, _, _, _) = expr,
                                     case let .nameRef(calleeName, _) = ast.arena.expr(calleeExpr)
                               else { return false }
                               return calleeName == names.compareBy
                           }, "Expected a call to compareBy")

                           let chosenCallee = try #require(sema.bindings.callBinding(for: callExpr)?.chosenCallee, "Expected overload resolution to produce a chosen callee for compareBy { }")
                           let symbol = try #require(sema.symbols.symbol(chosenCallee))
                           #expect(symbol.fqName == [names.kotlin, names.comparisons, names.compareBy], "Expected compareBy<Int> { } to resolve to the bundled stdlib compareBy")
                           #expect(sema.symbols.externalLinkName(for: chosenCallee) == nil, "Expected compareBy<Int> { } to be source-backed without a runtime comparator link")
                           let binding = try #require(sema.bindings.callBinding(for: callExpr))
                           #expect(binding.parameterMapping == [0: 0])
                           #expect(binding.substitutedTypeArguments == [sema.types.intType])
                           #expect(sema.bindings.callableTarget(for: callExpr) == .symbol(chosenCallee))

            }

            // === testCompareByLambdaProducesComparatorReturnType ===

            do {

                           let callExpr = try #require(firstExprID(in: ast, path: paths[2], ctx: ctx) { _, expr in
                               guard case let .call(calleeExpr, _, _, _) = expr,
                                     case let .nameRef(calleeName, _) = ast.arena.expr(calleeExpr)
                               else { return false }
                               return calleeName == names.compareBy
                           })

                           let exprType = try #require(sema.bindings.exprTypes[callExpr])
                           guard case let .classType(ct) = sema.types.kind(of: exprType) else {
                               Issue.record("Expected compareBy result to be a class type (Comparator<T>)")
                               return
                           }
                           #expect(ct.classSymbol == comparator, "Expected compareBy { } to return kotlin.Comparator<T>")

            }

            // === testCompareByTwoSelectorsResolvesToMultiSelectorOverload ===

            do {

                           let callExpr = try #require(allExprIDs(in: ast, path: paths[3], ctx: ctx) { _, expr in
                                   guard case let .call(calleeExpr, _, args, _) = expr,
                                         case let .nameRef(calleeName, _) = ast.arena.expr(calleeExpr)
                                   else { return false }
                                   return calleeName == names.compareBy && args.count == 2
                               }.first, "Expected 2-selector compareBy call")

                           let chosenCallee = try #require(sema.bindings.callBinding(for: callExpr)?.chosenCallee, "Expected overload resolution to produce a chosen callee for compareBy(s1, s2)")
                           let sig = try #require(sema.symbols.functionSignature(for: chosenCallee))
                           #expect(sig.parameterTypes.count == 2, "Expected 2-param signature for 2-selector compareBy")
                           #expect(sema.symbols.externalLinkName(for: chosenCallee) == nil, "Expected 2-selector compareBy to be bundled Kotlin source")
                           let binding = try #require(sema.bindings.callBinding(for: callExpr))
                           #expect(binding.parameterMapping == [0: 0, 1: 1])
                           #expect(binding.substitutedTypeArguments == [sema.types.stringType])
                           #expect(sema.bindings.callableTarget(for: callExpr) == .symbol(chosenCallee))

            }

            // === testCompareByThreeSelectorsResolvesToMultiSelectorOverload ===

            do {

                           let callExpr = try #require(allExprIDs(in: ast, path: paths[4], ctx: ctx) { _, expr in
                                   guard case let .call(calleeExpr, _, args, _) = expr,
                                         case let .nameRef(calleeName, _) = ast.arena.expr(calleeExpr)
                                   else { return false }
                                   return calleeName == names.compareBy && args.count == 3
                               }.first, "Expected 3-selector compareBy call")

                           let chosenCallee = try #require(sema.bindings.callBinding(for: callExpr)?.chosenCallee, "Expected overload resolution to produce a chosen callee for compareBy(s1, s2, s3)")
                           let sig = try #require(sema.symbols.functionSignature(for: chosenCallee))
                           #expect(sig.parameterTypes.count == 3, "Expected 3-param signature for 3-selector compareBy")
                           #expect(sema.symbols.externalLinkName(for: chosenCallee) == nil, "Expected 3-selector compareBy to be bundled Kotlin source")
                           let binding = try #require(sema.bindings.callBinding(for: callExpr))
                           #expect(binding.parameterMapping == [0: 0, 1: 1, 2: 2])
                           #expect(binding.substitutedTypeArguments == [sema.types.stringType])
                           #expect(sema.bindings.callableTarget(for: callExpr) == .symbol(chosenCallee))

            }

            // === testCompareByFourSelectorsResolvesToVarargMultiSelectorOverload ===

            do {

                           let callExpr = try #require(allExprIDs(in: ast, path: paths[5], ctx: ctx) { _, expr in
                                   guard case let .call(calleeExpr, _, args, _) = expr,
                                         case let .nameRef(calleeName, _) = ast.arena.expr(calleeExpr)
                                   else { return false }
                                   return calleeName == names.compareBy && args.count == 4
                               }.first, "Expected 4-selector compareBy call")

                           let chosenCallee = try #require(sema.bindings.callBinding(for: callExpr)?.chosenCallee, "Expected overload resolution to produce a chosen callee for compareBy(vararg selectors)")
                           let sig = try #require(sema.symbols.functionSignature(for: chosenCallee))
                           #expect(sig.parameterTypes.count == 1, "Expected single vararg parameter for 4-selector compareBy")
                           #expect(sig.valueParameterIsVararg == [true])
                           #expect(sema.symbols.externalLinkName(for: chosenCallee) == nil, "Expected vararg compareBy to be bundled Kotlin source")
                           let binding = try #require(sema.bindings.callBinding(for: callExpr))
                           #expect(binding.parameterMapping == [0: 0, 1: 0, 2: 0, 3: 0])
                           #expect(binding.substitutedTypeArguments == [sema.types.intType])
                           #expect(sema.bindings.callableTarget(for: callExpr) == .symbol(chosenCallee))
                           let varargMapping = try #require(sema.bindings.callBinding(for: callExpr)?.parameterMapping)
                           #expect(
                               (0..<4).allSatisfy { varargMapping[$0] == 0 },
                               "Every vararg selector argument must map to the vararg parameter; got: \(varargMapping)"
                           )

            }

            // === testThenByIsRegisteredAsSyntheticComparatorMember ===

            do {

                           let symbolID = try #require(sourceBackedComparatorExtension(
                               named: thenBy,
                               sema: sema,
                               interner: interner
                           ), "Expected source-backed Comparator.thenBy to be registered")
                           #expect(sema.symbols.externalLinkName(for: symbolID) == nil, "Expected Comparator.thenBy to be source-backed")

            }

            // === testThenByChainedOnCompareByResolvesCorrectly ===

            do {

                           let callExpr = try #require(firstExprID(in: ast, path: paths[6], ctx: ctx) { _, expr in
                               guard case let .memberCall(_, callee, _, _, _) = expr else { return false }
                               return callee == thenBy
                           }, "Expected a thenBy member call")

                           let chosenCallee = try #require(sema.bindings.callBinding(for: callExpr)?.chosenCallee, "Expected thenBy to resolve to a callee")
                           #expect(sema.symbols.externalLinkName(for: chosenCallee) == nil, "Expected thenBy to be source-backed")

            }

            // === testThenByDescendingIsRegisteredAsSyntheticComparatorMember ===

            do {

                           let symbolID = try #require(sourceBackedComparatorExtension(
                               named: thenByDescending,
                               sema: sema,
                               interner: interner
                           ), "Expected source-backed Comparator.thenByDescending to be registered")
                           #expect(sema.symbols.externalLinkName(for: symbolID) == nil, "Expected Comparator.thenByDescending to be source-backed")

            }

            // === testThenByDescendingChainedOnCompareByResolvesCorrectly ===

            do {

                           let callExpr = try #require(firstExprID(in: ast, path: paths[7], ctx: ctx) { _, expr in
                               guard case let .memberCall(_, callee, _, _, _) = expr else { return false }
                               return callee == thenByDescending
                           }, "Expected a thenByDescending member call")

                           let chosenCallee = try #require(sema.bindings.callBinding(for: callExpr)?.chosenCallee, "Expected thenByDescending to resolve to a callee")
                           #expect(sema.symbols.externalLinkName(for: chosenCallee) == nil, "Expected thenByDescending to be source-backed")

            }

            // === testThenByDescendingReturnTypeIsComparator ===

            do {

                           let callExpr = try #require(firstExprID(in: ast, path: paths[8], ctx: ctx) { _, expr in
                               guard case let .memberCall(_, callee, _, _, _) = expr else { return false }
                               return callee == thenByDescending
                           })

                           let exprType = try #require(sema.bindings.exprTypes[callExpr])
                           guard case let .classType(ct) = sema.types.kind(of: exprType) else {
                               Issue.record("Expected thenByDescending result to be Comparator<T>")
                               return
                           }
                           #expect(ct.classSymbol == comparator, "Expected thenByDescending to return kotlin.Comparator<T>")

            }

            // === testReversedIsRegisteredAsSyntheticComparatorMember ===

            do {

                           let symbolID = try #require(sourceBackedComparatorExtension(
                               named: names.reversed,
                               parameterCount: 0,
                               sema: sema,
                               interner: interner
                           ), "Expected source-backed Comparator.reversed to be registered")
                           #expect(sema.symbols.externalLinkName(for: symbolID) == nil, "Expected Comparator.reversed to be source-backed")

            }

            // === testReversedCallOnComparatorResolvesCorrectly ===

            do {

                           let callExpr = try #require(firstExprID(in: ast, path: paths[9], ctx: ctx) { _, expr in
                               guard case let .memberCall(_, callee, _, _, _) = expr else { return false }
                               return callee == names.reversed
                           }, "Expected a reversed member call")

                           let chosenCallee = try #require(sema.bindings.callBinding(for: callExpr)?.chosenCallee, "Expected reversed() to resolve to a callee")
                           #expect(sema.symbols.externalLinkName(for: chosenCallee) == nil, "Expected reversed() to be source-backed")

            }

            // === testReversedReturnTypeIsComparator ===

            do {

                           let callExpr = try #require(firstExprID(in: ast, path: paths[10], ctx: ctx) { _, expr in
                               guard case let .memberCall(_, callee, _, _, _) = expr else { return false }
                               return callee == names.reversed
                           })

                           let exprType = try #require(sema.bindings.exprTypes[callExpr])
                           guard case let .classType(ct) = sema.types.kind(of: exprType) else {
                               Issue.record("Expected reversed() result to be Comparator<T>")
                               return
                           }
                           #expect(ct.classSymbol == comparator, "Expected reversed() to return kotlin.Comparator<T>")

            }

            // === testNaturalOrderIsRegisteredAsSyntheticTopLevelFunction ===

            do {

                           let symbolID = try #require(sema.symbols.lookup(fqName: [
                                   names.kotlin,
                                   names.comparisons,
                                   naturalOrder,
                               ]), "Expected source-backed naturalOrder to be registered")
                           #expect(sema.symbols.externalLinkName(for: symbolID) == nil, "Expected naturalOrder() to be source-backed")

            }

            // === testReverseOrderIsRegisteredAsSyntheticTopLevelFunction ===

            do {

                           let symbolID = try #require(sema.symbols.lookup(fqName: [
                                   names.kotlin,
                                   names.comparisons,
                                   reverseOrder,
                               ]), "Expected source-backed reverseOrder to be registered")
                           #expect(sema.symbols.externalLinkName(for: symbolID) == nil, "Expected reverseOrder() to be source-backed")

            }

            // === testNaturalOrderCallResolvesCorrectly ===

            do {

                           let callExpr = try #require(allExprIDs(in: ast, path: paths[11], ctx: ctx) { _, expr in
                                   guard case let .call(calleeExpr, _, _, _) = expr,
                                         case let .nameRef(calleeName, _) = ast.arena.expr(calleeExpr)
                                   else { return false }
                                   return calleeName == naturalOrder
                               }.first, "Expected a naturalOrder() call")

                           let chosenCallee = try #require(sema.bindings.callBinding(for: callExpr)?.chosenCallee, "Expected naturalOrder() to resolve to a callee")
                           #expect(sema.symbols.externalLinkName(for: chosenCallee) == nil, "Expected naturalOrder() to be source-backed")
                           let binding = try #require(sema.bindings.callBinding(for: callExpr))
                           #expect(binding.parameterMapping == [:])
                           #expect(binding.substitutedTypeArguments == [sema.types.intType])
                           #expect(sema.bindings.callableTarget(for: callExpr) == .symbol(chosenCallee))

            }

            // === testReverseOrderCallResolvesCorrectly ===

            do {

                           let callExpr = try #require(allExprIDs(in: ast, path: paths[12], ctx: ctx) { _, expr in
                                   guard case let .call(calleeExpr, _, _, _) = expr,
                                         case let .nameRef(calleeName, _) = ast.arena.expr(calleeExpr)
                                   else { return false }
                                   return calleeName == reverseOrder
                               }.first, "Expected a reverseOrder() call")

                           let chosenCallee = try #require(sema.bindings.callBinding(for: callExpr)?.chosenCallee, "Expected reverseOrder() to resolve to a callee")
                           #expect(sema.symbols.externalLinkName(for: chosenCallee) == nil, "Expected reverseOrder() to be source-backed")
                           let binding = try #require(sema.bindings.callBinding(for: callExpr))
                           #expect(binding.parameterMapping == [:])
                           #expect(binding.substitutedTypeArguments == [sema.types.intType])
                           #expect(sema.bindings.callableTarget(for: callExpr) == .symbol(chosenCallee))

            }

            // === testNaturalOrderSignatureHasNoParameters ===

            do {

                           let symbolID = try #require(sema.symbols.lookup(fqName: [
                               names.kotlin,
                               names.comparisons,
                               naturalOrder,
                           ]))
                           let sig = try #require(sema.symbols.functionSignature(for: symbolID))
                           #expect(sig.parameterTypes.isEmpty, "Expected naturalOrder() to take no parameters")

            }

            // === testReverseOrderSignatureHasNoParameters ===

            do {

                           let symbolID = try #require(sema.symbols.lookup(fqName: [
                               names.kotlin,
                               names.comparisons,
                               reverseOrder,
                           ]))
                           let sig = try #require(sema.symbols.functionSignature(for: symbolID))
                           #expect(sig.parameterTypes.isEmpty, "Expected reverseOrder() to take no parameters")

            }

            // === testNullsFirstIsRegisteredAsSourceBackedComparatorExtension ===

            do {

                           let symbolID = try #require(sourceBackedComparatorExtension(
                               named: nullsFirst,
                               parameterCount: 0,
                               sema: sema,
                               interner: interner
                           ), "Expected source-backed Comparator.nullsFirst to be registered")
                           #expect(sema.symbols.externalLinkName(for: symbolID) == nil, "Expected Comparator.nullsFirst to be bundled Kotlin source")

            }

            // === testNullsLastIsRegisteredAsSourceBackedComparatorExtension ===

            do {

                           let symbolID = try #require(sourceBackedComparatorExtension(
                               named: nullsLast,
                               parameterCount: 0,
                               sema: sema,
                               interner: interner
                           ), "Expected source-backed Comparator.nullsLast to be registered")
                           #expect(sema.symbols.externalLinkName(for: symbolID) == nil, "Expected Comparator.nullsLast to be bundled Kotlin source")

            }

            // === testNullsFirstCallOnComparatorResolvesCorrectly ===

            do {

                           let callExpr = try #require(firstExprID(in: ast, path: paths[13], ctx: ctx) { _, expr in
                               guard case let .memberCall(_, callee, _, _, _) = expr else { return false }
                               return callee == nullsFirst
                           }, "Expected a nullsFirst member call")

                           let chosenCallee = try #require(sema.bindings.callBinding(for: callExpr)?.chosenCallee, "Expected nullsFirst() to resolve to a callee")
                           #expect(sema.symbols.externalLinkName(for: chosenCallee) == nil, "Expected nullsFirst() to resolve to bundled Kotlin source")

            }

            // === testNullsLastCallOnComparatorResolvesCorrectly ===

            do {

                           let callExpr = try #require(firstExprID(in: ast, path: paths[14], ctx: ctx) { _, expr in
                               guard case let .memberCall(_, callee, _, _, _) = expr else { return false }
                               return callee == nullsLast
                           }, "Expected a nullsLast member call")

                           let chosenCallee = try #require(sema.bindings.callBinding(for: callExpr)?.chosenCallee, "Expected nullsLast() to resolve to a callee")
                           #expect(sema.symbols.externalLinkName(for: chosenCallee) == nil, "Expected nullsLast() to resolve to bundled Kotlin source")

            }

            // === testNullsFirstSignatureHasNoParameters ===

            do {

                           let symbolID = try #require(sourceBackedComparatorExtension(
                               named: nullsFirst,
                               parameterCount: 0,
                               sema: sema,
                               interner: interner
                           ))
                           let sig = try #require(sema.symbols.functionSignature(for: symbolID))
                           #expect(sig.parameterTypes.isEmpty, "Expected nullsFirst() to take no parameters")

            }

            // === testNullsLastSignatureHasNoParameters ===

            do {

                           let symbolID = try #require(sourceBackedComparatorExtension(
                               named: nullsLast,
                               parameterCount: 0,
                               sema: sema,
                               interner: interner
                           ))
                           let sig = try #require(sema.symbols.functionSignature(for: symbolID))
                           #expect(sig.parameterTypes.isEmpty, "Expected nullsLast() to take no parameters")

            }

            // === testChainedCompareByThenByReversedResolvesCleanly ===

            do {

                           #expect(userDiagnostics.isEmpty, "Expected no diagnostics for chained compareBy.thenBy.reversed(), got: \(userDiagnostics)")

            }

            // === testNullsFirstAndNullsLastReturnComparatorType ===

            do {

                           #expect(userDiagnostics.isEmpty, "Expected no diagnostics for nullsFirst/nullsLast usage, got: \(userDiagnostics)")

            }

            // === testNullableCompareBySelectorCanFeedNullsFirstAndLast ===

            do {

                           #expect(userDiagnostics.isEmpty, "Expected nullable compareBy selectors to resolve, got: \(userDiagnostics)")

            }

        }
    }

    /// KSP-461: with several lambda arguments the parameter type has to come from
    /// the call's explicit type argument, otherwise the implicit `it` of each
    /// lambda stays unresolved (`KSWIFTK-SEMA-0022`).
    @Test func testImplicitItResolvesInMultiSelectorCompareByWithExplicitTypeArgument() throws {
        let source = """
        data class Row(val group: Int, val name: String)

        fun sample(rows: List<Row>) {
            rows.sortedWith(compareBy<Row>({ it.group }, { it.name }))
            rows.sortedWith(compareBy<Row>({ it.group }, { it.name }, { it.name.length }))
        }
        """
        let ctx = try semaContext(from: source, includeStdlib: true)

        let errors = ctx.errorDiagnostics
        #expect(errors.isEmpty, "Expected implicit `it` to resolve from the explicit type argument, got: \(errors)")
    }

    /// Same inference path on a plain user function: the explicit type argument
    /// must reach every lambda argument, not just the first one.
    @Test func testImplicitItResolvesForUserGenericOverloadWithExplicitTypeArgument() throws {
        let source = """
        fun <T> pick(selector: (T) -> Int): Int = 0
        fun <T> pick(selector1: (T) -> Int, selector2: (T) -> Int): Int = 1

        fun sample() {
            pick<Int>({ it }, { it + 1 })
        }
        """
        let ctx = try semaContext(from: source, includeStdlib: true)

        let errors = ctx.errorDiagnostics
        #expect(errors.isEmpty, "Expected implicit `it` to resolve in both lambdas, got: \(errors)")
    }

    @Test func conditionalComparatorSelectorsUseTheExtensionReceiverType() throws {
        let source = """
        class ConditionalComparatorRow(val rank: Int)

        fun <T> Array<out T>.sortUsing(comparator: Comparator<in T>): List<T> =
            sortedWith(comparator)
        fun Array<ConditionalComparatorRow>.sortUsing(label: String): String = label

        fun sample(rows: Array<ConditionalComparatorRow>, ascending: Boolean): List<ConditionalComparatorRow> {
            val label: String = rows.sortUsing("user")
            return rows.sortUsing(
                if (ascending) compareBy { it.rank } else compareByDescending { it.rank }
            )
        }
        """
        let ctx = try semaContext(from: source, includeStdlib: true)
        #expect(ctx.errorDiagnostics.isEmpty)

        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let rowType = try #require(sema.symbols.lookup(fqName: [ctx.interner.intern("ConditionalComparatorRow")]))
        let implicitIt = ctx.interner.intern("it")
        var selectorReceivers: [TypeID] = []
        for (index, expr) in ast.arena.exprs.enumerated() {
            let id = ExprID(rawValue: Int32(index))
            guard isUserSourceExpr(id, in: ctx),
                  case let .nameRef(name, _) = expr,
                  name == implicitIt
            else { continue }
            selectorReceivers.append(try #require(sema.bindings.exprType(for: id)))
        }

        #expect(selectorReceivers.count == 2)
        for receiver in selectorReceivers {
            guard case let .classType(type) = sema.types.kind(of: receiver) else {
                Issue.record("Expected the selector receiver to be a concrete row type")
                continue
            }
            #expect(type.classSymbol == rowType)
        }
    }

    @Test func arraySortedWithUsesTheDeclaredComparatorAndUserOverload() throws {
        let source = """
        class ArraySortedWithRow(val rank: Int)

        fun Array<ArraySortedWithRow>.sortedWith(label: String): String = label

        fun sample(rows: Array<ArraySortedWithRow>, ascending: Boolean): List<ArraySortedWithRow> {
            val label: String = rows.sortedWith("user")
            return rows.sortedWith(
                if (ascending) compareBy { it.rank } else compareByDescending { it.rank }
            )
        }
        """
        let ctx = try semaContext(from: source, includeStdlib: true)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let name = ctx.interner.intern("sortedWith")
        let conditionalCall = try #require(firstExprID(in: ast) { id, expr in
            guard isUserSourceExpr(id, in: ctx),
                  case let .memberCall(_, callee, _, args, _) = expr,
                  callee == name, let argument = args.first
            else { return false }
            if case .ifExpr = ast.arena.expr(argument.expr) { return true }
            return false
        })
        let bundledCallee = try #require(sema.bindings.callBindings[conditionalCall]?.chosenCallee)
        let collections = [ctx.interner.intern("kotlin"), ctx.interner.intern("collections"), name]
        #expect(sema.symbols.symbol(bundledCallee)?.fqName == collections)
        #expect(sema.symbols.isSourceBackedSymbol(bundledCallee))

        let stringCall = try #require(firstExprID(in: ast) { id, expr in
            guard isUserSourceExpr(id, in: ctx),
                  case let .memberCall(_, callee, _, args, _) = expr,
                  callee == name, let argument = args.first
            else { return false }
            if case .stringLiteral = ast.arena.expr(argument.expr) { return true }
            return false
        })
        let userCallee = try #require(sema.bindings.callBindings[stringCall]?.chosenCallee)
        #expect(sema.symbols.symbol(userCallee)?.fqName == [name])
        #expect(sema.bindings.exprType(for: stringCall) == sema.types.stringType)
    }

    @Test func compareValuesByTrailingSelectorInfersInputFromComparedValues() throws {
        let source = """
        fun main() {
            compareValuesBy("a", "bb") { it.length }
            val cmp = naturalOrder<Int>()
            compareValuesBy("a", "bb", cmp) { it.length }
        }
        """
        let ctx = try semaContext(from: source, includeStdlib: true)

        let errors = ctx.errorDiagnostics
        #expect(errors.isEmpty, "Expected the compared strings to type implicit `it`, got: \(errors)")

        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let names = KnownCompilerNames(interner: ctx.interner)
        let callIDs = allExprIDs(in: ast, path: ctx.inputPath(), ctx: ctx) { _, expr in
            guard case let .call(callee, _, _, _) = expr,
                  case let .nameRef(name, _) = ast.arena.expr(callee)
            else { return false }
            return name == names.compareValuesBy
        }
        #expect(callIDs.count == 2)
        for callID in callIDs {
            let binding = try #require(sema.bindings.callBinding(for: callID))
            guard case let .call(_, _, args, _) = ast.arena.expr(callID),
                  let selector = args.last?.expr,
                  let selectorType = sema.bindings.exprType(for: selector),
                  case let .functionType(functionType) = sema.types.kind(of: selectorType)
            else {
                Issue.record("Expected the trailing selector to have an inferred function type")
                return
            }
            #expect(functionType.params == [sema.types.stringType])
            #expect(binding.substitutedTypeArguments == (args.count == 4
                ? [sema.types.stringType, sema.types.intType] : [sema.types.stringType]))
            #expect(binding.parameterMapping == (args.count == 4
                ? [0: 0, 1: 1, 2: 2, 3: 3] : [0: 0, 1: 1, 2: 2]))
            #expect(sema.bindings.exprType(for: callID) == sema.types.intType)
        }
    }

    @Test func testCompareByDescendingGetsContextFromGenericConstructorArgument() throws {
        let source = """
        import java.util.*

        fun main() {
            val pq = PriorityQueue<String>(compareByDescending { it.length })
        }
        """
        let ctx = try semaContext(from: source, includeStdlib: true)

        let errors = ctx.errorDiagnostics
        #expect(errors.isEmpty, "Expected the constructor's Comparator<String> parameter to type implicit `it`, got: \(errors)")
    }

    @Test func testFullyQualifiedPriorityQueueComparatorTypesCompareBySelector() throws {
        let source = """
        fun main() {
            val pq = java.util.PriorityQueue<Int>(compareBy { -it })
        }
        """
        let ctx = try semaContext(from: source, includeStdlib: true)

        #expect(!ctx.diagnostics.hasError)

        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let names = KnownCompilerNames(interner: ctx.interner)
        let compareByCall = try #require(firstExprID(in: ast) { id, expr in
            guard isUserSourceExpr(id, in: ctx),
                  case let .call(callee, _, _, _) = expr,
                  case let .nameRef(name, _) = ast.arena.expr(callee)
            else { return false }
            return name == names.compareBy
        })
        guard case let .call(_, _, args, _) = ast.arena.expr(compareByCall),
              let selector = args.first?.expr,
              let selectorType = sema.bindings.exprType(for: selector),
              case let .functionType(functionType) = sema.types.kind(of: selectorType)
        else {
            Issue.record("Expected compareBy's selector lambda to have an inferred function type")
            return
        }
        #expect(functionType.params == [sema.types.intType])
    }

    private static let comparatorObjectNominalSource = """
    package kotlin
    fun interface Comparator<in T> { fun compare(a: T, b: T): Int }
    """

    private static let comparatorObjectCompositionSource = """
    package kotlin.comparisons
    fun <T> Comparator<T>.thenDescending(comparator: (T, T) -> Int): Comparator<T> = this
    infix fun <T> Comparator<T>.then(comparator: Comparator<in T>): Comparator<T> = this
    infix fun <T> Comparator<T>.thenDescending(comparator: Comparator<in T>): Comparator<T> = this
    """

    @Test
    func comparatorObjectCompositionUsesOrdinaryOverloads() throws {
        let ctx = makeContextFromSources([
            Self.comparatorObjectNominalSource, Self.comparatorObjectCompositionSource,
            """
            fun named(c: Comparator<String>, d: Comparator<Any>): Comparator<String> = c.then(comparator = d)
            fun namedDesc(c: Comparator<String>, d: Comparator<Any>): Comparator<String> = c.thenDescending(comparator = d)
            fun infixCall(c: Comparator<String>, d: Comparator<Any>): Comparator<String> = c then d
            fun infixDesc(c: Comparator<String>, d: Comparator<Any>): Comparator<String> = c thenDescending d
            fun safe(c: Comparator<String>?, d: Comparator<Any>): Comparator<String>? = c?.then(d)
            fun safeDesc(c: Comparator<String>?, d: Comparator<Any>): Comparator<String>? = c?.thenDescending(d)
            fun <T> generic(c: Comparator<T>, d: Comparator<T>): Comparator<T> = c.then(d)
            fun <T> genericDesc(c: Comparator<T>, d: Comparator<T>): Comparator<T> = c.thenDescending(d)
            fun stored(c: Comparator<String>, f: (String, String) -> Int): Comparator<String> = c.thenDescending(f)
            fun direct(c: Comparator<String>): Comparator<String> = c.thenDescending { a, b -> 0 }
            """,
        ], includeStdlib: false)
        try runSema(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        var objectCount = 0
        var callbackCount = 0
        for binding in sema.bindings.callBindings.values {
            guard let chosen = sema.symbols.symbol(binding.chosenCallee) else { continue }
            let fqName = chosen.fqName.map(ctx.interner.resolve)
            guard fqName == ["kotlin", "comparisons", "then"] || fqName == ["kotlin", "comparisons", "thenDescending"] else { continue }
            let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
            let parameter = try #require(signature.parameterTypes.first)
            switch sema.types.kind(of: parameter) {
            case .classType:
                #expect(binding.substitutedTypeArguments.count == 1)
                #expect(binding.parameterMapping == [0: 0])
                objectCount += 1
            case .functionType:
                #expect(fqName.last == "thenDescending")
                #expect(binding.parameterMapping == [0: 0])
                callbackCount += 1
            default:
                Issue.record("Expected comparator object or callback declaration")
            }
        }
        #expect(objectCount == 8)
        #expect(callbackCount == 2)
    }

    @Test
    func comparatorObjectCompositionRespectsLexicalPrecedence() throws {
        let ctx = makeContextFromSources([
            Self.comparatorObjectNominalSource, Self.comparatorObjectCompositionSource,
            """
            package client
            fun Comparator<String>.then(comparator: Comparator<Any>): String = "then"
            fun Comparator<String>.thenDescending(comparator: Comparator<Any>): String = "descending"
            fun local(c: Comparator<String>, d: Comparator<Any>): String = c.then(d)
            fun localDesc(c: Comparator<String>, d: Comparator<Any>): String = c.thenDescending(d)
            """,
        ], includeStdlib: false)
        try runSema(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let names = sema.bindings.callBindings.values.compactMap { binding in
            sema.symbols.symbol(binding.chosenCallee)?.fqName.map(ctx.interner.resolve)
        }.filter { $0 == ["client", "then"] || $0 == ["client", "thenDescending"] }
        #expect(names.count == 2)
        #expect(names.contains(["client", "then"]))
        #expect(names.contains(["client", "thenDescending"]))
    }

    @Test
    func comparatorObjectCompositionCannotRecoverPrivatePackageDeclarations() throws {
        let owner = Self.comparatorObjectCompositionSource
            .replacingOccurrences(of: "infix fun", with: "private infix fun")
            .replacingOccurrences(of: "\nfun <T>", with: "\nprivate fun <T>")
        try withTemporaryFiles(contents: [
            Self.comparatorObjectNominalSource,
            owner,
            """
            fun read(c: Comparator<String>, d: Comparator<Any>): Comparator<String> = c.then(d)
            fun readDesc(c: Comparator<String>, d: Comparator<Any>): Comparator<String> = c.thenDescending(d)
            """,
        ]) { paths in
            let ctx = makeCompilationContext(inputs: paths, includeStdlib: false)
            try? runSema(ctx)
            let ownerErrors = diagnosticsForPath(paths[1], in: ctx).filter { $0.severity == .error }
            let readerErrors = diagnosticsForPath(paths[2], in: ctx).filter { $0.severity == .error }
            #expect(ownerErrors.isEmpty)
            #expect(readerErrors.count == 2)
            #expect(readerErrors.allSatisfy { $0.code == "KSWIFTK-SEMA-0024" })
            #expect(readerErrors.contains { $0.message.contains("'then'") })
            #expect(readerErrors.contains { $0.message.contains("'thenDescending'") })
        }
    }

}
#endif
