import Foundation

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
        let stop: SupertypeHeaderStop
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
                return SupertypeHeaderScan(entries: entries, boundaryIndex: end, stop: stop)
            }
            if stopAfterFirstEntry || delegateMarker != .automatic {
                return SupertypeHeaderScan(entries: entries, boundaryIndex: end, stop: stop)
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
