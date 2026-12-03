@testable import CompilerCore
import Foundation
import Testing

@Suite
struct TemplateScanLeanTests {
    private let file = FileID(rawValue: 15)
    private let interner = StringInterner()

    private func lex(_ source: String) -> (tokens: [Token], diagnostics: DiagnosticEngine) {
        let diagnostics = DiagnosticEngine()
        let tokens = KotlinLexer(file: file, source: Data(source.utf8), interner: interner, diagnostics: diagnostics).lexAll()
        return (tokens, diagnostics)
    }

    private func range(_ start: Int, _ end: Int) -> SourceRange {
        SourceRange(start: SourceLocation(file: file, offset: start), end: SourceLocation(file: file, offset: end))
    }

    private func kinds(_ tokens: [Token]) -> [String] {
        tokens.map { "\($0.kind)" }
    }

    @Test
    func simpleTemplateExpression() throws {
        let (tokens, diagnostics) = lex("\"a${x}b\"")
        #expect(diagnostics.diagnostics.isEmpty)
        #expect(tokens.contains { $0.kind == .templateExprStart })
        #expect(tokens.contains { $0.kind == .templateExprEnd })
        #expect(tokens.contains { $0.kind == .identifier(interner.intern("x")) })
        guard let exprEnd = tokens.first(where: { $0.kind == .templateExprEnd }) else {
            Issue.record("missing templateExprEnd")
            return
        }
        #expect(exprEnd.range == range(5, 6))
    }

    @Test
    func braceInsideInnerStringDoesNotCloseTemplate() throws {
        let (tokens, diagnostics) = lex("\"${ \"}\" }\"")
        #expect(diagnostics.diagnostics.isEmpty)
        // The `}` inside the inner string is a string segment, not a brace token.
        #expect(tokens.contains { $0.kind == .stringSegment(interner.intern("}")) })
        #expect(!tokens.contains { $0.kind == .symbol(.rBrace) })
        guard let exprEnd = tokens.first(where: { $0.kind == .templateExprEnd }) else {
            Issue.record("missing templateExprEnd")
            return
        }
        #expect(exprEnd.range == range(8, 9))
    }

    @Test
    func braceInsideCommentDoesNotCloseTemplate() throws {
        let (tokens, diagnostics) = lex("\"${ /* } */ x }\"")
        #expect(diagnostics.diagnostics.isEmpty)
        #expect(!tokens.contains { $0.kind == .symbol(.rBrace) })
        #expect(tokens.contains { $0.kind == .identifier(interner.intern("x")) })
        guard let exprEnd = tokens.first(where: { $0.kind == .templateExprEnd }) else {
            Issue.record("missing templateExprEnd")
            return
        }
        #expect(exprEnd.range == range(14, 15))
    }

    @Test
    func braceInsideLineCommentDoesNotCloseTemplate() throws {
        let (tokens, diagnostics) = lex("\"${ // }\n x }\"")
        #expect(diagnostics.diagnostics.isEmpty)
        #expect(!tokens.contains { $0.kind == .symbol(.rBrace) })
        #expect(tokens.contains { $0.kind == .identifier(interner.intern("x")) })
    }

    @Test
    func braceInsideBacktickedIdentifierDoesNotCloseTemplate() throws {
        let (tokens, diagnostics) = lex("\"${ `}` }\"")
        #expect(diagnostics.diagnostics.isEmpty)
        #expect(!tokens.contains { $0.kind == .symbol(.rBrace) })
        #expect(tokens.contains { $0.kind == .backtickedIdentifier(interner.intern("}")) })
    }

    @Test
    func braceInsideCharLiteralDoesNotCloseTemplate() throws {
        let (tokens, diagnostics) = lex("\"${ '}' }\"")
        #expect(diagnostics.diagnostics.isEmpty)
        #expect(!tokens.contains { $0.kind == .symbol(.rBrace) })
    }

    @Test
    func nestedTemplateExpressionScans() throws {
        let (tokens, diagnostics) = lex("\"${ \"${x}\" }\"")
        #expect(diagnostics.diagnostics.isEmpty)
        #expect(tokens.filter { $0.kind == .templateExprStart }.count == 2)
        #expect(tokens.filter { $0.kind == .templateExprEnd }.count == 2)
        #expect(tokens.contains { $0.kind == .identifier(interner.intern("x")) })
    }

    @Test
    func nestedBracesProduceBraceTokens() throws {
        let (tokens, diagnostics) = lex("\"${ { } }\"")
        #expect(diagnostics.diagnostics.isEmpty)
        #expect(tokens.contains { $0.kind == .symbol(.lBrace) })
        #expect(tokens.contains { $0.kind == .symbol(.rBrace) })
        guard let lbrace = tokens.first(where: { $0.kind == .symbol(.lBrace) }) else {
            Issue.record("missing lBrace")
            return
        }
        #expect(lbrace.range == range(4, 5))
    }

    @Test
    func unterminatedTemplateExpressionDiagnostic() throws {
        let (tokens, diagnostics) = lex("\"${ x")
        #expect(tokens.contains { $0.kind == .identifier(interner.intern("x")) })
        #expect(diagnostics.diagnostics.contains { $0.code == "KSWIFTK-LEX-0002" })
    }

    @Test
    func rawStringInsideTemplate() throws {
        let (tokens, diagnostics) = lex("\"${ \"\"\"}\"\"\" }\"")
        #expect(diagnostics.diagnostics.isEmpty)
        #expect(!tokens.contains { $0.kind == .symbol(.rBrace) })
    }

    @Test
    func unterminatedBlockCommentStopsAtEOF() throws {
        let (_, diagnostics) = lex("\"${ /* ")
        #expect(diagnostics.diagnostics.contains { $0.code == "KSWIFTK-LEX-0002" })
    }
}
