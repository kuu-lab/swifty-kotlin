@testable import CompilerCore
import Foundation
import Testing

@Suite
struct LexerIdentifierLeanParityTests {
    @Test
    func leanMatchesSwiftForEveryKeywordAndIdentifierExtension() throws {
        let keywords = Keyword.allCases.map(\.rawValue)
        let softKeywords = SoftKeyword.allCases.map(\.rawValue)
        let words = (keywords + softKeywords).flatMap { word in
            [word, "\(word)0", "\(word)_", "\(word)猫", "\(word.dropLast())"]
        }
        let line = words.joined(separator: ";")
        let source = Data("\(line)\n\t\(line)".utf8)

        let result = try compareLexers(source)
        #expect(result.diagnostics.isEmpty)
        let wordTokens = result.tokens.filter { $0.kind != .symbol(.semicolon) && $0.kind != .eof }
        #expect(wordTokens.map { $0.range.end.offset - $0.range.start.offset } == (words + words).map(\.utf8.count))
    }

    @Test
    func leanMatchesSwiftThroughDiagnosticsAndUTF8ByteBoundaries() throws {
        var source = Data("when\u{0000}by\u{0024}猫😀9; café cafe\u{301}; \"\u{0024}when ${by}\"; val".utf8)
        source.append(contentsOf: [0xFF, 0x80])
        source.append(contentsOf: Data(" in!".utf8))
        source.append(contentsOf: Data(String(repeating: "x", count: 65_536).utf8))
        let result = try compareLexers(source)
        #expect(result.diagnostics.map(\.code) == ["KSWIFTK-LEX-0001", "KSWIFTK-LEX-0001"])
        let names = result.interner.snapshotValues().map { Array($0.utf8) }
        #expect(names.contains(Array("café".utf8)))
        #expect(names.contains(Array("cafe\u{301}".utf8)))
        #expect(names.contains(Array("val��".utf8)))
        #expect(result.tokens.last?.range.end.offset == source.count)
        #expect(result.tokens.dropLast().last.map { $0.range.end.offset - $0.range.start.offset } == 65_536)
    }

    private func compareLexers(_ source: Data) throws -> (
        tokens: [Token], interner: StringInterner, diagnostics: [Diagnostic]
    ) {
        let file = FileID(rawValue: 0)
        let probe = Data("when".utf8).withUnsafeBytes { buffer in
            LeanParser.recognizeIdentifier(buffer.bindMemory(to: UInt8.self))
        }
        let encoded = try #require(probe)
        try #require(encoded >> 8 == 4)
        let lean = KotlinLexer(file: file, source: source, interner: StringInterner(), diagnostics: DiagnosticEngine())
        let fallback = KotlinLexer(
            file: file, source: source, interner: StringInterner(), diagnostics: DiagnosticEngine(),
            identifierRecognizer: { _ in nil }
        )
        let tokens = lean.lexAll()
        let diagnostics = lean.diagnostics.diagnostics
        #expect(tokens == fallback.lexAll())
        #expect(diagnostics == fallback.diagnostics.diagnostics)

        let uncached = KotlinLexer(
            file: file, source: source, interner: StringInterner(), diagnostics: DiagnosticEngine()
        )
        var uncachedTokens: [Token] = []
        while uncached.offset < uncached.byteCount() {
            uncached.identifierIDs.removeAll(keepingCapacity: true)
            let trivia = uncached.consumeTrivia()
            uncachedTokens.append(contentsOf: uncached.scanNextTokens(leadingTrivia: trivia))
        }
        uncachedTokens.append(contentsOf: uncached.lexAll())
        #expect(tokens == uncachedTokens)
        #expect(diagnostics == uncached.diagnostics.diagnostics)
        #expect(lean.interner.snapshotValues().map { Array($0.utf8) }
            == fallback.interner.snapshotValues().map { Array($0.utf8) })
        #expect(lean.interner.snapshotValues().map { Array($0.utf8) }
            == uncached.interner.snapshotValues().map { Array($0.utf8) })
        return (tokens, lean.interner, diagnostics)
    }
}
