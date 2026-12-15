import Foundation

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
