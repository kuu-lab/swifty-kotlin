@testable import CompilerCore
import Foundation
import Testing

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
