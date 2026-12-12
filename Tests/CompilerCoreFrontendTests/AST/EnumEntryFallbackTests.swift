#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct EnumEntryFallbackTests {
    @Test(arguments: [
        ("enum class Target { enum }", ["enum"], [0]),
        ("enum class Target { companion }", ["companion"], [0]),
        ("enum class Target { enum, companion; fun read() = 5 }", ["enum", "companion"], [0, 0]),
        ("""
        fun combine(first: Int, second: Int) = first + second
        enum class Target(val code: Int) {
            enum(combine(1, 2)), companion(4);
            fun read() = code
        }
        """, ["enum", "companion"], [1, 1]),
        ("enum class Target { ; fun read() = 1 }", [], []),
        ("enum class Target { fun read() = 1 }", [], []),
    ])
    func collectsEntriesWithoutEnumEntrySyntaxNodes(
        source: String, expectedNames: [String], expectedArgumentCounts: [Int]
    ) throws {
        let parsed = parse(source)
        #expect(!parsed.arena.nodes.contains { $0.kind == .enumEntry })
        let (ast, context) = try buildASTModule(from: source, includeStdlib: false)
        let target = try #require(firstClassDecl(named: "Target", in: ast, interner: context.interner))
        #expect(context.errorDiagnostics.isEmpty)
        #expect(target.enumEntries.map { context.interner.resolve($0.name) } == expectedNames)
        #expect(target.enumEntries.map { $0.constructorArgs.count } == expectedArgumentCounts)
    }
}
#endif
