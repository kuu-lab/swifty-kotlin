@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct SeededCollectionOverloadTests {
    @Test
    func seededCallsUseDeclaredMappingAndTypedCallbacks() throws {
        let context = try semaContext(from: """
        fun list(values: List<Int>): List<String> =
            values.scan(operation = { acc, item -> acc + item }, initial = "")
        fun sequence(values: Sequence<Int>): Sequence<String> =
            values.runningFold(operation = { acc, item -> acc + item }, initial = "")
        fun nullable(values: Sequence<Int>?): Sequence<String>? =
            values?.scan(operation = { acc, item -> acc + item }, initial = "")
        fun listPositional(values: List<Int>): List<String> =
            values.runningFold("") { acc, item -> acc + item }
        fun typed(values: List<Int>, operation: (String, Int) -> String): List<String> =
            values.scan(operation = operation, initial = "")
        fun array(values: Array<Int>): List<String> =
            values.scan(operation = { acc, item -> acc + item }, initial = "")
        fun primitive(values: IntArray): List<String> =
            values.runningFold(operation = { acc, item -> acc + item }, initial = "")
        fun iterable(values: Iterable<Int>): List<String> =
            values.runningFold(operation = { acc, item -> acc + item }, initial = "")
        """, includeStdlib: true, allowDefaultStdlibLibrary: true)
        let ast = try #require(context.ast)
        let sema = try #require(context.sema)
        var checked = 0
        for index in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(index))
            let name: InternedString
            let arguments: [CallArgument]
            let range: SourceRange
            switch ast.arena.expr(id) {
            case let .memberCall(_, member, _, args, site), let .safeMemberCall(_, member, _, args, site):
                (name, arguments, range) = (member, args, site)
            default:
                continue
            }
            guard ["scan", "runningFold"].contains(context.interner.resolve(name)),
                  context.sourceManager.origin(of: range.start.file) == .user else { continue }
            let binding = try #require(sema.bindings.callBinding(for: id))
            let positional = arguments[0].label == nil
            let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
            #expect(sema.symbols.isSourceBackedSymbol(binding.chosenCallee))
            #expect(!sema.symbols.isSyntheticStubSymbol(binding.chosenCallee))
            #expect(signature.parameterTypes.count == 2)
            #expect(binding.parameterMapping == (positional ? [0: 0, 1: 1] : [0: 1, 1: 0]))
            #expect(binding.substitutedTypeArguments.last == sema.types.stringType)
            #expect(!sema.bindings.isCollectionHOFLambdaExpr(arguments[positional ? 1 : 0].expr))
            checked += 1
        }
        #expect(checked == 8)
    }

    @Test
    func rejectedOperationAndSeedLabelsDoNotFallBack() throws {
        _ = try semaContext(from: """
        fun badSeed(values: List<Int>) =
            values.scan(wrong = "", operation = { acc: String, item: Int -> acc + item })
        fun badOperation(values: Sequence<Int>) =
            values.runningFold(wrong = { acc: String, item: Int -> acc + item }, initial = "")
        """, expecting: [
            .error("KSWIFTK-SEMA-0002", containing: "overload", count: 2),
        ], includeStdlib: true, allowDefaultStdlibLibrary: true)
    }

    @Test
    func importedAliasUsesItsOwnCandidateAndSourceMapping() throws {
        _ = try semaContext(from: """
        import kotlin.collections.scan as accumulate
        fun throughAlias(values: List<Int>): List<String> =
            values.accumulate(operation = { acc, item -> acc + item }, initial = "")
        fun <R> List<Int>.scan(initial: R, operation: (R, Int) -> R): R = initial
        fun localWins(values: List<Int>): String =
            values.scan(operation = { acc, item -> acc + item }, initial = "")
        """, includeStdlib: true, allowDefaultStdlibLibrary: true)
    }

    @Test
    func indexedSeededCallsUseDeclaredMappingAndIndexTypes() throws {
        let context = try kirContext(from: """
        import kotlin.collections.scanIndexed as accumulateIndexed
        fun list(values: List<Int>): List<String> =
            values.runningFoldIndexed(operation = { index, acc, item -> acc + (index + item) }, initial = "")
        fun sequence(values: Sequence<Int>?): Sequence<String>? =
            values?.runningFoldIndexed(operation = { index, acc, item -> acc + (index + item) }, initial = "")
        fun alias(values: List<Int>, op: (Int, String, Int) -> String): List<String> =
            values.accumulateIndexed(operation = op, initial = "")
        fun array(values: Array<Int>): List<String> =
            values.runningFoldIndexed(operation = { index, acc, item -> acc + (index + item) }, initial = "")
        fun primitive(values: IntArray): List<String> =
            values.runningFoldIndexed(operation = { index, acc, item -> acc + (index + item) }, initial = "")
        fun iterable(values: Iterable<Int>): List<String> =
            values.runningFoldIndexed(operation = { index, acc, item -> acc + (index + item) }, initial = "")
        """, includeStdlib: true, allowDefaultStdlibLibrary: true)
        let ast = try #require(context.ast)
        let sema = try #require(context.sema)
        let calls = allExprIDs(in: ast, path: context.inputPath(), ctx: context) { _, expression in
            let name: InternedString
            switch expression {
            case let .memberCall(_, callee, _, _, _), let .safeMemberCall(_, callee, _, _, _):
                name = callee
            default:
                return false
            }
            return ["scanIndexed", "runningFoldIndexed", "accumulateIndexed"].contains(context.interner.resolve(name))
        }
        #expect(calls.count == 6)
        for call in calls {
            let binding = try #require(sema.bindings.callBinding(for: call))
            #expect(sema.symbols.isSourceBackedSymbol(binding.chosenCallee))
            #expect(!sema.symbols.isSyntheticStubSymbol(binding.chosenCallee))
            #expect(binding.parameterMapping == [0: 1, 1: 0])
            let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
            #expect(binding.substitutedTypeArguments.count == signature.typeParameterSymbols.count)
            #expect(binding.substitutedTypeArguments.last == sema.types.stringType)
        }
    }

    @Test
    func noStdlibDoesNotFabricateSeededCalls() throws {
        _ = try semaContext(from: """
        fun missing(values: List<Int>) = values.scan(0) { acc: Int, item: Int -> acc + item }
        fun missingIndexed(values: List<Int>) =
            values.runningFoldIndexed(0) { index: Int, acc: Int, item: Int -> index + acc + item }
        """, expecting: [.error("KSWIFTK-SEMA-0024", containing: "Unresolved member", count: 2)])
    }
}

#if canImport(Testing)
extension FoldUninferredAccumulatorInferenceTests {
    @Test func nestedToCallsPreserveFoldAccumulatorAndLambdaParameterOrder() throws {
        _ = try semaContext(from: """
        fun grouped(words: List<String>): Map<Int, Pair<String, Pair<Int, Int>>> =
            words.fold(emptyMap()) { acc, word ->
                acc + (word.length to (word to (word.length to acc.size)))
            }

        fun updated(values: List<Int>): Pair<String, Pair<Int, Int>> =
            values.foldRightIndexed("seed" to (0 to 0)) { index, value, acc ->
                acc.first to ((acc.second.first + value) to index)
            }
        """, includeStdlib: true)
    }
}
#endif
