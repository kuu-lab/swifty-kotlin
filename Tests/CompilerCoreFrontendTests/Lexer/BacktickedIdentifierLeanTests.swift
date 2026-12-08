@testable import CompilerCore
import Foundation
import Testing

@Suite
struct BacktickedIdentifierLeanTests {
    private let file = FileID(rawValue: 13)
    private let interner = StringInterner()

    @Test
    func matchesSwiftAtFirstDelimiterAndEOF() throws {
        let source = Data("  `` `two words``é🙂`tail `unterminated\n雪".utf8)
        for bodyStart in [3, 6, 17, 30] {
            try #require(LeanParser.scanBacktickedIdentifier(source, bodyStart) != nil)
        }

        let diagnostics = DiagnosticEngine()
        let tokens = KotlinLexer(file: file, source: source, interner: interner, diagnostics: diagnostics).lexAll()
        #expect(tokens == [
            Token(kind: .backtickedIdentifier(interner.intern("")), range: range(2, 4), leadingTrivia: [.spaces(2)]),
            Token(kind: .backtickedIdentifier(interner.intern("two words")), range: range(5, 16), leadingTrivia: [.spaces(1)]),
            Token(kind: .backtickedIdentifier(interner.intern("é🙂")), range: range(16, 24)),
            Token(kind: .identifier(interner.intern("tail")), range: range(24, 28)),
            Token(kind: .backtickedIdentifier(interner.intern("unterminated\n雪")), range: range(29, 46), leadingTrivia: [.spaces(1)]),
            Token(kind: .eof, range: range(46, 46)),
        ])
        #expect(diagnostics.diagnostics == [unterminatedDiagnostic(range(29, 46))])

        let fallbackDiagnostics = DiagnosticEngine()
        let fallbackTokens = KotlinLexer(
            file: file, source: source, interner: interner, diagnostics: fallbackDiagnostics,
            backtickedIdentifierScanner: { _, _ in nil }
        ).lexAll()
        #expect(fallbackTokens.map(\.kind) == [.eof])
        #expect(fallbackDiagnostics.diagnostics.map(\.code) == ["KSWIFTK-LEX-0008"])
    }

    @Test
    func distinguishesEmptyClosedBodyFromOpeningBacktickAtEOF() throws {
        for (source, needsDiagnostic) in [("``", false), ("`", true)] {
            let bytes = Data(source.utf8)
            let end = bytes.count
            let outcome = try #require(LeanParser.scanBacktickedIdentifier(bytes, 1))
            #expect(outcome.end == end)
            #expect(outcome.needsDiagnostic == needsDiagnostic)

            let diagnostics = DiagnosticEngine()
            let tokens = KotlinLexer(file: file, source: bytes, interner: interner, diagnostics: diagnostics).lexAll()
            #expect(tokens == [
                Token(kind: .backtickedIdentifier(interner.intern("")), range: range(0, end)),
                Token(kind: .eof, range: range(end, end)),
            ])
            #expect(diagnostics.diagnostics == (needsDiagnostic ? [unterminatedDiagnostic(range(0, end))] : []))
        }
    }

    @Test
    func scansOffsetsInBorrowedDataSlice() throws {
        let source = Data("xx`abc`rest".utf8).dropFirst(2)
        let outcome = try #require(LeanParser.scanBacktickedIdentifier(source, 1))
        #expect(outcome.end == 5)
        #expect(!outcome.needsDiagnostic)
    }

    @Test
    func scansLongUnterminatedBodiesWithoutCopyingTheSuffix() throws {
        let source = Data(("`" + String(repeating: "a", count: 16_384)).utf8)
        let outcome = try #require(LeanParser.scanBacktickedIdentifier(source, 1))
        #expect(outcome.end == source.count)
        #expect(outcome.needsDiagnostic)
    }

    private func range(_ start: Int, _ end: Int) -> SourceRange {
        SourceRange(start: SourceLocation(file: file, offset: start), end: SourceLocation(file: file, offset: end))
    }

    private func unterminatedDiagnostic(_ range: SourceRange) -> Diagnostic {
        Diagnostic(
            severity: .error, code: "KSWIFTK-LEX-0002",
            message: "Unterminated backticked identifier.", primaryRange: range, secondaryRanges: []
        )
    }
}
