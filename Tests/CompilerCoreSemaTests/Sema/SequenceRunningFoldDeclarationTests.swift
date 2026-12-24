@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct SequenceRunningFoldDeclarationTests {
    @Test
    func officialAndCompatibilityImportsUseDeclaredArgumentMapping() throws {
        let context = try kirContext(from: """
        import kotlin.sequences.scanIndexed as officialScanIndexed
        import kotlin.sequences.runningFold as officialRunningFold
        import kotlin.collections.scan as legacyScan
        import kotlin.collections.runningFoldIndexed as legacyRunningFoldIndexed

        fun calls(values: Sequence<Int>) {
            values.scan(operation = { acc: Int, x: Int -> acc + x }, initial = 1)
            values.officialScanIndexed(operation = { i: Int, acc: Int, x: Int -> i + acc + x }, initial = 1)
            values.officialRunningFold(operation = { acc: Int, x: Int -> acc + x }, initial = 1)
            values.runningFoldIndexed(operation = { i: Int, acc: Int, x: Int -> i + acc + x }, initial = 1)
            values.legacyScan(operation = { acc: Int, x: Int -> acc + x }, initial = 1)
            values.legacyRunningFoldIndexed(operation = { i: Int, acc: Int, x: Int -> i + acc + x }, initial = 1)
        }
        """, includeStdlib: true, allowDefaultStdlibLibrary: true)
        let ast = try #require(context.ast)
        let sema = try #require(context.sema)
        let expected = [
            "scan": ["kotlin", "sequences", "scan"],
            "officialScanIndexed": ["kotlin", "sequences", "scanIndexed"],
            "officialRunningFold": ["kotlin", "sequences", "runningFold"],
            "runningFoldIndexed": ["kotlin", "sequences", "runningFoldIndexed"],
            "legacyScan": ["kotlin", "collections", "scan"],
            "legacyRunningFoldIndexed": ["kotlin", "collections", "runningFoldIndexed"],
        ]
        let calls = allExprIDs(in: ast, path: context.inputPath(), ctx: context) { _, expression in
            guard case let .memberCall(_, name, _, _, _) = expression else { return false }
            return expected[context.interner.resolve(name)] != nil
        }
        #expect(calls.count == expected.count)
        for call in calls {
            guard case let .memberCall(_, name, _, _, _) = ast.arena.expr(call) else { continue }
            let binding = try #require(sema.bindings.callBinding(for: call))
            let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
            #expect(symbol.fqName.map(context.interner.resolve) == expected[context.interner.resolve(name)])
            #expect(binding.parameterMapping == [0: 1, 1: 0])
        }
    }
}
