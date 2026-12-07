@testable import CompilerCore
import Foundation
import Testing

@Suite
struct TemplateQuotedLiteralLeanTests {
    private let file = FileID(rawValue: 14)

    @Test(arguments: [
        "\"\"",
        #""é { \" }""#,
        #"'\''"#,
        "'}'",
        "\"\"\"\\\"\" é { }\\\"\"\"",
    ])
    func recoveryResumesAfterQuotedLiteral(literal: String) {
        let opening = "é "
        let beforeClose = opening + literal + " /* } */ { 0 } "
        let lexer = makeRecoveryLexer(beforeClose + "} next", start: opening.utf8.count)
        let result = lexer.scanTemplateExpression()

        let expectedClose = beforeClose.utf8.count
        #expect(result.tokens.isEmpty)
        #expect(result.closeRange == lexer.makeRange(start: expectedClose, end: expectedClose + 1))
        #expect(lexer.offset == expectedClose + 1)
        checkDepthDiagnostic(lexer, start: opening.utf8.count)
    }

    @Test(arguments: ["\"", "'}", "\"é } \\", "\"\"\"é }\"\""])
    func recoveryEndsAtEOFForUnclosedLiteral(literal: String) {
        let opening = "é "
        let source = opening + literal
        let lexer = makeRecoveryLexer(source, start: opening.utf8.count)
        let result = lexer.scanTemplateExpression()

        let end = source.utf8.count
        #expect(result.tokens.isEmpty)
        #expect(result.closeRange == lexer.makeRange(start: end, end: end))
        #expect(lexer.offset == end)
        checkDepthDiagnostic(lexer, start: opening.utf8.count)
    }

    @Test
    func rawRecoveryConsumesFirstTripleInQuoteRun() {
        let prefix = "é "
        let rawLiteral = "\"\"\"}\"\"\""
        let source = Data((prefix + rawLiteral + "\"\" rest").utf8)

        #expect(
            LeanParser.skippedTemplateQuotedLiteralEnd(in: source, at: prefix.utf8.count)
                == (prefix + rawLiteral).utf8.count
        )
    }

    private func makeRecoveryLexer(_ source: String, start: Int) -> KotlinLexer {
        let lexer = KotlinLexer(
            file: file, source: Data(source.utf8), interner: StringInterner(), diagnostics: DiagnosticEngine()
        )
        lexer.offset = start
        lexer.templateExpressionNestingDepth = Int.max
        return lexer
    }

    private func checkDepthDiagnostic(_ lexer: KotlinLexer, start: Int) {
        let diagnostics = lexer.diagnostics.diagnostics
        #expect(diagnostics.map(\.code) == ["KSWIFTK-LEX-0007"])
        #expect(diagnostics.first?.primaryRange == lexer.makeRange(start: start, end: start))
    }
}
