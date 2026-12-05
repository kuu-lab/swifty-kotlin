import Foundation

import RuntimeABI

enum AnnotationParsingSupport {
    struct ParsedAnnotation {
        let annotation: AnnotationNode
        let nextIndex: Int
        let invalidUseSiteTargetRange: SourceRange?
    }

    static func parseAnnotation(
        from tokens: [Token],
        start: Int,
        interner: StringInterner,
        allowUseSiteTarget: Bool,
        typeContext: Bool = false
    ) -> ParsedAnnotation? {
        guard start < tokens.count, tokens[start].kind == .symbol(.at) else {
            return nil
        }

        var index = start + 1
        guard index < tokens.count else {
            return nil
        }

        var useSiteTarget: String?
        var invalidUseSiteTargetRange: SourceRange?
        if index + 1 < tokens.count, tokens[index + 1].kind == .symbol(.colon),
           let candidateName = tokenText(tokens[index], interner: interner),
           SoftKeyword.useSiteTargetNames.contains(candidateName)
        {
            if allowUseSiteTarget {
                useSiteTarget = candidateName
            } else {
                invalidUseSiteTargetRange = tokens[index].range
            }
            index += 2
        }

        guard index < tokens.count else {
            return nil
        }

        let constructionStart = index
        guard var name = tokenText(tokens[index], interner: interner) else {
            return nil
        }
        index += 1
        while index + 1 < tokens.count,
              tokens[index].kind == .symbol(.dot),
              let nextPart = tokenText(tokens[index + 1], interner: interner)
        {
            name += "."
            name += nextPart
            index += 2
        }

        if let typeArgumentsEnd = endOfTypeArguments(in: tokens, at: index) {
            index = typeArgumentsEnd
        }

        var arguments: [String] = []
        if index < tokens.count, tokens[index].kind == .symbol(.lParen),
           consumesArgumentList(in: tokens, at: index, typeContext: typeContext)
        {
            (arguments, index) = parseArguments(in: tokens, at: index, end: tokens.count, interner: interner)
        }

        return ParsedAnnotation(
            annotation: AnnotationNode(
                name: name,
                arguments: arguments,
                useSiteTarget: useSiteTarget,
                constructionTokens: Array(tokens[constructionStart..<index])
            ),
            nextIndex: index,
            invalidUseSiteTargetRange: invalidUseSiteTargetRange
        )
    }

    static func makePrimaryConstructorAnnotation(
        from tokens: [Token], range: LeanParser.PrimaryConstructorHeaderScan.AnnotationRange, interner: StringInterner
    ) -> AnnotationNode {
        let name = stride(from: range.name.lowerBound, to: range.name.upperBound, by: 2)
            .compactMap { tokenText(tokens[$0], interner: interner) }.joined(separator: ".")
        let arguments = range.argumentsStart < range.end
            ? parseArguments(in: tokens, at: range.argumentsStart, end: range.end, interner: interner).arguments
            : []
        return AnnotationNode(
            name: name, arguments: arguments, useSiteTarget: nil,
            constructionTokens: Array(tokens[range.name.lowerBound ..< range.end])
        )
    }

    private static func parseArguments(
        in tokens: [Token], at start: Int, end: Int, interner: StringInterner
    ) -> (arguments: [String], nextIndex: Int) {
        var index = start + 1
        var depth = BuildASTPhase.BracketDepth()
        depth.paren = 1
        var arguments: [String] = []
        var currentArg = ""
        var currentArgTokens: [Token] = []
        while index < end, depth.paren > 0 {
            let argToken = tokens[index]
            if argToken.kind == .symbol(.comma), depth.paren == 1, depth.bracket == 0, depth.brace == 0 {
                let trimmed = currentArg.trimmingCharacters(in: .whitespaces)
                if !trimmed.isEmpty {
                    arguments.append(foldStringLiteralConcatenation(currentArgTokens, interner: interner) ?? trimmed)
                }
                currentArg = ""
                currentArgTokens = []
            } else {
                depth.track(argToken.kind)
                if argToken.kind == .symbol(.rParen), depth.paren == 0 {
                    let trimmed = currentArg.trimmingCharacters(in: .whitespaces)
                    if !trimmed.isEmpty {
                        arguments.append(foldStringLiteralConcatenation(currentArgTokens, interner: interner) ?? trimmed)
                    }
                } else {
                    currentArgTokens.append(argToken)
                    currentArg += tokenText(argToken, interner: interner) ?? tokenRawText(argToken, interner: interner)
                }
            }
            index += 1
        }
        return (arguments, index)
    }

    private static func classifyTypeArgumentsToken(_ kind: TokenKind) -> UInt64 {
        switch kind {
        case .symbol(.lessThan): return 1
        case .symbol(.greaterThan): return 2
        case .symbol(.lParen): return 3
        case .symbol(.rParen): return 4
        case .symbol(.lBracket): return 5
        case .symbol(.rBracket): return 6
        case .symbol(.lBrace): return 7
        case .symbol(.rBrace): return 8
        case .templateExprStart: return 9
        case .templateExprEnd: return 10
        default: return 0
        }
    }

    static func endOfTypeArguments(in tokens: [Token], at start: Int) -> Int? {
        guard start < tokens.count, tokens[start].kind == .symbol(.lessThan) else {
            return nil
        }
        let remaining = tokens.count - (start + 1)
        var input: [UInt64] = [UInt64(remaining), UInt64(start + 1)]
        input.reserveCapacity(2 + remaining)
        for index in (start + 1) ..< tokens.count {
            input.append(classifyTypeArgumentsToken(tokens[index].kind))
        }
        let result = requireLeanResult(LeanParser.typeArgumentsEndScan(input))
        return result == 0 ? nil : result
    }

    static func constructionArgumentListStart(in tokens: [Token], name: String) -> Int? {
        var index = min(qualifiedNameTokenCount(for: name), tokens.count)
        if let typeArgumentsEnd = endOfTypeArguments(in: tokens, at: index) {
            index = typeArgumentsEnd
        }
        guard index < tokens.count, tokens[index].kind == .symbol(.lParen) else {
            return nil
        }
        return index
    }

    static func qualifiedNameTokenCount(for name: String) -> Int {
        max(name.split(separator: ".").count * 2 - 1, 0)
    }

    private static func consumesArgumentList(
        in tokens: [Token], at lParenIndex: Int, typeContext: Bool
    ) -> Bool {
        let first = lParenIndex + 1
        let end = typeContext ? tokens.count : first
        let hasTrivia = !tokens[lParenIndex].leadingTrivia.isEmpty
        var start = first
        var continuation: AnnotationArgumentListResult?
        repeat {
            let batchEnd = start + min(64, end - start)
            let result = requireLeanResult(LeanParser.runScan(AnnotationArgumentListInput(
                tokens: tokens[start ..< batchEnd].map { annotationArgumentListToken($0.kind) },
                typeContext: typeContext,
                hasTrivia: hasTrivia,
                firstBatch: continuation == nil,
                lastBatch: batchEnd == end,
                lookahead: batchEnd < end ? annotationArgumentListToken(tokens[batchEnd].kind) : 0,
                angle: continuation?.angle ?? 0,
                paren: continuation?.paren ?? 1,
                bracket: continuation?.bracket ?? 0,
                brace: continuation?.brace ?? 0,
                template: continuation?.template ?? 0,
                hasArrow: continuation?.hasArrow ?? false
            )))
            if result.complete { return result.consumes }
            continuation = result
            start = batchEnd
        } while true
    }

    private static func annotationArgumentListToken(_ kind: TokenKind) -> UInt64 {
        switch kind {
        case .symbol(.arrow): return 11
        case .keyword(.val), .keyword(.var): return 12
        default: return classifyTypeArgumentsToken(kind)
        }
    }

    /// Keep folding token-based so empty operands and '+' inside string
    /// segments cannot be confused with concatenation syntax.
    private static func foldStringLiteralConcatenation(_ tokens: [Token], interner: StringInterner) -> String? {
        var index = 0
        var argumentPrefix = ""
        if tokens.count >= 2, tokens[1].kind == .symbol(.assign),
           let name = tokenText(tokens[0], interner: interner) {
            argumentPrefix = name + "="
            index = 2
        }
        var pieces: [String] = []
        while index < tokens.count {
            let opening = tokens[index].kind
            let isRaw: Bool
            switch opening {
            case .stringQuote, .multiDollarStringQuote:
                isRaw = false
            case .rawStringQuote, .multiDollarRawStringQuote:
                isRaw = true
            default:
                return nil
            }
            index += 1
            var segments: [String] = []
            while index < tokens.count, tokens[index].kind != opening {
                guard case let .stringSegment(segment) = tokens[index].kind else { return nil }
                let text = interner.resolve(segment)
                segments.append(isRaw ? KotlinStringSurrogateEncoding.encode(normalizeKotlinRawStringLineEndings(text)) : decodeKotlinStringEscapes(text))
                index += 1
            }
            guard index < tokens.count else { return nil }
            index += 1
            pieces.append(segments.joined())
            if index == tokens.count { break }
            guard tokens[index].kind == .symbol(.plus) else { return nil }
            index += 1
            guard index < tokens.count else { return nil }
        }
        guard pieces.count > 1 else { return nil }
        // A canonical regular literal keeps escapes and isolated UTF-16
        // surrogates lossless for metadata consumers and library roundtrips.
        let escaped = KotlinStringSurrogateEncoding.utf16CodeUnits(pieces.joined()).map { unit in
            let hex = String(unit, radix: 16)
            return "\\u" + String(repeating: "0", count: 4 - hex.count) + hex
        }.joined()
        return argumentPrefix + "\"" + escaped + "\""
    }

    static func tokenText(_ token: Token, interner: StringInterner) -> String? {
        switch token.kind {
        case let .identifier(interned):
            interner.resolve(interned)
        case let .backtickedIdentifier(interned):
            interner.resolve(interned)
        case let .keyword(keyword):
            keyword.rawValue
        case let .softKeyword(soft):
            soft.rawValue
        default:
            nil
        }
    }

    private static func tokenRawText(_ token: Token, interner: StringInterner) -> String {
        switch token.kind {
        case let .identifier(interned), let .backtickedIdentifier(interned):
            interner.resolve(interned)
        case let .keyword(keyword):
            keyword.rawValue
        case let .softKeyword(soft):
            soft.rawValue
        case let .stringSegment(interned):
            interner.resolve(interned)
        case .stringQuote:
            "\""
        case let .multiDollarStringQuote(dollarCount):
            // The lexer uses the same kind for both delimiters. Only the
            // opening token's source range includes the dollar prefix.
            (token.range.end.offset - token.range.start.offset > 1
                ? String(repeating: "$", count: dollarCount) : "") + "\""
        case let .multiDollarRawStringQuote(dollarCount):
            (token.range.end.offset - token.range.start.offset > 3
                ? String(repeating: "$", count: dollarCount) : "") + "\"\"\""
        case let .intLiteral(value):
            "\(value)"
        case let .longLiteral(value):
            "\(value)"
        case let .uintLiteral(value):
            "\(value)"
        case let .ulongLiteral(value):
            "\(value)"
        case let .floatLiteral(value):
            "\(value)"
        case let .doubleLiteral(value):
            "\(value)"
        case let .charLiteral(value):
            "'\(UnicodeScalar(value) ?? "?")'"
        case .rawStringQuote:
            "\"\"\""
        case .templateExprStart:
            String(repeating: "$", count: max(1, token.range.end.offset - token.range.start.offset - 1)) + "{"
        case .templateExprEnd:
            "}"
        case .templateSimpleNameStart:
            String(repeating: "$", count: max(1, token.range.end.offset - token.range.start.offset))
        case .eof:
            ""
        case let .missing(expected):
            "<missing:\(expected)>"
        case .symbol(let symbol):
            symbol.rawValue
        }
    }
}
