import Foundation
import RuntimeABI

// MARK: - SourceScanSupport

extension LeanParser {
    private static let scanBalancedDelimiterEntry = featureSymbol("kswiftk_lean_parser_scan_balanced_delimiter", as: ScanBalancedDelimiter.self)

    private typealias ScanBalancedDelimiter = @convention(c) (
        UnsafeMutableRawPointer, ReadToken, Int, Int, UInt8, UInt8
    ) -> UInt64

    static let readBalancedDelimiterToken: ReadToken = { state, index in
        let tokens = state.assumingMemoryBound(to: UnsafeBufferPointer<Token>.self).pointee
        guard tokens.indices.contains(index) else { return TokenCode.eof.rawValue }
        return tokenCode(tokens[index].kind).rawValue
    }

    enum BalancedDelimiterScan: Equatable {
        case missingOpen
        case matched(closeIndex: Int)
        case exhausted(endIndex: Int)
    }

    static func scanBalancedDelimiter(
        in tokens: [Token], from startIndex: Int, open: TokenKind, close: TokenKind,
        diagnostics: DiagnosticEngine?
    ) -> BalancedDelimiterScan? {
        guard startIndex >= 0, startIndex <= tokens.endIndex else { return .missingOpen }
        guard let scanBalancedDelimiterCall = scanBalancedDelimiterEntry else {
            reportUnavailable(diagnostics, at: tokens.indices.contains(startIndex) ? tokens[startIndex].range : nil)
            return nil
        }
        let result = tokens.withUnsafeBufferPointer { buffer in
            withUnsafePointer(to: buffer) { state in
                scanBalancedDelimiterCall(
                    UnsafeMutableRawPointer(mutating: state), readBalancedDelimiterToken,
                    buffer.count, startIndex,
                    UInt8(tokenCode(open).rawValue), UInt8(tokenCode(close).rawValue)
                )
            }
        }
        guard result != UInt64.max,
              let endIndex = Int(exactly: result >> 2)
        else {
            reportUnavailable(diagnostics, at: tokens.indices.contains(startIndex) ? tokens[startIndex].range : nil)
            return nil
        }
        switch result & 3 {
        case 0 where result == 0:
            return .missingOpen
        case 1 where tokens.indices.contains(endIndex) && tokens[endIndex].kind == close:
            return .matched(closeIndex: endIndex)
        case 2 where endIndex == tokens.endIndex:
            return .exhausted(endIndex: endIndex)
        default:
            reportUnavailable(diagnostics, at: tokens.indices.contains(startIndex) ? tokens[startIndex].range : nil)
            return nil
        }
    }

    private static let contextParameterFunctionOffsetEntry = featureSymbol(
        "kswiftk_lean_parser_context_parameter_function_offset", as: ContextParameterFunctionOffset.self
    )

    private typealias ContextParameterFunctionOffset = @convention(c) (
        UnsafeMutableRawPointer, ReadToken, Int
    ) -> UInt64

    static func contextParameterFunctionOffset(
        in tokens: ArraySlice<Token>, diagnostics: DiagnosticEngine?
    ) -> Int? {
        guard let scan = contextParameterFunctionOffsetEntry else {
            reportUnavailable(diagnostics, at: tokens.first?.range)
            return nil
        }
        let result = tokens.withUnsafeBufferPointer { buffer in
            withUnsafePointer(to: buffer) { state in
                scan(UnsafeMutableRawPointer(mutating: state), readBalancedDelimiterToken, buffer.count)
            }
        }
        if result == 0 { return nil }
        guard let offset = Int(exactly: result), offset < tokens.count else {
            reportUnavailable(diagnostics, at: tokens.first?.range)
            return nil
        }
        return offset
    }
}

extension LeanParser {
    private typealias ScanBacktickedIdentifier = @convention(c) (UnsafeRawPointer?, Int, Int) -> UInt64

    private static let scanBacktickedIdentifierEntry = featureSymbol(
        "kswiftk_lean_parser_backticked_identifier_scan", as: ScanBacktickedIdentifier.self
    )

    static func scanBacktickedIdentifier(_ source: Data, _ bodyStart: Int) -> (end: Int, needsDiagnostic: Bool)? {
        guard let scan = scanBacktickedIdentifierEntry,
              bodyStart > 0, bodyStart <= source.count, source.count < Int.max else { return nil }
        let encoded = source.withUnsafeBytes { buffer in
            scan(buffer.baseAddress, buffer.count, bodyStart)
        }
        guard encoded != UInt64.max else { return nil }
        let end = Int(encoded >> 1)
        let needsDiagnostic = (encoded & 1) != 0
        if needsDiagnostic {
            guard end == source.count else { return nil }
        } else {
            guard bodyStart < end, end <= source.count else { return nil }
        }
        return (end, needsDiagnostic)
    }
}

struct BlockCommentScanOutcome {
    let terminated: Bool
    let consumed: Int
}

extension LeanParser {
    static func blockCommentScan(_ input: [UInt64]) -> BlockCommentScanOutcome? {
        guard !input.isEmpty else { return nil }
        guard let result = runScan(BlockCommentScanInput(
            bytes: input.dropFirst().map { UInt8(truncatingIfNeeded: $0) }
        )) else { return nil }
        return BlockCommentScanOutcome(terminated: result.terminated, consumed: Int(result.consumed))
    }
}

extension LeanParser {
    private static let braceBodyEntry = featureSymbol(
        "kswiftk_lean_parser_brace_body", as: ScanBraceBody.self
    )

    private typealias ScanBraceBody = @convention(c) (
        UnsafeMutableRawPointer, ReadToken, Int, Int, Int
    ) -> UInt64

    private static let readBraceBodyToken: ReadToken = { state, index in
        let reader = state.assumingMemoryBound(to: UnsafeBufferPointer<Token>.self).pointee
        guard index >= 0, index < reader.count else {
            return TokenCode.eof.rawValue
        }
        return tokenCode(reader[index].kind).rawValue
    }

    /// Scans a brace body whose opening brace is the first token of `tokens`.
    /// Returns the body end, the cursor after the scan (rewound to the opening
    /// when `rewindIfUnclosed` and the body never closes), and whether the
    /// braces balanced.
    static func scanBraceBody(
        _ tokens: ArraySlice<Token>, rewindIfUnclosed: Bool, diagnostics: DiagnosticEngine?
    ) -> (bodyEnd: Int, cursor: Int, balanced: Bool)? {
        guard let scanCall = braceBodyEntry else {
            reportUnavailable(diagnostics, at: tokens.first?.range)
            return nil
        }
        let result = tokens.withUnsafeBufferPointer { buffer in
            withUnsafePointer(to: buffer) { state in
                scanCall(
                    UnsafeMutableRawPointer(mutating: state), readBraceBodyToken,
                    buffer.count, 0, rewindIfUnclosed ? 1 : 0
                )
            }
        }
        guard result > 0, result != UInt.max else {
            reportUnavailable(diagnostics, at: tokens.first?.range)
            return nil
        }
        let packed = result - 1
        let offset = Int(packed >> 2)
        let action = packed & 3
        guard offset > 0, offset <= tokens.count, action <= 2, action != 1 || offset < tokens.count else {
            reportUnavailable(diagnostics, at: tokens.first?.range)
            return nil
        }
        let bodyEnd = tokens.startIndex + offset
        let cursor = action == 2 ? tokens.startIndex : bodyEnd + (action == 1 ? 1 : 0)
        return (bodyEnd, cursor, action == 1)
    }
}

extension LeanParser {
    private static let scanBracketLiteralEntry = featureSymbol(
        "kswiftk_lean_parser_scan_bracket_literal", as: ScanBracketLiteral.self
    )

    private typealias ParseBracketElement = @convention(c) (UnsafeMutableRawPointer, Int) -> UInt64
    private typealias ScanBracketLiteral = @convention(c) (
        UnsafeMutableRawPointer, ReadToken, ParseBracketElement, Int, Int
    ) -> UInt64

    private final class BracketLiteralState {
        let parser: BuildASTPhase.ExpressionParser
        var arguments: [CallArgument] = []

        init(parser: BuildASTPhase.ExpressionParser) {
            self.parser = parser
        }
    }

    private static let readBracketToken: ReadToken = { state, index in
        let literal = Unmanaged<BracketLiteralState>.fromOpaque(state).takeUnretainedValue()
        guard literal.parser.tokens.indices.contains(index) else { return TokenCode.eof.rawValue }
        return tokenCode(literal.parser.tokens[index].kind).rawValue
    }

    private static let parseBracketElement: ParseBracketElement = { state, index in
        let literal = Unmanaged<BracketLiteralState>.fromOpaque(state).takeUnretainedValue()
        let parser = literal.parser
        guard index >= parser.tokens.startIndex, index <= parser.tokens.endIndex else {
            return UInt64(max(index, 0)) << 1
        }
        parser.index = index
        guard let expression = parser.parseExpression(minPrecedence: 0),
              let endIndex = UInt64(exactly: parser.index), endIndex <= UInt64.max >> 1
        else {
            return UInt64(max(parser.index, 0)) << 1
        }
        literal.arguments.append(CallArgument(expr: expression))
        return (endIndex << 1) | 1
    }

    /// Scans a bracket literal by driving element parsing from Lean: the scan
    /// decides where elements start, when commas continue, and when the
    /// closing bracket accepts, while each element is parsed by the Swift
    /// expression parser through a callback.
    static func scanBracketLiteral(
        _ parser: BuildASTPhase.ExpressionParser
    ) -> (accepted: Bool, arguments: [CallArgument])? {
        guard let scanBracketLiteralCall = scanBracketLiteralEntry else {
            reportUnavailable(parser.diagnostics, at: parser.current()?.range)
            return nil
        }
        let state = BracketLiteralState(parser: parser)
        let start = parser.index
        let count = parser.tokens.endIndex
        let result = withExtendedLifetime(state) {
            scanBracketLiteralCall(
                Unmanaged.passUnretained(state).toOpaque(), readBracketToken, parseBracketElement,
                count, start
            )
        }
        guard result != UInt64.max,
              let consumed = Int(exactly: result >> 1)
        else {
            reportUnavailable(parser.diagnostics, at: parser.current()?.range)
            return nil
        }
        let (endIndex, overflow) = start.addingReportingOverflow(consumed)
        guard !overflow, endIndex >= start, endIndex <= parser.tokens.endIndex else {
            reportUnavailable(parser.diagnostics, at: parser.current()?.range)
            return nil
        }
        parser.index = endIndex
        return (result & 1 != 0, state.arguments)
    }
}

extension LeanParser {
    enum CharacterLiteralProblem: UInt64 {
        case unterminated = 1
        case empty = 2
        case incompleteEscape = 3
        case invalidEscape = 4
        case invalidUnicode = 5
        case invalidUTF8 = 6
        case nonBMP = 7
        case surplus = 8
    }

    struct CharacterLiteralScan {
        let value: UInt32
        let tokenEnd: Int
        let cursor: Int
        let diagnostics: [(problem: CharacterLiteralProblem, start: Int, end: Int)]
    }

    private typealias ScanCharacterLiteral = @convention(c) (
        UnsafeRawPointer, Int, Int, UnsafeMutablePointer<UInt64>, Int
    ) -> UInt64

    private static let scanCharacterLiteralEntry = featureSymbol(
        "kswiftk_lean_parser_char_literal_scan", as: ScanCharacterLiteral.self
    )

    static func scanCharacterLiteral(_ bytes: Data, at start: Int) -> CharacterLiteralScan? {
        guard let scan = scanCharacterLiteralEntry, start >= 0, start < bytes.count else { return nil }
        return bytes.withUnsafeBytes { buffer in
            guard let base = buffer.baseAddress else { return nil }
            // Three result words followed by up to two ordered (problem, start, end) triples.
            return withUnsafeTemporaryAllocation(of: UInt64.self, capacity: 9) { output in
                guard let result = output.baseAddress else { return nil }
                let written = scan(base, buffer.count, start, result, output.count)
                guard (3 ... 9).contains(written), written.isMultiple(of: 3),
                      let value = UInt16(exactly: result[0]),
                      result[2] > UInt64(start), result[2] <= result[1], result[1] <= UInt64(buffer.count)
                else { return nil }

                var diagnostics: [(CharacterLiteralProblem, Int, Int)] = []
                for index in stride(from: 3, to: Int(written), by: 3) {
                    guard let problem = CharacterLiteralProblem(rawValue: result[index]),
                          result[index + 1] >= UInt64(start),
                          result[index + 1] <= result[index + 2],
                          result[index + 2] <= UInt64(buffer.count)
                    else { return nil }
                    diagnostics.append((problem, Int(result[index + 1]), Int(result[index + 2])))
                }
                return CharacterLiteralScan(
                    value: UInt32(value), tokenEnd: Int(result[1]), cursor: Int(result[2]), diagnostics: diagnostics
                )
            }
        }
    }
}

struct LeanLexerByteSlice {
    let count: UInt8
    let first: UInt8
    let second: UInt8
    let third: UInt8
    let fourth: UInt8
    let fifth: UInt8

    static let empty = LeanLexerByteSlice(count: 0, first: 0, second: 0, third: 0, fourth: 0, fifth: 0)
}

enum LeanByteScanResult<Value> {
    case success(Value)
    case invalidInput
    case unavailable
}

extension LeanParser {
    private typealias ScanUnicodeEscape = @convention(c) (UInt8, UInt8, UInt8, UInt8, UInt8, UInt8) -> UInt64
    private typealias ScanUTF8Scalar = @convention(c) (UInt8, UInt8, UInt8, UInt8, UInt8, UInt8) -> UInt64

    private static let scanUnicodeEscapeEntry = featureSymbol(
        "kswiftk_lean_parser_scan_unicode_escape", as: ScanUnicodeEscape.self
    )
    private static let scanUTF8ScalarEntry = featureSymbol(
        "kswiftk_lean_parser_scan_utf8_scalar", as: ScanUTF8Scalar.self
    )

    static func scanUnicodeEscape(_ input: LeanLexerByteSlice) -> LeanByteScanResult<(scalar: UInt32, length: Int)> {
        guard let scan = scanUnicodeEscapeEntry else { return decodeUnicodeEscapeScanResult(nil) }
        let result = scan(input.count, input.first, input.second, input.third, input.fourth, input.fifth)
        return decodeUnicodeEscapeScanResult(result)
    }

    static func decodeUnicodeEscapeScanResult(
        _ result: UInt64?
    ) -> LeanByteScanResult<(scalar: UInt32, length: Int)> {
        guard let result, result != UInt64.max else { return .unavailable }
        guard result != 0 else { return .invalidInput }
        let length = Int(result & 7)
        guard length == 5 else { return .unavailable }
        return .success((scalar: UInt32(result >> 3), length: length))
    }

    static func scanUTF8Scalar(_ input: LeanLexerByteSlice) -> LeanByteScanResult<(scalar: UInt32, length: Int)> {
        guard let scan = scanUTF8ScalarEntry else { return decodeUTF8ScalarScanResult(nil) }
        let result = scan(input.count, input.first, input.second, input.third, input.fourth, input.fifth)
        return decodeUTF8ScalarScanResult(result)
    }

    static func decodeUTF8ScalarScanResult(
        _ result: UInt64?
    ) -> LeanByteScanResult<(scalar: UInt32, length: Int)> {
        guard let result, result != UInt64.max else { return .unavailable }
        guard result != 0 else { return .invalidInput }
        let length = Int(result & 7)
        guard (1 ... 4).contains(length) else { return .unavailable }
        return .success((scalar: UInt32(result >> 3), length: length))
    }
}

extension LeanParser {
    private typealias TriviaScan = @convention(c) (UnsafePointer<UInt8>?, Int, Int) -> UInt64

    private static let triviaScan = featureSymbol("kswiftk_lean_parser_lexer_trivia", as: TriviaScan.self)

    enum TriviaKind: UInt8 {
        case stop = 0
        case spaces = 1
        case tabs = 2
        case newline = 3
        case shebang = 4
        case lineComment = 5
        case blockComment = 6
    }

    static func scanTrivia(_ source: Data, at start: Int) -> (kind: TriviaKind, end: Int)? {
        guard let triviaScan, start >= 0, start <= source.count else { return nil }
        let encoded = source.withUnsafeBytes {
            triviaScan($0.bindMemory(to: UInt8.self).baseAddress, $0.count, start)
        }
        guard let kind = TriviaKind(rawValue: UInt8(encoded & 7)) else { return nil }
        let end = Int(encoded >> 3)
        switch kind {
        case .stop, .blockComment:
            guard end == start else { return nil }
        default:
            guard start < end, end <= source.count else { return nil }
        }
        return (kind, end)
    }
}

extension LeanParser {
    private static let multiDollarInterpolationEntry = featureSymbol("kswiftk_lean_parser_multi_dollar_interpolation", as: MultiDollarInterpolation.self)

    private typealias MultiDollarInterpolation = @convention(c) (UInt, UInt, UInt8) -> UInt64

    enum MultiDollarInterpolationKind {
        case literal
        case expression
        case simpleName
    }

    struct MultiDollarInterpolationDecision {
        let kind: MultiDollarInterpolationKind
        let literalDollars: Int
        let consumedLength: Int
    }

    static func multiDollarInterpolation(
        requiredWidth: Int, consecutiveDollars: Int, followingByteKind: UInt8
    ) -> MultiDollarInterpolationDecision? {
        guard let multiDollarInterpolationCall = multiDollarInterpolationEntry,
              let required = UInt(exactly: requiredWidth),
              let runLength = UInt(exactly: consecutiveDollars)
        else {
            return nil
        }

        let packed = multiDollarInterpolationCall(required, runLength, followingByteKind)
        guard let literalDollars = Int(exactly: packed >> 2) else {
            return nil
        }
        let kind: MultiDollarInterpolationKind
        switch packed & 3 {
        case 0: kind = .literal
        case 1: kind = .expression
        case 2: kind = .simpleName
        default: return nil
        }
        let consumedLength: Int
        switch kind {
        case .expression: consumedLength = consecutiveDollars + 1
        case .literal, .simpleName: consumedLength = consecutiveDollars
        }
        return MultiDollarInterpolationDecision(
            kind: kind,
            literalDollars: literalDollars,
            consumedLength: consumedLength
        )
    }
}

extension LeanParser {
    private typealias ScanNumericHeader = @convention(c) (UnsafeRawPointer, Int, Int, Int) -> UInt64
    private typealias ScanNumericDiag = @convention(c) (UnsafeRawPointer, Int, Int, Int, Int) -> UInt64

    private static let scanNumericHeaderEntry = featureSymbol(
        "kswiftk_lean_parser_numeric_literal_scan_header", as: ScanNumericHeader.self
    )
    private static let scanNumericDiagEntry = featureSymbol(
        "kswiftk_lean_parser_numeric_literal_scan_diag", as: ScanNumericDiag.self
    )

    struct NumericLiteralScan {
        var kind: Int
        var endPos: Int
        var diags: [(code: Int, variant: Int, start: Int, end: Int)]
    }

    static func scanNumericLiteral(_ bytes: Data, start: Int, cursor: Int) -> NumericLiteralScan? {
        guard let headerCall = scanNumericHeaderEntry,
              let diagCall = scanNumericDiagEntry,
              start >= 0, cursor >= start, cursor < bytes.count else { return nil }
        return bytes.withUnsafeBytes { buffer in
            guard let base = buffer.baseAddress else { return nil }
            let header = headerCall(base, buffer.count, start, cursor)
            guard header != UInt64.max else { return nil }
            let endPos = Int(header >> 12)
            let kind = Int((header >> 8) & 0xF)
            let diagCount = Int(header & 0xFF)
            guard endPos >= start, endPos <= buffer.count, diagCount < 64 else { return nil }
            var diags: [(code: Int, variant: Int, start: Int, end: Int)] = []
            diags.reserveCapacity(diagCount)
            for index in 0 ..< diagCount {
                let packed = diagCall(base, buffer.count, start, cursor, index)
                guard packed != UInt64.max else { return nil }
                diags.append((
                    code: Int((packed >> 56) & 0xF),
                    variant: Int(packed >> 60),
                    start: Int((packed >> 28) & 0x0FFFFFFF),
                    end: Int(packed & 0x0FFFFFFF)
                ))
            }
            return NumericLiteralScan(kind: kind, endPos: endPos, diags: diags)
        }
    }
}

extension LeanParser {
    private typealias RawStringLineEndings = @convention(c) (
        UnsafePointer<UInt8>?, Int, UnsafeMutablePointer<UInt8>?
    ) -> Int

    private static let rawStringLineEndingsEntry = featureSymbol(
        "kswiftk_lean_parser_normalize_raw_string_line_endings", as: RawStringLineEndings.self
    )

    static func normalizeRawStringLineEndings(_ value: String) -> String {
        guard value.utf8.contains(0x0D) else { return value }
        guard let normalize = rawStringLineEndingsEntry else {
            preconditionFailure("Lean raw string line ending normalization is unavailable")
        }
        var text = value
        return text.withUTF8 { input in
            let normalized = [UInt8](unsafeUninitializedCapacity: input.count) { output, initializedCount in
                let written = normalize(input.baseAddress, input.count, output.baseAddress)
                precondition((0 ... output.count).contains(written), "Lean returned an invalid normalized byte count")
                initializedCount = written
            }
            return String(decoding: normalized, as: UTF8.self)
        }
    }
}

extension LeanParser {
    static func rawStringQuoteBodyLength(_ length: Int) -> Int? {
        guard let result = runWordBatch([RawStringQuoteRunInput(length: UInt64(length))])?.first else { return nil }
        return Int(exactly: result.bodyEnd)
    }
}

extension LeanParser {
    typealias StringBodyEvent = (type: Int, start: Int, end: Int)

    private typealias EmitStringBodyEvent = @convention(c) (UnsafeMutableRawPointer, Int, Int, Int) -> Void
    private typealias StringBodyScanPlan = @convention(c) (
        UnsafePointer<UInt8>?, Int, ClassifyTemplateScalar, UnsafeMutableRawPointer, EmitStringBodyEvent
    ) -> Int32

    private static let stringBodyScanEntry = featureSymbol("kswiftk_lean_parser_string_body_scan", as: StringBodyScanPlan.self)

    static func stringBodyScan(in bytes: Data, at start: Int) -> [StringBodyEvent]? {
        guard let stringBodyScanEntry, start >= 0, start <= bytes.count else { return nil }
        var events: [StringBodyEvent] = []
        let success = bytes.withUnsafeBytes { buffer in
            withUnsafeMutablePointer(to: &events) { output in
                stringBodyScanEntry(
                    buffer.bindMemory(to: UInt8.self).baseAddress?.advanced(by: start),
                    buffer.count - start, classifyTemplateScalar, UnsafeMutableRawPointer(output)
                ) { output, type, start, end in
                    output.assumingMemoryBound(to: [StringBodyEvent].self).pointee.append((type, start, end))
                }
            }
        }
        return success == 1 ? events : nil
    }
}

extension LeanParser {
    typealias ClassifyTemplateScalar = @convention(c) (UnsafePointer<UInt8>, Int) -> UInt32
    private typealias ScanTemplateIdentifier = @convention(c) (
        UnsafePointer<UInt8>, Int, UInt8, ClassifyTemplateScalar
    ) -> UInt

    private static let scanTemplateIdentifier = featureSymbol(
        "kswiftk_lean_parser_template_identifier", as: ScanTemplateIdentifier.self
    )

    enum TemplateIdentifierScan: UInt8 {
        case name = 0
        case startScalar = 1
        case continuationScalar = 2
    }

    static let classifyTemplateScalar: ClassifyTemplateScalar = { bytes, count in
        let prefix = UnsafeBufferPointer(start: bytes, count: min(4, count))
        guard let scalar = String(decoding: prefix, as: UTF8.self).unicodeScalars.first else { return 0 }
        let properties = scalar.properties
        let startFlag: UInt32 = properties.isIDStart ? 1 << 21 : 0
        let continuationFlag: UInt32 = properties.isIDContinue ? 1 << 22 : 0
        return scalar.value | startFlag | continuationFlag
    }

    static func templateIdentifierWidth(in bytes: Data, at start: Int, mode: TemplateIdentifierScan) -> Int? {
        guard let scanTemplateIdentifier else { return nil }
        guard bytes.indices.contains(start) else { return 0 }
        return bytes.withUnsafeBytes { (buffer: UnsafeRawBufferPointer) in
            let index = start - bytes.startIndex
            let remaining = buffer.count - index
            let width = scanTemplateIdentifier(
                buffer.bindMemory(to: UInt8.self).baseAddress! + index, remaining, mode.rawValue, classifyTemplateScalar
            )
            guard width <= UInt(remaining) else { return nil }
            return Int(width)
        }
    }
}

extension LeanParser {
    private typealias SkipTemplateQuotedLiteral = @convention(c) (UnsafeRawPointer, Int, Int) -> UInt

    private static let skipTemplateQuotedLiteral = featureSymbol(
        "kswiftk_lean_parser_skip_template_quoted_literal", as: SkipTemplateQuotedLiteral.self
    )

    static func skippedTemplateQuotedLiteralEnd(in bytes: Data, at start: Int) -> Int? {
        guard let skipTemplateQuotedLiteral, start >= 0, start < bytes.count else { return nil }
        return bytes.withUnsafeBytes { buffer in
            guard let base = buffer.baseAddress else { return nil }
            let end = skipTemplateQuotedLiteral(base, buffer.count, start)
            guard end > UInt(start), end <= UInt(buffer.count) else { return nil }
            return Int(end)
        }
    }
}

struct TemplateScanOutcome {
    let terminal: Bool
    let depthAtStop: Int
    let events: [(type: Int, start: Int, end: Int)]
}

extension LeanParser {
    static func templateScan(_ input: [UInt64]) -> TemplateScanOutcome? {
        guard input.count >= 3 else { return nil }
        let byteCount = Int(input[0])
        guard input.count == 3 + byteCount else { return nil }
        let bytes = input.dropFirst(3).map { UInt8(truncatingIfNeeded: $0) }
        guard let result = runScan(
            TemplateScanInput(bytes: bytes, pos: input[1], depth: input[2]),
            capacityBoost: 3 * (byteCount + 2)
        ) else { return nil }
        guard result.depthAtStop <= UInt64(Int.max) else { return nil }
        let rawEvents = result.events
        guard rawEvents.count % 3 == 0 else { return nil }
        var events: [(type: Int, start: Int, end: Int)] = []
        events.reserveCapacity(rawEvents.count / 3)
        for index in 0 ..< rawEvents.count / 3 {
            guard rawEvents[index * 3] <= UInt64(Int.max),
                  rawEvents[index * 3 + 1] <= UInt64(Int.max),
                  rawEvents[index * 3 + 2] <= UInt64(Int.max)
            else { return nil }
            events.append((Int(rawEvents[index * 3]), Int(rawEvents[index * 3 + 1]), Int(rawEvents[index * 3 + 2])))
        }
        return TemplateScanOutcome(terminal: result.stopReason == 1, depthAtStop: Int(result.depthAtStop), events: events)
    }
}

extension LeanParser {
    enum XMLEntityDecision: Equatable {
        case success(scalar: UInt32, next: Int)
        case missingSemicolon(next: Int)
        case unknownEntity(next: Int)
        case notEntity
    }

    static func decodeXMLEntity(_ scalars: [UInt32], start: Int = 0) -> XMLEntityDecision? {
        guard start >= 0, start <= scalars.count else { return nil }
        guard let result = runScan(XMLEntityInput(
            scalars: scalars.map(UInt64.init),
            start: UInt64(start)
        )) else { return nil }
        guard result.status <= 3, result.scalar <= UInt64(UInt32.max), result.next <= UInt64(Int.max)
        else { return nil }
        let next = Int(result.next)
        switch result.status {
        case 0:
            return .success(scalar: UInt32(result.scalar), next: next)
        case 1:
            return .missingSemicolon(next: next)
        case 2:
            return .unknownEntity(next: next)
        default:
            return .notEntity
        }
    }

    static func decodeXMLEntity(_ scalars: UnsafeBufferPointer<UInt32>, start: Int) -> XMLEntityDecision? {
        decodeXMLEntity(Array(scalars), start: start)
    }
}

// MARK: - SyntaxScanningSupport

struct CatchParameterOutcome {
    let hasOpenParen: Bool
    let namePresent: Bool
    let colonPresent: Bool
    let diagDeclare: Bool
    let diagExpectColon: Bool
    let diagExpectType: Bool
    let diagExpectClose: Bool
    let consumed: Int
}

extension LeanParser {

    /// Runs the Lean catch parameter scan.
    /// Input words: `[count, annotationWidth, typeWidth, tokenClass...]`.
    static func catchParameterScan(_ input: [UInt64]) -> CatchParameterOutcome? {
        guard input.count >= 4 else { return nil }
        let count = Int(input[0])
        guard input.count >= 4 + count else { return nil }
        guard let result = runScan(CatchParameterInput(
            tokens: Array(input[4 ..< 4 + count]),
            annotationWidth: input[1],
            typeWidth: input[2],
            typeSuccess: input[3]
        )) else { return nil }
        return CatchParameterOutcome(
            hasOpenParen: result.hasOpenParen,
            namePresent: result.namePresent,
            colonPresent: result.colonPresent,
            diagDeclare: result.diagDeclare,
            diagExpectColon: result.diagExpectColon,
            diagExpectType: result.diagExpectType,
            diagExpectClose: result.diagExpectClose,
            consumed: Int(result.consumed)
        )
    }
}

extension LeanParser {
    enum CatchTypeLookup {
        case exact
        case scopeRoot
        case member(Int)
    }

    enum CatchTypeResolution: UInt64 {
        case missingType = 0
        case unresolved = 1
        case resolved = 2
    }

    private typealias CatchTypeQuery = @convention(c) (UnsafeRawPointer, UInt8, Int) -> UInt8
    private typealias CatchTypeEntry = @convention(c) (
        UnsafeRawPointer, CatchTypeQuery, Int, UInt8, UInt8
    ) -> UInt64
    private static let catchTypeEntry = featureSymbol(
        "kswiftk_lean_parser_catch_type_resolution", as: CatchTypeEntry.self
    )

    static func resolveCatchType(
        hasType: Bool,
        typeResolved: Bool,
        pathLength: Int,
        lookup: (CatchTypeLookup) -> Bool
    ) -> CatchTypeResolution? {
        guard let entry = catchTypeEntry else { return nil }
        return withoutActuallyEscaping(lookup) { callback in
            withUnsafePointer(to: callback) { state in
                let result = entry(state, { state, operation, index in
                    let lookup = state.assumingMemoryBound(to: ((CatchTypeLookup) -> Bool).self).pointee
                    switch operation {
                    case 0: return lookup(.exact) ? 1 : 0
                    case 1: return lookup(.scopeRoot) ? 1 : 0
                    case 2: return lookup(.member(index)) ? 1 : 0
                    default: preconditionFailure("Invalid Lean catch type lookup operation")
                    }
                }, pathLength, hasType ? 1 : 0, typeResolved ? 1 : 0)
                return CatchTypeResolution(rawValue: result)
            }
        }
    }
}

struct ContextParamsScanOutcome {
    let commas: [Int]
    let closeIndex: Int
}

extension LeanParser {
    /// Runs the Lean context params scan.
    /// Input: `[count, tokenClasses...]`; returns comma positions + close
    /// index, or nil when the scan fails or is unavailable.
    static func contextParamsScan(_ input: [UInt64]) -> ContextParamsScanOutcome?? {
        guard input.count >= 1 else { return nil }
        guard let result = runScan(
            ContextParamsScanInput(tokens: Array(input.dropFirst())),
            capacityBoost: input.count + 4
        ), !result.output.isEmpty else { return nil }
        let output = result.output
        if output[0] == 0 { return .some(nil) }
        guard output.count >= 2 else { return nil }
        let commaCount = Int(output[1])
        guard output.count == 3 + commaCount else { return nil }
        let commas = (0 ..< commaCount).map { Int(output[2 + $0]) }
        return .some(ContextParamsScanOutcome(commas: commas, closeIndex: Int(output[2 + commaCount])))
    }
}

extension LeanParser {
    private static let delegateSemicolonSpanEntry = featureSymbol(
        "kswiftk_lean_parser_delegate_semicolon_span", as: DelegateSemicolonSpan.self
    )

    private typealias DelegateSemicolonSpan = @convention(c) (
        UnsafeMutableRawPointer, ReadToken, Int, Int
    ) -> UInt64

    private static let readDelegateSemicolonToken: ReadToken = { state, index in
        let reader = state.assumingMemoryBound(to: UnsafeBufferPointer<Token>.self).pointee
        guard index >= 0, index < reader.count else {
            return TokenCode.eof.rawValue
        }
        return tokenCode(reader[index].kind).rawValue
    }

    /// Removes entry-level semicolons from a delegate expression while keeping
    /// semicolons that belong to nested groups or delegate bodies. Each span
    /// is scanned in Lean; after a dropped semicolon the group depth restarts,
    /// matching the statement boundary that ended the expression.
    static func filterDelegateExpressionSemicolons(
        _ tokens: ArraySlice<Token>, diagnostics: DiagnosticEngine?
    ) -> [Token]? {
        guard !tokens.isEmpty else { return [] }
        guard let spanCall = delegateSemicolonSpanEntry else {
            reportUnavailable(diagnostics, at: tokens.first?.range)
            return nil
        }
        return tokens.withUnsafeBufferPointer { buffer in
            withUnsafePointer(to: buffer) { state in
                var retained: [Token] = []
                retained.reserveCapacity(buffer.count)
                var offset = 0
                while offset < buffer.count {
                    let result = spanCall(
                        UnsafeMutableRawPointer(mutating: state), readDelegateSemicolonToken,
                        buffer.count, offset
                    )
                    guard result > 0, let end = Int(exactly: result - 1),
                          end >= offset, end <= buffer.count
                    else {
                        reportUnavailable(diagnostics, at: buffer[offset].range)
                        return nil
                    }
                    retained.append(contentsOf: buffer[offset..<end])
                    if end == buffer.count { break }
                    offset = end + 1
                }
                return retained
            }
        }
    }
}

extension LeanParser {
    static func doBodyScan(_ input: [UInt64]) -> UInt64? {
        guard !input.isEmpty else { return nil }
        guard let result = runScan(DoBodyScanInput(tokens: Array(input.dropFirst()))) else { return nil }
        return result.consumed
    }
}

extension LeanParser {
    /// Runs the Lean do-while condition keyword scan.
    /// Input words: `[count, startIndex, cls...]`; returns the scan result
    /// word — `0` for not-found, or `index + 1` for the matched `while`.
    static func doWhileScan(_ input: [UInt64]) -> UInt64? {
        guard input.count >= 2 else { return nil }
        return runScan(DoWhileScanInput(
            tokens: Array(input.dropFirst(2)),
            startIndex: input[1]
        ))?.encoded
    }
}

struct ExplicitTypeArgsScanOutcome {
    let consumed: Int
    let typePositions: [Int]
}

extension LeanParser {
    static func explicitTypeArgsScan(_ input: [UInt64]) -> ExplicitTypeArgsScanOutcome?? {
        guard input.count >= 1 else { return nil }
        let count = Int(input[0])
        guard input.count >= 1 + 2 * count else { return nil }
        let tokens = Array(input[1 ..< 1 + 2 * count])
        guard let result = runScan(
            ExplicitTypeArgsScanInput(tokens: tokens),
            capacityBoost: count + 3
        ) else { return nil }
        if result.status == 0 { return .some(nil) }
        return .some(ExplicitTypeArgsScanOutcome(
            consumed: Int(result.consumed),
            typePositions: result.positions.map { Int($0) }
        ))
    }
}

extension LeanParser {
    static func expressionAnnotationConcatenatedArguments(_ tokens: ArraySlice<Token>) -> Set<Int> {
        let kinds = tokens.map { expressionAnnotationTokenTag($0.kind) }
        let scan = requireLeanResult(runScan(
            ExpressionAnnotationConcatenationInput(tokens: kinds),
            capacityBoost: kinds.count
        ))
        return Set(scan.argumentIndices.map(Int.init))
    }

    private static func expressionAnnotationTokenTag(_ kind: TokenKind) -> UInt8 {
        switch kind {
        case .symbol(.lParen): 1
        case .symbol(.rParen): 2
        case .symbol(.lBracket): 3
        case .symbol(.rBracket): 4
        case .symbol(.lBrace): 5
        case .symbol(.rBrace): 6
        case .symbol(.comma): 7
        case .symbol(.plus): 8
        default: 0
        }
    }
}

extension LeanParser {

    private static let expressionStartScalarBinding: ExpressionStartScalar? = {
        ExpressionStartScalar(resolve: resolveFeatureSymbol)
    }()

    private static func expressionStartInputCode(_ kind: TokenKind) -> UInt8 {
        switch kind {
        case .identifier, .backtickedIdentifier: return 1
        case .intLiteral: return 2
        case .longLiteral: return 3
        case .uintLiteral: return 4
        case .ulongLiteral: return 5
        case .floatLiteral: return 6
        case .doubleLiteral: return 7
        case .charLiteral: return 8
        case .stringQuote: return 9
        case .rawStringQuote: return 10
        case .multiDollarStringQuote: return 11
        case .multiDollarRawStringQuote: return 12
        case .keyword(.true): return 13
        case .keyword(.false): return 14
        case .keyword(.null): return 15
        case .keyword(.if): return 16
        case .keyword(.when): return 17
        case .keyword(.try): return 18
        case .keyword(.throw): return 19
        case .keyword(.return): return 20
        case .keyword(.for): return 21
        case .keyword(.while): return 22
        case .keyword(.do): return 23
        case .keyword(.super): return 24
        case .keyword(.this): return 25
        case .keyword(.object): return 26
        case let .keyword(keyword):
            return KotlinParser.isDeclarationModifierKeyword(keyword) ? 27 : 0
        case .softKeyword: return 28
        case .symbol(.lParen): return 29
        case .symbol(.lBrace): return 30
        case .symbol(.lBracket): return 31
        case .symbol(.minus): return 32
        case .symbol(.plus): return 33
        case .symbol(.bang): return 34
        case .symbol(.doubleColon): return 35
        case .eof: return 36
        default: return 0
        }
    }

    static func canStartExpression(_ token: Token, diagnostics: DiagnosticEngine?) -> Bool {
        guard let result = expressionStartScalarBinding?.call(
            ExpressionStartInput(token: expressionStartInputCode(token.kind))
        )?.canStart else {
            reportUnavailable(diagnostics, at: token.range)
            return false
        }
        return result == 1
    }
}

struct ForHeaderBoundaryScan {
    enum Stop: UInt64 {
        case eof = 0
        case inKeyword = 1
        case rparen = 2
    }

    let stop: Stop
    let stopOffset: Int
    let commaOffsets: [Int]
}

extension LeanParser {
    private static let forHeaderBoundaryEntry = featureSymbol(
        "kswiftk_lean_parser_for_header_boundary", as: ForHeaderBoundaryPlan.self
    )

    private typealias ForHeaderBoundaryPlan = @convention(c) (UnsafePointer<UInt64>, Int, UnsafeMutablePointer<UInt64>, Int) -> UInt64

    /// Runs the Lean `for` header boundary scan.
    /// Input is `[count, tokenWord...]`; output contains the boundary and all outer comma offsets.
    static func forHeaderBoundary(_ input: [UInt64]) -> ForHeaderBoundaryScan? {
        guard !input.isEmpty else { return nil }
        let tokens = Array(input.dropFirst())
        guard let result = runScan(
            ForHeaderBoundaryInput(tokens: tokens),
            capacityBoost: tokens.count + 3
        ), let stop = ForHeaderBoundaryScan.Stop(rawValue: result.stopCode) else { return nil }
        return ForHeaderBoundaryScan(
            stop: stop,
            stopOffset: Int(result.stopOffset),
            commaOffsets: result.commas.map { Int($0) }
        )
    }
}

extension LeanParser {
    static func innermostExpr(_ input: [UInt64]) -> UInt64?? {
        guard input.count >= 2 else { return nil }
        let count = Int(input[0])
        guard input.count >= 2 + 3 * count else { return nil }
        let entries = Array(input[1 ..< 1 + 3 * count])
        let offset = input[1 + 3 * count]
        guard let result = runScan(InnermostExprInput(entries: entries, offset: offset)) else { return nil }
        if result.status == 0 { return .some(nil) }
        return .some(result.exprID)
    }
}

struct NamedTypeScanOutcome {
    let success: Bool
    let consumed: Int
    let nullable: Bool
    let segments: Int
}

extension LeanParser {
    /// Runs the Lean named type boundary scan.
    /// Input words: `[count, class(0), width(0), class(1), width(1), ...]`.
    static func namedTypeScan(_ input: [UInt64]) -> NamedTypeScanOutcome? {
        guard !input.isEmpty else { return nil }
        guard let result = runScan(NamedTypeScanInput(pairs: Array(input.dropFirst()))) else { return nil }
        return NamedTypeScanOutcome(
            success: result.success != 0,
            consumed: Int(result.consumed),
            nullable: result.nullable != 0,
            segments: Int(result.segments)
        )
    }
}

extension LeanParser {
    private typealias EmitPrimaryConstructorHeaderItem = @convention(c) (
        UnsafeMutableRawPointer, UInt8, Int, Int, Int, Int, Int
    ) -> Void
    private typealias ScanPrimaryConstructorHeader = @convention(c) (
        UnsafeMutableRawPointer, ReadToken, EmitPrimaryConstructorHeaderItem, Int, Int
    ) -> UInt64

    private static let scanPrimaryConstructorHeaderEntry = featureSymbol(
        "kswiftk_lean_parser_primary_constructor_header", as: ScanPrimaryConstructorHeader.self
    )

    struct PrimaryConstructorHeaderScan: Equatable {
        struct AnnotationRange: Equatable {
            let start: Int
            let name: Range<Int>
            let argumentsStart: Int
            let end: Int
        }

        let stopIndex: Int
        let modifierIndices: [Int]
        let annotations: [AnnotationRange]
    }

    private struct PrimaryConstructorHeaderInput {
        let tokens: [Token]
        let interner: StringInterner
        var modifierIndices: [Int] = []
        var annotations: [PrimaryConstructorHeaderScan.AnnotationRange] = []
    }

    private static let readPrimaryConstructorHeaderToken: ReadToken = { state, index in
        let input = state.assumingMemoryBound(to: PrimaryConstructorHeaderInput.self).pointee
        guard input.tokens.indices.contains(index) else { return TokenCode.eof.rawValue }
        let token = input.tokens[index]
        let code: TokenCode = switch token.kind {
        case .keyword(.constructor), .softKeyword(.constructor): .constructorKeyword
        case let .keyword(keyword): BuildASTPhase.modifier(for: keyword) == nil ? .other : .modifier
        // A token in the buffer must not act as the end-of-buffer sentinel.
        case .eof: .other
        default: tokenCode(token.kind)
        }
        var result = code.rawValue
        if let text = AnnotationParsingSupport.tokenText(token, interner: input.interner) {
            result |= 512
            if SoftKeyword.useSiteTargetNames.contains(text) { result |= 1024 }
        }
        return result
    }

    private static let emitPrimaryConstructorHeaderItem: EmitPrimaryConstructorHeaderItem = {
        state, isAnnotation, start, nameStart, nameEnd, argumentsStart, end in
        let input = state.assumingMemoryBound(to: PrimaryConstructorHeaderInput.self)
        if isAnnotation == 0 {
            input.pointee.modifierIndices.append(start)
        } else {
            input.pointee.annotations.append(.init(
                start: start, name: nameStart ..< nameEnd, argumentsStart: argumentsStart, end: end
            ))
        }
    }

    static func scanPrimaryConstructorHeader(
        _ tokens: [Token], afterClassAt classIndex: Int, interner: StringInterner, diagnostics: DiagnosticEngine?
    ) -> PrimaryConstructorHeaderScan? {
        let range = tokens[classIndex].rangeIfAvailable
        guard let scan = scanPrimaryConstructorHeaderEntry else {
            reportUnavailable(diagnostics, at: range)
            return nil
        }
        var input = PrimaryConstructorHeaderInput(tokens: tokens, interner: interner)
        let result = withUnsafeMutablePointer(to: &input) { state in
            scan(
                UnsafeMutableRawPointer(state), readPrimaryConstructorHeaderToken, emitPrimaryConstructorHeaderItem,
                tokens.count, classIndex + 1
            )
        }
        guard let stop = Int(exactly: result), (classIndex + 1 ... tokens.count).contains(stop) else {
            reportUnavailable(diagnostics, at: range)
            return nil
        }
        return PrimaryConstructorHeaderScan(
            stopIndex: stop, modifierIndices: input.modifierIndices, annotations: input.annotations
        )
    }
}

extension LeanParser {
    private typealias ScanSecondaryConstructorDelegation = @convention(c) (
        UnsafeMutableRawPointer, ReadToken, Int, Int,
        UnsafeMutablePointer<Int>, UnsafeMutablePointer<Int>, UnsafeMutablePointer<Int>
    ) -> UInt64

    private static let secondaryConstructorDelegationEntry = featureSymbol(
        "kswiftk_lean_parser_secondary_constructor_delegation", as: ScanSecondaryConstructorDelegation.self
    )

    private static let readSecondaryConstructorDelegationToken: ReadToken = { state, index in
        let tokens = state.assumingMemoryBound(to: UnsafeBufferPointer<Token>.self).pointee
        guard tokens.indices.contains(index) else { return TokenCode.eof.rawValue }
        return switch tokens[index].kind {
        case .keyword(.this): TokenCode.thisKeyword.rawValue
        case .keyword(.super): TokenCode.superKeyword.rawValue
        default: tokenCode(tokens[index].kind).rawValue
        }
    }

    struct SecondaryConstructorDelegationScan {
        let kind: ConstructorDelegationKind
        let keywordIndex: Int
        let arguments: Range<Int>?
    }

    static func scanSecondaryConstructorDelegation(
        _ tokens: [Token], parameterOpen: Int, diagnostics: DiagnosticEngine?
    ) -> SecondaryConstructorDelegationScan? {
        guard let scan = secondaryConstructorDelegationEntry else {
            reportUnavailable(diagnostics, at: tokens[parameterOpen].range)
            return nil
        }
        var keywordIndex = 0
        var argumentsStart = 0
        var argumentsEnd = 0
        let result = tokens.withUnsafeBufferPointer { buffer in
            withUnsafePointer(to: buffer) { state in
                scan(
                    UnsafeMutableRawPointer(mutating: state), readSecondaryConstructorDelegationToken,
                    buffer.count, parameterOpen, &keywordIndex, &argumentsStart, &argumentsEnd
                )
            }
        }
        if result == 0 { return nil }
        let hasArguments = argumentsStart != 0
        guard (result == 1 || result == 2),
              tokens.indices.contains(keywordIndex), keywordIndex > parameterOpen,
              hasArguments
                  ? argumentsStart == keywordIndex + 2 && argumentsStart <= argumentsEnd && argumentsEnd <= tokens.count
                  : argumentsEnd == 0
        else {
            reportUnavailable(diagnostics, at: tokens[parameterOpen].range)
            return nil
        }
        return SecondaryConstructorDelegationScan(
            kind: result == 1 ? .this : .super_,
            keywordIndex: keywordIndex,
            arguments: hasArguments ? argumentsStart ..< argumentsEnd : nil
        )
    }
}

extension LeanParser {
    private typealias SourceWindow = @convention(c) (
        UnsafePointer<Int>?, Int, Int, Int, Int, UInt8,
        UnsafeMutablePointer<Int>, UnsafeMutablePointer<Int>, UnsafeMutablePointer<Int>
    ) -> Int32
    private typealias SourceColumn = @convention(c) (UnsafePointer<UInt8>?, Int, Int, UInt8) -> Int

    private static let sourceWindowEntry = featureSymbol(
        "kswiftk_lean_source_window", as: SourceWindow.self
    )
    private static let sourceColumnEntry = featureSymbol(
        "kswiftk_lean_source_column", as: SourceColumn.self
    )

    static func sourceLineStarts(_ contents: Data) -> [Int] {
        guard let result = runScan(SourceLineStartsInput(bytes: Array(contents)), capacityBoost: contents.count + 1) else {
            preconditionFailure("Lean could not build the source line index")
        }
        return result.starts.map { Int($0) }
    }

    static func sourceWindow(
        lineStarts: [Int], fileSize: Int, coordinate: Int, utf16Character: Int? = nil
    ) -> (line: Int, bytes: Range<Int>) {
        guard let sourceWindow = sourceWindowEntry else { preconditionFailure("Lean source positions are unavailable") }
        return lineStarts.withUnsafeBufferPointer { starts in
            var line = 0
            var start = 0
            var stop = 0
            let success = sourceWindow(
                starts.baseAddress, starts.count, fileSize, coordinate,
                utf16Character ?? 0, utf16Character == nil ? 0 : 1, &line, &start, &stop
            )
            precondition(success == 1, "Lean could not find the source line")
            return (line, start ..< stop)
        }
    }

    static func sourceColumn(_ text: String, utf16Character: Int? = nil) -> Int {
        guard let sourceColumn = sourceColumnEntry else { preconditionFailure("Lean source positions are unavailable") }
        var text = text
        return text.withUTF8 { bytes in
            let result = sourceColumn(
                bytes.baseAddress, bytes.count, utf16Character ?? 0, utf16Character == nil ? 0 : 1
            )
            precondition(result >= 0, "Lean could not convert the source column")
            return result
        }
    }
}

extension LeanParser {
    static func statementKind(_ input: [UInt64]) -> UInt64? {
        guard input.count >= 2 else { return nil }
        guard let result = runScan(StatementKindInput(
            children: Array(input.dropFirst(2)),
            leadClass: input[0]
        )) else { return nil }
        guard result.encoded <= 4 else { return nil }
        return result.encoded
    }
}

extension LeanParser {
    static func statementRangesScan(_ input: [UInt64]) -> [(Int, Int)]? {
        guard input.count >= 1 else { return nil }
        let tokens = Array(input.dropFirst())
        guard let result = runScan(
            StatementRangesInput(tokens: tokens),
            capacityBoost: 2 * (tokens.count + 1)
        ) else { return nil }
        let flat = result.ranges
        guard flat.count % 2 == 0 else { return nil }
        var ranges: [(Int, Int)] = []
        ranges.reserveCapacity(flat.count / 2)
        for i in 0 ..< flat.count / 2 {
            ranges.append((Int(flat[2 * i]), Int(flat[2 * i + 1])))
        }
        return ranges
    }
}

extension LeanParser {
    private static let supertypeConstructorTailEntry = featureSymbol(
        "kswiftk_lean_parser_supertype_constructor_tail", as: ScanSupertypeConstructorTail.self
    )

    private typealias ScanSupertypeConstructorTail = @convention(c) (
        UnsafeMutableRawPointer, ReadToken, Int, Int
    ) -> UInt64

    private static let readSupertypeConstructorToken: ReadToken = { state, index in
        let reader = state.assumingMemoryBound(to: UnsafeBufferPointer<Token>.self).pointee
        guard index >= 0, index < reader.count else {
            return TokenCode.eof.rawValue
        }
        return tokenCode(reader[index].kind).rawValue
    }

    enum SupertypeConstructorTail: Equatable {
        case typeOnly
        case call(arguments: Range<Int>)
    }

    /// Scans the tokens following a supertype's type reference. Returns
    /// `.typeOnly` when nothing follows, `.call` when a balanced constructor
    /// parenthesis group is followed only by semicolons, and `nil` otherwise
    /// (or when the Lean scan is unavailable).
    static func scanSupertypeConstructorTail(
        _ tokens: ArraySlice<Token>, diagnostics: DiagnosticEngine?
    ) -> SupertypeConstructorTail? {
        guard let scanCall = supertypeConstructorTailEntry else {
            reportUnavailable(diagnostics, at: tokens.first?.range)
            return nil
        }
        let result = tokens.withUnsafeBufferPointer { buffer in
            withUnsafePointer(to: buffer) { state in
                scanCall(
                    UnsafeMutableRawPointer(mutating: state), readSupertypeConstructorToken,
                    buffer.count, 0
                )
            }
        }
        switch result {
        case 0: return nil
        case 1: return .typeOnly
        default:
            guard let close = Int(exactly: result - 2), close > 0, close < tokens.count else {
                reportUnavailable(diagnostics, at: tokens.first?.range)
                return nil
            }
            return .call(arguments: (tokens.startIndex + 1)..<(tokens.startIndex + close))
        }
    }
}

extension LeanParser {
    static func tailScanDecision(_ input: [UInt64]) -> UInt64? {
        guard input.count >= 5 else { return nil }
        guard let result = runWordBatch([TailScanInput(
            mode: input[0],
            tokenBits: input[1],
            nextTokenBits: input[2],
            stateBits: input[3],
            oracleBits: input[4]
        )])?.first else { return nil }
        guard result.encoded <= 11 else { return nil }
        return result.encoded
    }
}

extension LeanParser {
    private static let topLevelSemicolonSpanEntry = featureSymbol(
        "kswiftk_lean_parser_top_level_semicolon_span", as: TopLevelSemicolonSpan.self
    )

    private typealias TopLevelSemicolonSpan = @convention(c) (
        UnsafeMutableRawPointer, ReadToken, Int, Int
    ) -> UInt64

    private static let readTopLevelSemicolonToken: ReadToken = { state, index in
        let reader = state.assumingMemoryBound(to: UnsafeBufferPointer<Token>.self).pointee
        guard index >= 0, index < reader.count else {
            return TokenCode.eof.rawValue
        }
        return tokenCode(reader[index].kind).rawValue
    }

    /// Removes semicolons at brace depth zero one span at a time, keeping
    /// semicolons inside braces. Mirrors the legacy brace-depth filter.
    /// Returns nil when the Lean scan is unavailable.
    static func filterTopLevelSemicolons(
        _ tokens: ArraySlice<Token>, diagnostics: DiagnosticEngine?
    ) -> [Token]? {
        guard !tokens.isEmpty else { return [] }
        guard let spanCall = topLevelSemicolonSpanEntry else {
            reportUnavailable(diagnostics, at: tokens.first?.range)
            return nil
        }
        return tokens.withUnsafeBufferPointer { buffer in
            withUnsafePointer(to: buffer) { state in
                var retained: [Token] = []
                retained.reserveCapacity(buffer.count)
                var offset = 0
                while offset < buffer.count {
                    let result = spanCall(
                        UnsafeMutableRawPointer(mutating: state), readTopLevelSemicolonToken,
                        buffer.count, offset
                    )
                    guard result > 0, let end = Int(exactly: result - 1),
                          end >= offset, end <= buffer.count,
                          end == buffer.count || buffer[end].kind == .symbol(.semicolon)
                    else {
                        reportUnavailable(diagnostics, at: buffer[offset].range)
                        return nil
                    }
                    retained.append(contentsOf: buffer[offset..<end])
                    if end == buffer.count { break }
                    offset = end + 1
                }
                return retained
            }
        }
    }
}

struct TryHandlerOutcome {
    let accepts: Bool
}

extension LeanParser {
    static func tryHandlerDecide(current: UInt64, next: UInt64) -> TryHandlerOutcome? {
        guard let result = runWordBatch([TryHandlerDecisionInput(current: current, next: next)])?.first else { return nil }
        return TryHandlerOutcome(accepts: result.accepts == 1)
    }
}

extension LeanParser {
    private static func unclosedStatementDelimiterWord(_ kind: TokenKind) -> UInt64 {
        switch kind {
        case .symbol(.lParen): return 1
        case .symbol(.rParen): return 2
        case .symbol(.lBracket): return 4
        case .symbol(.rBracket): return 8
        case .symbol(.lBrace): return 16
        case .symbol(.rBrace): return 32
        case .templateExprStart: return 64
        case .templateExprEnd: return 128
        case .symbol(.lessThan): return 256
        case .symbol(.greaterThan): return 512
        default: return 0
        }
    }

    static func unclosedStatementDelimiter(tokenKinds: some Sequence<TokenKind>) -> Bool? {
        let words = tokenKinds.map(unclosedStatementDelimiterWord)
        guard let result = runScan(UnclosedStatementDelimiterInput(words: words)) else { return nil }
        guard result.unclosed <= 1 else { return nil }
        return result.unclosed == 1
    }
}

// MARK: - InlineAccessorBodyBoundary

extension LeanParser {
    static func inlineAccessorBodyEnd(in tokens: ArraySlice<Token>, diagnostics: DiagnosticEngine?) -> Int {
        guard let firstToken = tokens.first else { return tokens.endIndex }
        let result = runScan(InlineAccessorBodyBoundaryInput(tokens: tokens.map { token in
            switch token.kind {
            case .softKeyword(.get): 1
            case .softKeyword(.set): 2
            case .symbol(.lParen): 5
            case .symbol(.rParen): 6
            case .symbol(.assign): 7
            case .symbol(.lBrace): 8
            case .symbol(.rBrace): 9
            case .symbol(.lBracket): 10
            case .symbol(.rBracket): 11
            case .symbol(.colon): 21
            case .symbol(.lessThan): 22
            case .symbol(.greaterThan): 23
            case .symbol(.dot), .symbol(.questionDot), .symbol(.doubleColon): 24
            default: 0
            }
        }))
        guard let result else {
            reportUnavailable(diagnostics, at: firstToken.range)
            return tokens.endIndex
        }
        return result.position == 0 ? tokens.endIndex : tokens.startIndex + Int(result.position) - 1
    }
}

// MARK: - SupertypeHeaderScans

extension LeanParser {
    private static let scanSupertypeHeaderEntry = featureSymbol("kswiftk_lean_parser_scan_supertype_header", as: ScanSupertypeHeader.self)

    private typealias ScanSupertypeHeader = @convention(c) (
        UnsafeMutableRawPointer, ReadToken, Int, Int, Int, UInt8, UInt8
    ) -> UInt64

    private static let readSupertypeHeaderToken: ReadToken = { state, index in
        let reader = state.assumingMemoryBound(to: SupertypeHeaderTokenReader.self).pointee
        guard index >= 0, index < reader.tokens.count else {
            return TokenCode.eof.rawValue
        }
        let token = reader.tokens[reader.tokens.startIndex + index]
        let isConfirmedDelegate = reader.delegateIndex == index
        let isInfixByWithLambda = isInfixByWithLambda(at: index, reader: reader)
        if reader.disambiguatesDelegateMarkers,
           token.kind == .softKeyword(.by),
           !isConfirmedDelegate,
           !isInfixByWithLambda
        {
            return TokenCode.identifier.rawValue
        }
        return supertypeHeaderTokenCode(token.kind).rawValue
    }

    private static func isInfixByWithLambda(at index: Int, reader: SupertypeHeaderTokenReader) -> Bool {
        guard let delegateIndex = reader.delegateIndex,
              index > delegateIndex + 1,
              index + 1 < reader.tokens.count,
              reader.tokens[reader.tokens.startIndex + index + 1].kind == .symbol(.lBrace),
              index > 0
        else {
            return false
        }
        let previous = reader.tokens[reader.tokens.startIndex + index - 1].kind
        if previous.isLabelName {
            return true
        }
        switch previous {
        case .intLiteral, .longLiteral, .uintLiteral, .ulongLiteral, .floatLiteral, .doubleLiteral, .charLiteral,
             .stringSegment,
             .keyword(.true), .keyword(.false), .keyword(.null), .keyword(.this), .keyword(.super),
             .symbol(.rParen), .symbol(.rBracket), .symbol(.rBrace), .symbol(.dot), .symbol(.questionDot),
             .symbol(.plusPlus), .symbol(.minusMinus), .symbol(.bangBang):
            return true
        default:
            return false
        }
    }

    enum SupertypeHeaderMode: UInt8 {
        case classDeclaration
        case anonymousObject
    }

    enum SupertypeHeaderStop: UInt8 {
        case body
        case comma
        case semicolon
        case whereClause
        case closeParen
        case closeBrace
        case eof
    }

    struct SupertypeHeaderEntry {
        let range: Range<Int>
        let delegateIndex: Int?
        let stop: SupertypeHeaderStop
    }

    struct SupertypeHeaderScan {
        let entries: [SupertypeHeaderEntry]
        let boundaryIndex: Int
    }

    private enum SupertypeHeaderOperation: UInt8 {
        case boundary
        case delegateMarker
    }

    enum SupertypeDelegateMarker: Equatable {
        case automatic
        case none
        case at(Int)
    }

    private struct SupertypeHeaderTokenReader {
        let tokens: ArraySlice<Token>
        let disambiguatesDelegateMarkers: Bool
        let delegateIndex: Int?
    }

    static func scanSupertypeHeader(
        in tokens: [Token], from start: Int, mode: SupertypeHeaderMode,
        diagnostics: DiagnosticEngine?,
        delegateMarker: SupertypeDelegateMarker = .automatic,
        stopAfterFirstEntry: Bool = false
    ) -> SupertypeHeaderScan? {
        scanSupertypeHeader(
            in: tokens[...],
            from: start,
            mode: mode,
            diagnostics: diagnostics,
            delegateMarker: delegateMarker,
            stopAfterFirstEntry: stopAfterFirstEntry
        )
    }

    static func scanSupertypeHeader(
        in tokens: ArraySlice<Token>, from start: Int, mode: SupertypeHeaderMode,
        diagnostics: DiagnosticEngine?,
        delegateMarker: SupertypeDelegateMarker = .automatic,
        stopAfterFirstEntry: Bool = false
    ) -> SupertypeHeaderScan? {
        guard start >= 0, start <= tokens.count else {
            reportUnavailable(diagnostics, at: tokens.last?.rangeIfAvailable)
            return nil
        }
        guard let scanSupertypeHeaderCall = scanSupertypeHeaderEntry else {
            reportUnavailable(diagnostics, at: token(at: start, in: tokens)?.rangeIfAvailable)
            return nil
        }
        let confirmedDelegateIndex: Int?
        if case let .at(index) = delegateMarker {
            confirmedDelegateIndex = index
        } else {
            confirmedDelegateIndex = nil
        }
        let reader = SupertypeHeaderTokenReader(
            tokens: tokens,
            disambiguatesDelegateMarkers: delegateMarker != .automatic,
            delegateIndex: confirmedDelegateIndex
        )
        var entries: [SupertypeHeaderEntry] = []
        var entryStart = start
        while true {
            let boundary = withUnsafePointer(to: reader) { state in
                    scanSupertypeHeaderCall(
                        UnsafeMutableRawPointer(mutating: state), readSupertypeHeaderToken,
                        tokens.count, entryStart, tokens.count, mode.rawValue,
                        SupertypeHeaderOperation.boundary.rawValue
                    )
            }
            guard boundary != UInt64.max,
                  let end = Int(exactly: boundary >> 3),
                  end >= entryStart, end <= tokens.count,
                  let stop = SupertypeHeaderStop(rawValue: UInt8(boundary & 7))
            else {
                reportUnavailable(diagnostics, at: token(at: entryStart, in: tokens)?.rangeIfAvailable)
                return nil
            }
            let delegateIndex: Int?
            switch delegateMarker {
            case .none:
                delegateIndex = nil
            case let .at(index):
                guard index >= entryStart, index < end,
                      token(at: index, in: tokens)?.kind == .softKeyword(.by)
                else {
                    reportUnavailable(diagnostics, at: token(at: entryStart, in: tokens)?.rangeIfAvailable)
                    return nil
                }
                delegateIndex = index
            case .automatic:
                let delegateResult = withUnsafePointer(to: reader) { state in
                    scanSupertypeHeaderCall(
                        UnsafeMutableRawPointer(mutating: state), readSupertypeHeaderToken,
                        tokens.count, entryStart, end, mode.rawValue,
                        SupertypeHeaderOperation.delegateMarker.rawValue
                    )
                }
                guard delegateResult != UInt64.max else {
                    reportUnavailable(diagnostics, at: token(at: entryStart, in: tokens)?.rangeIfAvailable)
                    return nil
                }
                if delegateResult & 1 == 0 {
                    delegateIndex = nil
                } else if let decodedIndex = Int(exactly: delegateResult >> 1),
                          entryStart <= decodedIndex, decodedIndex < end
                {
                    delegateIndex = decodedIndex
                } else {
                    reportUnavailable(diagnostics, at: token(at: entryStart, in: tokens)?.rangeIfAvailable)
                    return nil
                }
            }
            entries.append(SupertypeHeaderEntry(
                range: entryStart ..< end,
                delegateIndex: delegateIndex,
                stop: stop
            ))
            guard stop == .comma else {
                return SupertypeHeaderScan(entries: entries, boundaryIndex: end)
            }
            if stopAfterFirstEntry || delegateMarker != .automatic {
                return SupertypeHeaderScan(entries: entries, boundaryIndex: end)
            }
            entryStart = end + 1
            guard entryStart <= tokens.count else {
                reportUnavailable(diagnostics, at: token(at: end, in: tokens)?.rangeIfAvailable)
                return nil
            }
        }
    }

    private static func token(at offset: Int, in tokens: ArraySlice<Token>) -> Token? {
        guard offset >= 0, offset < tokens.count else { return nil }
        return tokens[tokens.startIndex + offset]
    }

    private static func supertypeHeaderTokenCode(_ kind: TokenKind) -> TokenCode {
        switch kind {
        case .keyword(.if): .ifKeyword
        case .keyword(.try): .tryKeyword
        case .keyword(.do): .doKeyword
        case .keyword(.for): .forKeyword
        case .keyword(.while): .whileKeyword
        case .keyword(.when): .whenKeyword
        case .softKeyword(.where): .whereKeyword
        default: tokenCode(kind)
        }
    }
}

// MARK: - KotlinStringEscapeDecoding

extension LeanParser {
    static func decodeKotlinStringEscapes(_ raw: String) -> String {
        guard raw.utf8.contains(0x5C) else { return KotlinStringSurrogateEncoding.encode(raw) }

        // The legacy escape decoder measured lookahead in Swift Characters.
        var indices: [String.Index] = []
        var graphemes: [UInt8] = []
        var backslashCount = 0
        for index in raw.indices {
            let ascii = raw[index].asciiValue ?? 0xFF
            indices.append(index)
            graphemes.append(ascii)
            if ascii == 0x5C {
                backslashCount += 1
            }
        }
        indices.append(raw.endIndex)

        guard let plan = runScan(
            KotlinStringEscapeDecodingInput(graphemes: graphemes),
            capacityBoost: 3 * backslashCount
        ) else {
            preconditionFailure("Lean Kotlin string escape decoding is unavailable")
        }

        let edits = plan.edits
        precondition(edits.count.isMultiple(of: 3), "Lean returned an incomplete string escape edit")
        var result = ""
        result.reserveCapacity(raw.utf8.count)
        var cursor = 0
        // Each edit is a half-open grapheme range and a scalar, or 0x110000 for deletion.
        for offset in stride(from: 0, to: edits.count, by: 3) {
            let start = Int(edits[offset])
            let end = Int(edits[offset + 1])
            precondition(
                cursor <= start && start < end && end < indices.count,
                "Lean returned an invalid string escape range"
            )
            if cursor < start {
                result += KotlinStringSurrogateEncoding.encode(String(raw[indices[cursor] ..< indices[start]]))
            }

            let scalar = edits[offset + 2]
            if let unit = UInt16(exactly: scalar) {
                result += KotlinStringSurrogateEncoding.fromUTF16CodeUnits([unit])
            } else if scalar != 0x110000 {
                guard let scalarValue = UInt32(exactly: scalar), let value = UnicodeScalar(scalarValue) else {
                    preconditionFailure("Lean returned an invalid string escape scalar")
                }
                result.unicodeScalars.append(value)
            }
            cursor = end
        }
        result += KotlinStringSurrogateEncoding.encode(String(raw[indices[cursor]...]))
        return result
    }
}
