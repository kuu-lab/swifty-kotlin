#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

@Suite
struct UnclosedStatementDelimiterLeanTests {
    private func scan(_ kinds: [TokenKind]) throws -> Bool {
        try #require(LeanParser.unclosedStatementDelimiter(tokenKinds: kinds))
    }

    @Test
    func bridgeDetectsEachUnclosedDelimiterKind() throws {
        #expect(try scan([.symbol(.lParen)]))
        #expect(try scan([.symbol(.lBracket)]))
        #expect(try scan([.symbol(.lBrace)]))
        #expect(try scan([.templateExprStart]))
    }

    @Test
    func bridgeAcceptsBalancedAndSaturatedCloserSequences() throws {
        #expect(try !scan([]))
        #expect(try !scan([.symbol(.lParen), .symbol(.lBracket), .symbol(.rBracket), .symbol(.rParen)]))
        #expect(try !scan([.templateExprStart, .identifier(InternedString(rawValue: 1)), .templateExprEnd]))
        #expect(try !scan([.symbol(.rParen), .symbol(.rBracket), .symbol(.rBrace), .templateExprEnd]))
    }

    @Test
    func angleBracketsNeverAffectTheAnswer() throws {
        #expect(try !scan([.symbol(.lessThan)]))
        #expect(try !scan([.symbol(.lessThan), .symbol(.greaterThan), .symbol(.greaterThan)]))
        #expect(try scan([.symbol(.lessThan), .symbol(.lParen), .symbol(.greaterThan)]))
    }

    @Test
    func multilineParenthesizedExpressionStillFormsOneStatement() throws {
        let source = """
        fun main() {
            foo(
                1
            )
            val x = 2
        }
        """
        let (ast, ctx) = try buildASTModule(from: source, includeStdlib: false)
        #expect(!ctx.diagnostics.diagnostics.contains { $0.severity == .error })
        #expect(!ast.files.isEmpty)
    }
}
#endif
