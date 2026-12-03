@testable import CompilerCore
import Foundation
import Testing

@Suite
struct LexerLeanUnavailableFallbackTests {
    @Test(arguments: ["?:: !!isx !!is !!in_ !!in ===", "\"${+}\"", "$$\"$${+}\""])
    func unavailableSymbolRecognizerReportsLeanDiagnostic(source: String) {
        let diagnostics = DiagnosticEngine()
        let lexer = KotlinLexer(
            file: FileID(rawValue: 0), source: Data(source.utf8),
            interner: StringInterner(), diagnostics: diagnostics,
            symbolRecognizer: { _, _, _, _, _, _ in nil }
        )
        let tokens = lexer.lexAll()
        #expect(tokens.map(\.kind) == [.eof])
        #expect(diagnostics.diagnostics.map(\.code) == ["KSWIFTK-LEX-0008"])
    }
}
