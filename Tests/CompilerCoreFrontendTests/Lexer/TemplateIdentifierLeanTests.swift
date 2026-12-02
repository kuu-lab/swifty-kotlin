@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

@Suite
struct TemplateIdentifierLeanTests {
    @Test
    func leanUsesTheSwiftLexerScalarRules() throws {
        for byte in UInt8(0) ..< 0x80 {
            let isStart = byte == 0x5F || (0x41 ... 0x5A).contains(byte) || (0x61 ... 0x7A).contains(byte)
            let isContinue = isStart || (0x30 ... 0x39).contains(byte)
            let data = Data([byte])
            #expect(LeanParser.templateIdentifierWidth(in: data, at: 0, mode: .startScalar) == (isStart ? 1 : 0))
            #expect(LeanParser.templateIdentifierWidth(in: data, at: 0, mode: .continuationScalar) == (isContinue ? 1 : 0))
        }

        for scalar in "é漢𐐀\u{0301}٣·😀�".unicodeScalars {
            let data = Data(String(scalar).utf8)
            let width = scalar.utf8.count
            #expect(LeanParser.templateIdentifierWidth(in: data, at: 0, mode: .startScalar)
                == (scalar.properties.isIDStart ? width : 0))
            #expect(LeanParser.templateIdentifierWidth(in: data, at: 0, mode: .continuationScalar)
                == (scalar.properties.isIDContinue ? width : 0))
        }

        let name = "_0é漢𐐀\u{0301}٣·"
        let data = Data((name + "😀x").utf8)
        let width = try #require(LeanParser.templateIdentifierWidth(in: data, at: 0, mode: .name))
        #expect(width == name.utf8.count)
        let longName = Data(repeating: 0x78, count: 100_000)
        #expect(LeanParser.templateIdentifierWidth(in: longName, at: 0, mode: .name) == longName.count)
    }

    @Test
    func swiftFallbackMatchesLeanWidths() throws {
        let inputs: [[UInt8]] = [
            Array("_0é漢𐐀\u{0301}٣·😀x".utf8), Array("\u{0301}a".utf8), Array("9a".utf8), Array("😀".utf8),
            [0xF0, 0x90, 0x24, 0x61], [0xE2, 0x82], [0xC3], [0x61, 0xE2, 0x82, 0x0A], [0x80, 0x61],
        ]
        for input in inputs {
            let data = Data(input)
            let lexer = KotlinLexer(
                file: FileID(rawValue: 0), source: data, interner: StringInterner(), diagnostics: DiagnosticEngine()
            )
            let name = try #require(LeanParser.templateIdentifierWidth(in: data, at: 0, mode: .name))
            #expect(lexer.swiftTemplateIdentifierWidth(at: 0) == name, "\(input)")
            for (isStart, mode) in [(true, LeanParser.TemplateIdentifierScan.startScalar), (false, .continuationScalar)] {
                let lean = try #require(LeanParser.templateIdentifierWidth(in: data, at: 0, mode: mode))
                #expect(lexer.swiftTemplateIdentifierScalarByteLength(at: 0, isStart: isStart) == (lean > 0 ? lean : nil),
                        "\(input) isStart: \(isStart)")
            }
        }
    }

    @Test(arguments: [false, true], [1, 2])
    func stringsKeepTheirTokenKindsAndByteRanges(raw: Bool, dollarCount: Int) {
        let quote = raw ? "\"\"\"" : "\""
        let marker = String(repeating: "$", count: dollarCount)
        let opener = (dollarCount > 1 ? marker : "") + quote
        let source = "\(opener)\(marker)0 \(marker)\u{0301} \(marker)_9é漢𐐀\u{0301}٣·😀\(marker)when\(marker)`x-y`\(quote)"
        let result = lex(source)
        let quoteKind: TokenKind = switch (raw, dollarCount > 1) {
        case (false, false): .stringQuote
        case (true, false): .rawStringQuote
        case (false, true): .multiDollarStringQuote(dollarCount: dollarCount)
        case (true, true): .multiDollarRawStringQuote(dollarCount: dollarCount)
        }

        let tokens: [(TokenKind, String)] = [
            (quoteKind, opener),
            (.stringSegment(result.interner.intern("\(marker)0 \(marker)\u{0301} ")), "\(marker)0 \(marker)\u{0301} "),
            (.templateSimpleNameStart, marker),
            (.identifier(result.interner.intern("_9é漢𐐀\u{0301}٣·")), "_9é漢𐐀\u{0301}٣·"),
            (.stringSegment(result.interner.intern("😀")), "😀"),
            (.templateSimpleNameStart, marker), (.identifier(result.interner.intern("when")), "when"),
            (.templateSimpleNameStart, marker), (.backtickedIdentifier(result.interner.intern("x-y")), "`x-y`"),
            (quoteKind, quote), (.eof, ""),
        ]
        var offset = 0
        let ranges = tokens.map { _, spelling in
            let start = offset
            offset += spelling.utf8.count
            return start ..< offset
        }
        #expect(result.tokens.map(\.kind) == tokens.map(\.0))
        #expect(result.tokens.map { $0.range.start.offset ..< $0.range.end.offset } == ranges)
        #expect(result.diagnostics.diagnostics.isEmpty)
    }

    @Test
    func malformedUTF8PreservesTokenBoundariesAndDiagnostics() {
        let source = Data([0x22, 0x24, 0xF0, 0x90, 0x24, 0x61, 0xE2, 0x82, 0x0A])
        let file = FileID(rawValue: 0)
        let interner = StringInterner()
        let diagnostics = DiagnosticEngine()
        let tokens = KotlinLexer(file: file, source: source, interner: interner, diagnostics: diagnostics).lexAll()

        #expect(tokens.map(\.kind) == [
            .stringQuote, .stringSegment(interner.intern("$�")), .templateSimpleNameStart,
            .identifier(interner.intern("a")), .stringSegment(interner.intern("�\n")), .eof,
        ])
        #expect(tokens.map { $0.range.start.offset ..< $0.range.end.offset } == [
            0 ..< 1, 1 ..< 4, 4 ..< 5, 5 ..< 6, 6 ..< 9, 9 ..< 9,
        ])
        #expect(diagnostics.diagnostics.map(\.code) == ["KSWIFTK-LEX-0004", "KSWIFTK-LEX-0002"])
        #expect(diagnostics.diagnostics.compactMap { $0.primaryRange.map { $0.start.offset ..< $0.end.offset } }
            == [8 ..< 9, 0 ..< 9])
    }
}
