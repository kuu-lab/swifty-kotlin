@testable import CompilerCore
import Foundation
import Testing

@Suite
struct BlockCommentScanLeanTests {
    private let file = FileID(rawValue: 16)
    private let interner = StringInterner()

    private func lex(_ source: String) -> (tokens: [Token], diagnostics: DiagnosticEngine) {
        let diagnostics = DiagnosticEngine()
        let tokens = KotlinLexer(file: file, source: Data(source.utf8), interner: interner, diagnostics: diagnostics).lexAll()
        return (tokens, diagnostics)
    }

    private func range(_ start: Int, _ end: Int) -> SourceRange {
        SourceRange(start: SourceLocation(file: file, offset: start), end: SourceLocation(file: file, offset: end))
    }

    @Test
    func simpleBlockCommentIsTrivia() throws {
        let (tokens, diagnostics) = lex("/* hi */x")
        #expect(diagnostics.diagnostics.isEmpty)
        #expect(tokens == [
            Token(kind: .identifier(interner.intern("x")), range: range(8, 9), leadingTrivia: [.blockComment("/* hi */")]),
            Token(kind: .eof, range: range(9, 9)),
        ])
    }

    @Test
    func nestedBlockCommentConsumesToOuterClose() throws {
        let (tokens, diagnostics) = lex("/* a /* b */ c */x")
        #expect(diagnostics.diagnostics.isEmpty)
        #expect(tokens == [
            Token(kind: .identifier(interner.intern("x")), range: range(17, 18), leadingTrivia: [.blockComment("/* a /* b */ c */")]),
            Token(kind: .eof, range: range(18, 18)),
        ])
    }

    @Test
    func unterminatedBlockCommentDiagnostic() throws {
        let (tokens, diagnostics) = lex("x /* never closed")
        #expect(diagnostics.diagnostics.contains { $0.code == "KSWIFTK-LEX-0002" })
        #expect(tokens.contains { $0.kind == .identifier(interner.intern("x")) })
    }

    @Test
    func adjacentDelimitersNest() throws {
        // `/*/` opens a nested comment, so the outer close comes later.
        let (tokens, diagnostics) = lex("/*/x*/ */y")
        #expect(diagnostics.diagnostics.isEmpty)
        #expect(tokens.contains { $0.kind == .identifier(interner.intern("y")) })
    }

    @Test
    func closeInsideLineCommentIsNotCommentEnd() throws {
        let (tokens, diagnostics) = lex("/* a */ // */ \nx")
        #expect(diagnostics.diagnostics.isEmpty)
        #expect(tokens.contains { $0.kind == .identifier(interner.intern("x")) })
    }

    @Test
    func deeplyNestedCloses() throws {
        let (tokens, diagnostics) = lex("/*/*/*a*/*/*/z*/w")
        #expect(diagnostics.diagnostics.isEmpty)
        #expect(tokens.contains { $0.kind == .identifier(interner.intern("w")) })
    }
}
