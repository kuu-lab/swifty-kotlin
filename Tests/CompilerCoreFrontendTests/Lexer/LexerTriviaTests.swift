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

@Suite
struct LexerTriviaLeanParityTests {
    @Test(arguments: [
        "", " ", "\t ", "\r", "\n", "\r\n", "#", "#!", "/", "/=", "//", "/*", "/**/",
        "#!/usr/bin/env kotlin\r\nval x = 1", "#!a\rb\nname", " #!late\n/name",
        "// CR stays here\r\nnext", "// first\rstill a comment", "// /* still line trivia\nnext",
        "\rfirst\nsecond\r\nthird\r\r\nfourth", "\t\t \t  name",
        " /* outer /* inner */ tail *//**/next", "first \r\n/* outer /* inner */",
        "\"${  /* block */ 1 // comment\r\n + 2 }\"", " \t // 日本語\r\nβ | /",
        "first // trailing trivia", "first /*/", "first\u{0000}third",
    ])
    func matchesSwiftTriviaScanner(source: String) throws {
        try requireLeanScanner()
        expectParity(Data(source.utf8))
    }

    @Test
    func matchesSwiftForLongTriviaRuns() throws {
        try requireLeanScanner()
        let source = String(repeating: " \t\r\n", count: 1_024)
            + String(repeating: " ", count: 16_384)
            + "//" + String(repeating: "a", count: 16_384) + "\nlast"
        expectParity(Data(source.utf8))
    }

    @Test
    func preservesInvalidUTF8InTheSameRanges() throws {
        try requireLeanScanner()
        expectParity(Data([0x23, 0x21, 0xFF, 0x0A, 0x2F, 0x2F, 0x80, 0x0D, 0x0A, 0x2F, 0x2A, 0xFE]))
    }

    @Test
    func handsOffNestedCommentAtTheOpeningDelimiter() throws {
        let source = Data("/* outer /* inner */ tail */x".utf8)
        let handoff = try #require(LeanParser.scanTrivia(source, at: 0))
        #expect(handoff.kind == .blockComment)
        #expect(handoff.end == 0)
    }

    @Test
    func retainsCommentLineFeedsAndTheFirstToken() throws {
        try requireLeanScanner()
        let prefix = "#!script\r\n \t\t //日本語\r\n/* outer /* nested */ tail */\r"
        let output = lex(Data((prefix + "name").utf8), useLean: true)
        let token = try #require(output.tokens.first)
        #expect(token.leadingTrivia == [
            .shebang("#!script\r"), .newline, .spaces(1), .tabs(2), .spaces(1),
            .lineComment("//日本語\r"), .newline, .blockComment("/* outer /* nested */ tail */"), .newline,
        ])
        #expect(token.range.start.offset == prefix.utf8.count)
        #expect(token.range.end.offset == prefix.utf8.count + 4)
        #expect(output.names == ["name"])
        #expect(output.diagnostics.isEmpty)
    }

    @Test
    func usesOffsetsRelativeToTheBorrowedBuffer() throws {
        let source = Data("prefix#!script\r\n/".utf8).dropFirst(6)
        let shebang = try #require(LeanParser.scanTrivia(source, at: 0))
        #expect(shebang.kind == .shebang)
        #expect(shebang.end == 9)
        let slash = try #require(LeanParser.scanTrivia(source, at: source.count - 1))
        #expect(slash.kind == .stop)
        #expect(slash.end == source.count - 1)
    }

    @Test
    func stopsAtEndOfInput() throws {
        for source in [Data(), Data([0x2F])] {
            let stop = try #require(LeanParser.scanTrivia(source, at: source.count))
            #expect(stop.kind == .stop)
            #expect(stop.end == source.count)
            #expect(LeanParser.scanTrivia(source, at: source.count + 1) == nil)
            #expect(LeanParser.scanTrivia(source, at: -1) == nil)
        }
    }

    private func requireLeanScanner() throws {
        let space = try #require(LeanParser.scanTrivia(Data([0x20]), at: 0))
        #expect(space.kind == .spaces)
        #expect(space.end == 1)
    }

    private func expectParity(_ source: Data) {
        let swift = lex(source, useLean: false)
        let lean = lex(source, useLean: true)
        #expect(lean.tokens == swift.tokens)
        #expect(lean.names == swift.names)
        #expect(lean.diagnostics == swift.diagnostics)
    }

    private func lex(_ source: Data, useLean: Bool) -> (tokens: [Token], names: [String], diagnostics: [Diagnostic]) {
        let interner = StringInterner()
        let diagnostics = DiagnosticEngine()
        let scanner: KotlinLexer.TriviaScanner
        if useLean {
            scanner = LeanParser.scanTrivia
        } else {
            scanner = referenceTrivia
        }
        let tokens = KotlinLexer(
            file: FileID(rawValue: 0), source: source, interner: interner, diagnostics: diagnostics,
            triviaScanner: scanner
        ).lexAll()
        return (tokens, interner.snapshotValues(), diagnostics.diagnostics)
    }
}

private func referenceTrivia(_ source: Data, at start: Int) -> (kind: LeanParser.TriviaKind, end: Int)? {
    let suffix = source[start...]
    switch source[start] {
    case 32, 9:
        return (source[start] == 32 ? .spaces : .tabs, suffix.drop(while: { $0 == source[start] }).startIndex)
    case 13:
        return (.newline, start + (suffix.starts(with: [13, 10]) ? 2 : 1))
    case 10:
        return (.newline, start + 1)
    default:
        if start == 0 && suffix.starts(with: [35, 33]) { return (.shebang, suffix.firstIndex(of: 10) ?? source.endIndex) }
        if suffix.starts(with: [47, 47]) { return (.lineComment, suffix.firstIndex(of: 10) ?? source.endIndex) }
        if suffix.starts(with: [47, 42]) { return (.blockComment, start) }
        return (.stop, start)
    }
}

@Suite
struct UnicodeByteScanLeanTests {
    @Test
    func unicodeEscapeScansMatchThePreviousSwiftImplementation() {
        let inputs: [[UInt8]] = [
            [],
            [0x75],
            [0x75, 0x30, 0x30, 0x34],
            [0x75, 0x30, 0x30, 0x34, 0x31],
            [0x75, 0x44, 0x38, 0x30, 0x30],
            [0x75, 0x46, 0x46, 0x46, 0x46],
            [0x75, 0x30, 0x47, 0x34, 0x31],
            [0x75, 0x30, 0x34, 0x31, 0x78],
            [0x76, 0x30, 0x30, 0x34, 0x31],
        ]

        for input in inputs {
            let actual: ByteScan?
            switch LeanParser.scanUnicodeEscape(makeSlice(input, maximumCount: 5)) {
            case let .success(scan):
                actual = ByteScan(scalar: scan.scalar, length: scan.length)
            case .invalidInput:
                actual = nil
            case .unavailable:
                Issue.record("Lean Unicode escape scanner is unavailable.")
                actual = nil
            }
            #expect(actual == referenceUnicodeEscape(input))
        }
    }

    @Test
    func utf8ScalarScansMatchThePreviousSwiftImplementation() {
        let inputs: [[UInt8]] = [
            [],
            [0x00],
            [0x7F],
            [0x80],
            [0xC0, 0x80],
            [0xC2],
            [0xC2, 0xA2],
            [0xDF, 0xBF],
            [0xE0, 0x80, 0x80],
            [0xE2, 0x82],
            [0xE2, 0x82, 0xAC],
            [0xED, 0x9F, 0xBF],
            [0xED, 0xA0, 0x80],
            [0xF0, 0x80, 0x80, 0x80],
            [0xF0, 0x9F, 0x98, 0x80],
            [0xF4, 0x8F, 0xBF, 0xBF],
            [0xF4, 0x90, 0x80, 0x80],
            [0xF5, 0x80, 0x80, 0x80],
            [0xE2, 0x82, 0x28],
        ]

        for input in inputs {
            let actual: ByteScan?
            switch LeanParser.scanUTF8Scalar(makeSlice(input, maximumCount: 4)) {
            case let .success(scan):
                actual = ByteScan(scalar: scan.scalar, length: scan.length)
            case .invalidInput:
                actual = nil
            case .unavailable:
                Issue.record("Lean UTF-8 scalar scanner is unavailable.")
                actual = nil
            }
            #expect(actual == referenceUTF8Scalar(input))
        }
    }

    @Test
    func unavailableScannersAreDistinctFromInvalidInput() {
        #expect(isUnavailable(LeanParser.decodeUnicodeEscapeScanResult(nil)))
        #expect(isUnavailable(LeanParser.decodeUnicodeEscapeScanResult(UInt64.max)))
        #expect(isInvalidInput(LeanParser.decodeUnicodeEscapeScanResult(0)))
        #expect(isUnavailable(LeanParser.decodeUTF8ScalarScanResult(nil)))
        #expect(isUnavailable(LeanParser.decodeUTF8ScalarScanResult(UInt64.max)))
        #expect(isInvalidInput(LeanParser.decodeUTF8ScalarScanResult(0)))
    }

    @Test
    func characterLiteralValuesRangesAndDiagnosticsRemainStable() {
        let escapedSurrogate = lexBytes([0x27, 0x5C, 0x75, 0x44, 0x38, 0x30, 0x30, 0x27])
        #expect(escapedSurrogate.tokens.map(\.kind) == [.charLiteral(0xD800), .eof])
        #expect(escapedSurrogate.tokens[0].range.start.offset == 0)
        #expect(escapedSurrogate.tokens[0].range.end.offset == 8)
        #expect(escapedSurrogate.diagnostics.isEmpty)

        let shortEscape = lexBytes([0x27, 0x5C, 0x75, 0x31, 0x27])
        #expect(shortEscape.tokens.map(\.kind) == [.charLiteral(0), .eof])
        #expect(shortEscape.tokens[0].range.start.offset == 0)
        #expect(shortEscape.tokens[0].range.end.offset == 5)
        #expect(shortEscape.diagnostics.map(\.code) == ["KSWIFTK-LEX-0003"])
        #expect(shortEscape.diagnostics[0].primaryRange?.start.offset == 1)
        #expect(shortEscape.diagnostics[0].primaryRange?.end.offset == 5)

        let nonHexEscape = lexBytes([0x27, 0x5C, 0x75, 0x31, 0x32, 0x47, 0x34, 0x27])
        #expect(nonHexEscape.tokens.map(\.kind) == [.charLiteral(0), .eof])
        #expect(nonHexEscape.tokens[0].range.start.offset == 0)
        #expect(nonHexEscape.tokens[0].range.end.offset == 8)
        #expect(nonHexEscape.diagnostics.map(\.code) == ["KSWIFTK-LEX-0003"])
        #expect(nonHexEscape.diagnostics[0].primaryRange?.start.offset == 1)
        #expect(nonHexEscape.diagnostics[0].primaryRange?.end.offset == 7)

        let utf8Surrogate = lexBytes([0x27, 0xED, 0xA0, 0x80, 0x27])
        #expect(utf8Surrogate.tokens.map(\.kind) == [.charLiteral(0), .eof])
        #expect(utf8Surrogate.tokens[0].range.start.offset == 0)
        #expect(utf8Surrogate.tokens[0].range.end.offset == 5)
        #expect(utf8Surrogate.diagnostics.map(\.code) == ["KSWIFTK-LEX-0003"])
        #expect(utf8Surrogate.diagnostics[0].message == "Invalid UTF-8 sequence in character literal.")
        #expect(utf8Surrogate.diagnostics[0].primaryRange?.start.offset == 1)
        #expect(utf8Surrogate.diagnostics[0].primaryRange?.end.offset == 2)

        let truncatedUTF8 = lexBytes([0x27, 0xE2, 0x82, 0x27])
        #expect(truncatedUTF8.tokens.map(\.kind) == [.charLiteral(0), .eof])
        #expect(truncatedUTF8.tokens[0].range.start.offset == 0)
        #expect(truncatedUTF8.tokens[0].range.end.offset == 4)
        #expect(truncatedUTF8.diagnostics.map(\.code) == ["KSWIFTK-LEX-0003"])
        #expect(truncatedUTF8.diagnostics[0].primaryRange?.start.offset == 1)
        #expect(truncatedUTF8.diagnostics[0].primaryRange?.end.offset == 2)

        let stringShortEscape = lexBytes([0x22, 0x5C, 0x75, 0x31, 0x32, 0x22])
        #expect(stringShortEscape.diagnostics.map(\.code) == ["KSWIFTK-LEX-0003"])
        #expect(stringShortEscape.diagnostics[0].message == "Invalid unicode escape sequence in string literal.")
        #expect(stringShortEscape.diagnostics[0].primaryRange?.start.offset == 1)
        #expect(stringShortEscape.diagnostics[0].primaryRange?.end.offset == 6)
    }

    @Test
    func hotPathTimingsIncludeByteSliceAndResultConversions() {
        let iterations = 20_000
        let unicodeSource = Data([0x27, 0x5C, 0x75, 0x30, 0x30, 0x34, 0x31, 0x27])
        let asciiUTF8Source = Data([0x27, 0x41, 0x27])
        let utf8Source = Data([0x27, 0xE2, 0x82, 0xAC, 0x27])
        let unicodeLexer = makeLexer(unicodeSource)
        let asciiUTF8Lexer = makeLexer(asciiUTF8Source)
        let utf8Lexer = makeLexer(utf8Source)

        _ = unicodeLexer.scanUnicodeEscape(escapeStart: 2)
        _ = asciiUTF8Lexer.scanCharLiteral(leadingTrivia: [], start: 0)
        _ = utf8Lexer.scanCharLiteral(leadingTrivia: [], start: 0)

        var swiftUnicodeChecksum: UInt64 = 0
        let swiftUnicodeStart = ContinuousClock.now
        for _ in 0 ..< iterations {
            swiftUnicodeChecksum &+= UInt64(referenceUnicodeEscape(unicodeSource, at: 2)?.scalar ?? 0)
        }
        let swiftUnicodeTime = ContinuousClock.now - swiftUnicodeStart

        var leanUnicodeChecksum: UInt64 = 0
        let leanUnicodeStart = ContinuousClock.now
        for _ in 0 ..< iterations {
            if case let .success(scan) = unicodeLexer.scanUnicodeEscape(escapeStart: 2) {
                leanUnicodeChecksum &+= UInt64(scan.scalar)
            }
        }
        let leanUnicodeTime = ContinuousClock.now - leanUnicodeStart

        var swiftUTF8Checksum: UInt64 = 0
        let swiftUTF8Start = ContinuousClock.now
        for _ in 0 ..< iterations {
            swiftUTF8Checksum &+= UInt64(referenceUTF8Scalar(utf8Source, at: 1)?.scalar ?? 0)
        }
        let swiftUTF8Time = ContinuousClock.now - swiftUTF8Start

        var swiftASCIIUTF8Checksum: UInt64 = 0
        let swiftASCIIUTF8Start = ContinuousClock.now
        for _ in 0 ..< iterations {
            swiftASCIIUTF8Checksum &+= UInt64(referenceUTF8Scalar(asciiUTF8Source, at: 1)?.scalar ?? 0)
        }
        let swiftASCIIUTF8Time = ContinuousClock.now - swiftASCIIUTF8Start

        var productionASCIIUTF8Checksum: UInt64 = 0
        let productionASCIIUTF8Start = ContinuousClock.now
        for _ in 0 ..< iterations {
            asciiUTF8Lexer.offset = 0
            if case let .charLiteral(value) = asciiUTF8Lexer.scanCharLiteral(leadingTrivia: [], start: 0).kind {
                productionASCIIUTF8Checksum &+= UInt64(value)
            }
        }
        let productionASCIIUTF8Time = ContinuousClock.now - productionASCIIUTF8Start

        var leanUTF8Checksum: UInt64 = 0
        let leanUTF8Start = ContinuousClock.now
        for _ in 0 ..< iterations {
            utf8Lexer.offset = 0
            if case let .charLiteral(value) = utf8Lexer.scanCharLiteral(leadingTrivia: [], start: 0).kind {
                leanUTF8Checksum &+= UInt64(value)
            }
        }
        let leanUTF8Time = ContinuousClock.now - leanUTF8Start

        #expect(leanUnicodeChecksum == swiftUnicodeChecksum)
        #expect(productionASCIIUTF8Checksum == swiftASCIIUTF8Checksum)
        #expect(leanUTF8Checksum == swiftUTF8Checksum)
        print("Unicode escape Swift: \(nanoseconds(swiftUnicodeTime) / Double(iterations)) ns/call; Lean bridge: \(nanoseconds(leanUnicodeTime) / Double(iterations)) ns/call")
        print("UTF-8 ASCII Swift baseline: \(nanoseconds(swiftASCIIUTF8Time) / Double(iterations)) ns/call; Char lexer: \(nanoseconds(productionASCIIUTF8Time) / Double(iterations)) ns/call")
        print("UTF-8 multibyte Swift baseline: \(nanoseconds(swiftUTF8Time) / Double(iterations)) ns/call; Char lexer: \(nanoseconds(leanUTF8Time) / Double(iterations)) ns/call")
    }
}

private struct ByteScan: Equatable {
    let scalar: UInt32
    let length: Int
}

private struct LexerRun {
    let tokens: [Token]
    let diagnostics: [Diagnostic]
}

private func makeSlice(_ bytes: [UInt8], maximumCount: Int) -> LeanLexerByteSlice {
    let prefix = Array(bytes.prefix(maximumCount))
    func byte(_ index: Int) -> UInt8 {
        prefix.indices.contains(index) ? prefix[index] : 0
    }
    return LeanLexerByteSlice(
        count: UInt8(prefix.count),
        first: byte(0),
        second: byte(1),
        third: byte(2),
        fourth: byte(3),
        fifth: byte(4)
    )
}

private func lexBytes(_ bytes: [UInt8]) -> LexerRun {
    let source = Data(bytes)
    let sourceManager = SourceManager()
    let file = sourceManager.addFile(path: "KUU-4808.kt", contents: source)
    let diagnostics = DiagnosticEngine()
    let lexer = KotlinLexer(file: file, source: source, interner: StringInterner(), diagnostics: diagnostics)
    return LexerRun(tokens: lexer.lexAll(), diagnostics: diagnostics.diagnostics)
}

private func makeLexer(_ source: Data) -> KotlinLexer {
    let sourceManager = SourceManager()
    let file = sourceManager.addFile(path: "KUU-4808-benchmark.kt", contents: source)
    return KotlinLexer(file: file, source: source, interner: StringInterner(), diagnostics: DiagnosticEngine())
}

private func nanoseconds(_ duration: Duration) -> Double {
    let components = duration.components
    return Double(components.seconds) * 1_000_000_000 + Double(components.attoseconds) / 1_000_000_000
}

private func isUnavailable<Value>(_ result: LeanByteScanResult<Value>) -> Bool {
    if case .unavailable = result { return true }
    return false
}

private func isInvalidInput<Value>(_ result: LeanByteScanResult<Value>) -> Bool {
    if case .invalidInput = result { return true }
    return false
}

private func referenceUnicodeEscape(_ bytes: [UInt8]) -> ByteScan? {
    guard bytes.count >= 5, bytes[0] == 0x75 else { return nil }
    let digits = bytes[1 ..< 5].compactMap(referenceHexDigit)
    guard digits.count == 4 else { return nil }
    let scalar = UInt32((digits[0] << 12) + (digits[1] << 8) + (digits[2] << 4) + digits[3])
    return ByteScan(scalar: scalar, length: 5)
}

private func referenceUnicodeEscape(_ source: Data, at start: Int) -> ByteScan? {
    guard start >= 0, start < source.count, sourceByte(source, at: start) == 0x75,
          start + 4 < source.count else {
        return nil
    }
    let raw = source.withUnsafeBytes { buffer in
        Array(buffer[(start + 1) ..< (start + 5)])
    }
    let digits = raw.compactMap(referenceHexDigit)
    guard digits.count == 4 else { return nil }
    let scalar = UInt32((digits[0] << 12) + (digits[1] << 8) + (digits[2] << 4) + digits[3])
    return ByteScan(scalar: scalar, length: 5)
}

private func referenceHexDigit(_ byte: UInt8) -> Int? {
    switch byte {
    case 0x30 ... 0x39: Int(byte - 0x30)
    case 0x41 ... 0x46: Int(byte - 0x37)
    case 0x61 ... 0x66: Int(byte - 0x57)
    default: nil
    }
}

private func referenceUTF8Scalar(_ bytes: [UInt8]) -> ByteScan? {
    guard let leading = bytes.first else { return nil }
    if leading < 0x80 {
        return ByteScan(scalar: UInt32(leading), length: 1)
    }

    let length: Int
    var scalar: UInt32
    switch leading {
    case 0xC2 ... 0xDF:
        length = 2
        scalar = UInt32(leading & 0x1F)
    case 0xE0 ... 0xEF:
        length = 3
        scalar = UInt32(leading & 0x0F)
    case 0xF0 ... 0xF4:
        length = 4
        scalar = UInt32(leading & 0x07)
    default:
        return nil
    }

    guard bytes.count >= length else { return nil }
    for index in 1 ..< length {
        let next = bytes[index]
        guard next & 0xC0 == 0x80 else { return nil }
        scalar = (scalar << 6) | UInt32(next & 0x3F)
    }

    if length == 2, scalar < 0x80 { return nil }
    if length == 3, scalar < 0x800 { return nil }
    if length == 4, scalar < 0x10000 { return nil }
    if scalar > 0x10FFFF || (0xD800 ... 0xDFFF).contains(scalar) { return nil }
    return ByteScan(scalar: scalar, length: length)
}

private func referenceUTF8Scalar(_ source: Data, at start: Int) -> ByteScan? {
    guard start >= 0, start < source.count else { return nil }
    let leading = sourceByte(source, at: start)
    if leading < 0x80 {
        return ByteScan(scalar: UInt32(leading), length: 1)
    }

    let length: Int
    var scalar: UInt32
    switch leading {
    case 0xC2 ... 0xDF:
        length = 2
        scalar = UInt32(leading & 0x1F)
    case 0xE0 ... 0xEF:
        length = 3
        scalar = UInt32(leading & 0x0F)
    case 0xF0 ... 0xF4:
        length = 4
        scalar = UInt32(leading & 0x07)
    default:
        return nil
    }

    guard start + length <= source.count else { return nil }
    for index in 1 ..< length {
        let next = sourceByte(source, at: start + index)
        guard (next & 0xC0) == 0x80 else { return nil }
        scalar = (scalar << 6) | UInt32(next & 0x3F)
    }

    if length == 2, scalar < 0x80 { return nil }
    if length == 3, scalar < 0x800 { return nil }
    if length == 4, scalar < 0x10000 { return nil }
    if scalar > 0x10FFFF || (0xD800 ... 0xDFFF).contains(scalar) { return nil }
    return ByteScan(scalar: scalar, length: length)
}

private func sourceByte(_ source: Data, at index: Int) -> UInt8 {
    source.withUnsafeBytes { buffer in
        guard index >= 0, index < buffer.count else { return 0 }
        return buffer[index]
    }
}
