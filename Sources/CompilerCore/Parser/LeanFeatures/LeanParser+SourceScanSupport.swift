import Foundation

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
