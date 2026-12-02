#if canImport(Testing)
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct DefaultValueSeparatorTests {
    @Test(arguments: [
        "value: Int = 1",
        "value: Map<A, Pair<B, C>> = call(argument = 1)",
        "@Suppress(names = [\"unused\"]) value: Map<A, B> = call(argument = 1)",
        "value: Int = run { var current = 0; current = current + 1; current }",
        "value: Int = compare(1 < 2)",
        "value: Int",
        "value: Int =",
        "@Marker(value = 1 < 2) value: Int = 3",
    ])
    func preservesLegacySplitPosition(_ source: String) throws {
        let lexed = lex(source)
        let tokens = Array(lexed.tokens.dropLast())
        let legacySeparator = Self.legacySeparatorIndex(in: tokens)
        let split = BuildASTPhase(diagnostics: lexed.diagnostics).splitDefaultValue(tokens)

        let expectedPrefixEnd = legacySeparator ?? tokens.endIndex
        #expect(split.withoutDefault.map(\.range.start.offset) == tokens[..<expectedPrefixEnd].map(\.range.start.offset))
        if let legacySeparator {
            let expectedDefault = Array(tokens[(legacySeparator + 1)...])
            #expect(split.defaultTokens?.map(\.range.start.offset) == expectedDefault.map(\.range.start.offset))
        } else {
            #expect(split.defaultTokens == nil)
        }
    }

    @Test
    func preservesParameterASTAndDiagnosticsAcrossNestedEquals() throws {
        let (ast, context) = try buildASTModule(from: """
        fun f(
            @Suppress(names = ["unused"])
            value: Map<String, List<Int>> = holder.get(argument = 1),
            comparison: Boolean = 1 < 2
        ): Boolean = comparison
        """, includeStdlib: false)
        let function = try #require(firstFunDecl(named: "f", in: ast, interner: context.interner))

        #expect(context.diagnostics.diagnostics.isEmpty)
        #expect(function.valueParams.map { context.interner.resolve($0.name) } == ["value", "comparison"])
        #expect(function.valueParams.allSatisfy { $0.hasDefaultValue })
        #expect(function.valueParams.allSatisfy { $0.defaultValue != nil })
    }

    private static func legacySeparatorIndex(in tokens: [Token]) -> Int? {
        var depth = BuildASTPhase.BracketDepth()
        for (index, token) in tokens.enumerated() {
            if token.kind == .symbol(.assign), depth.isAtTopLevel {
                return index
            }
            depth.track(token.kind)
        }
        return nil
    }
}
#endif
