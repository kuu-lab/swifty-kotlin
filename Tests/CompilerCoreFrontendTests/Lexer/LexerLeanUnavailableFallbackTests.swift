@testable import CompilerCore
import Foundation
import Testing

@Suite
struct LexerLeanUnavailableFallbackTests {
    @Test
    func symbolsFallBackWithoutLexErrorsWhenLeanRecognizerIsUnavailable() {
        let source = "?:: !!isx !!is !!in_ !!in ==="
        let diagnostics = DiagnosticEngine()
        let lexer = KotlinLexer(
            file: FileID(rawValue: 0), source: Data(source.utf8),
            interner: StringInterner(), diagnostics: diagnostics,
            symbolRecognizer: { _, _, _, _, _, _ in nil }
        )
        let tokens = lexer.lexAll()
        let symbolTokens = tokens.filter { if case .symbol = $0.kind { true } else { false } }

        #expect(symbolTokens.map(\.kind) == [
            .symbol(.question), .symbol(.doubleColon), .symbol(.bangBang),
            .symbol(.bang), .symbol(.bang), .symbol(.bangBang),
            .symbol(.bang), .symbol(.bang), .symbol(.tripleEqual),
        ])
        #expect(symbolTokens.map { $0.range.start.offset ..< $0.range.end.offset } == [
            0 ..< 1, 1 ..< 3, 4 ..< 6, 10 ..< 11, 11 ..< 12, 15 ..< 17,
            21 ..< 22, 22 ..< 23, 26 ..< 29,
        ])
        #expect(!diagnostics.hasError)
    }
}
