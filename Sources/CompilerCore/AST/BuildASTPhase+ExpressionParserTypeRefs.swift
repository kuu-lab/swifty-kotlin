
extension BuildASTPhase.ExpressionParser {
    func looksLikeFunctionTypeCallableReferenceReceiver(from startIndex: Int) -> Bool {
        guard startIndex < tokens.endIndex,
              tokens[startIndex].kind == .symbol(.lParen)
        else {
            return false
        }

        var parenthesisDepth = 0
        var braceDepth = 0
        var typeArgumentDepth = 0
        var hasFunctionArrow = false
        var cursor = startIndex
        while cursor < tokens.endIndex {
            switch tokens[cursor].kind {
            case .symbol(.lParen):
                parenthesisDepth += 1
            case .symbol(.rParen):
                parenthesisDepth -= 1
                if parenthesisDepth == 0 {
                    var separatorIndex = cursor + 1
                    if separatorIndex < tokens.endIndex,
                       tokens[separatorIndex].kind == .symbol(.question)
                    {
                        separatorIndex += 1
                    }
                    return hasFunctionArrow
                        && separatorIndex < tokens.endIndex
                        && tokens[separatorIndex].kind == .symbol(.doubleColon)
                }
                if parenthesisDepth < 0 { return false }
            case .symbol(.lBrace):
                braceDepth += 1
            case .symbol(.rBrace):
                braceDepth = max(0, braceDepth - 1)
            case .symbol(.lessThan):
                if braceDepth == 0 { typeArgumentDepth += 1 }
            case .symbol(.greaterThan):
                if typeArgumentDepth > 0 { typeArgumentDepth -= 1 }
            case .symbol(.arrow):
                if braceDepth == 0, typeArgumentDepth == 0 { hasFunctionArrow = true }
            default:
                break
            }
            cursor += 1
        }
        return false
    }

    func tryParseCallableReferenceTypeReceiver(
        from startIndex: Int,
        functionTypeOnly: Bool = false
    ) -> (expr: ExprID?, typeRef: TypeRefID, range: SourceRange)? {
        guard let parsed = TypeRefParserCore.parseTypeRefPrefix(
            tokens[startIndex...],
            interner: interner,
            astArena: astArena,
            options: .declaration,
            recursionDepth: recursionDepth
        ),
            let typeRef = astArena.typeRef(parsed.ref),
            startIndex + parsed.consumed < tokens.endIndex,
            tokens[startIndex + parsed.consumed].kind == .symbol(.doubleColon),
            // The `::` must lie at or ahead of the parser's current position.
            // A `::` behind `index` was already folded into the expression
            // (e.g. the `::class` in `T::class.findAssociatedObject<A>()`), so
            // re-walking it would rewind `index` and loop forever.
            startIndex + parsed.consumed >= index
        else {
            return nil
        }
        if functionTypeOnly {
            guard case .functionType = typeRef else { return nil }
        }
        let endIndex = startIndex + parsed.consumed
        let range = SourceRange(start: tokens[startIndex].range.start, end: tokens[endIndex - 1].range.end)
        let receiver: ExprID?
        switch typeRef {
        case .named, .qualifiedNamed:
            guard let name = typeRef.namedType?.path.last else { return nil }
            receiver = astArena.appendExpr(.nameRef(name, range))
        case .functionType:
            receiver = nil
        default:
            return nil
        }
        index = endIndex
        return (receiver, parsed.ref, range)
    }

    func parseTypeReference(
        _ fallbackRange: SourceRange,
        allowFunctionType: Bool = false,
        recursionDepth: Int? = nil
    ) -> TypeRefID? {
        _ = fallbackRange
        var options = TypeRefParserCore.Options.expressionInline
        options.allowFunctionType = allowFunctionType
        guard let parsed = TypeRefParserCore.parseTypeRefPrefix(
            tokens[index...],
            interner: interner,
            astArena: astArena,
            options: options,
            diagnostics: diagnostics,
            recursionDepth: recursionDepth ?? self.recursionDepth
        ) else {
            return nil
        }
        index += parsed.consumed
        return parsed.ref
    }

    private func classifyExplicitTypeArgToken(_ kind: TokenKind) -> UInt64 {
        switch kind {
        case .symbol(.lessThan): return 1
        case .symbol(.greaterThan): return 2
        case .symbol(.comma): return 3
        default: return 0
        }
    }

    /// Lean-driven scan path: comma boundaries and the close position come
    /// from the verified scan; type widths are precomputed per position by
    /// measuring a diagnostics-free parse, and the accepted positions are
    /// re-parsed with real diagnostics to build the refs.
    private func leanTryParseExplicitTypeArgs(
        savedIndex: Int,
        options: TypeRefParserCore.Options
    ) -> [TypeRefID]?? {
        let startOfLessThan = index
        let window = min(tokens.count - startOfLessThan, 256)
        guard window > 0 else { return nil }
        var input: [UInt64] = [UInt64(window)]
        input.reserveCapacity(1 + 2 * window)
        for offset in 0 ..< window {
            let pos = startOfLessThan + offset
            input.append(classifyExplicitTypeArgToken(tokens[pos].kind))
            var width: UInt64 = 0
            if offset > 0 {
                var measureOptions = options
                measureOptions.allowFunctionType = true
                if let measured = TypeRefParserCore.parseTypeRefPrefix(
                    tokens[pos...],
                    interner: interner,
                    astArena: astArena,
                    options: measureOptions,
                    diagnostics: nil,
                    recursionDepth: recursionDepth
                ) {
                    width = UInt64(measured.consumed)
                }
            }
            input.append(width)
        }
        guard let scanOutcome = LeanParser.explicitTypeArgsScan(input) else { return nil }
        guard let outcome = scanOutcome else {
            return .some(nil)
        }
        var refs: [TypeRefID] = []
        for relPos in outcome.typePositions {
            let absPos = startOfLessThan + relPos
            guard absPos < tokens.count,
                  let parsed = TypeRefParserCore.parseTypeRefPrefix(
                      tokens[absPos...],
                      interner: interner,
                      astArena: astArena,
                      options: options,
                      diagnostics: diagnostics,
                      recursionDepth: recursionDepth
                  )
            else {
                return .some(nil)
            }
            refs.append(parsed.ref)
        }
        index = startOfLessThan + outcome.consumed
        return .some(refs)
    }

    func tryParseExplicitTypeArgs() -> [TypeRefID]? {
        guard matches(.symbol(.lessThan)) else { return nil }
        let savedIndex = index
        var options = TypeRefParserCore.Options.expressionInline
        options.allowFunctionType = true
        if tokens.count - index <= 256,
           let leanResult = leanTryParseExplicitTypeArgs(savedIndex: savedIndex, options: options)
        {
            if leanResult == nil {
                index = savedIndex
            }
            return leanResult
        }
        _ = consume()
        var refs: [TypeRefID] = []
        while true {
            guard let token = current() else {
                index = savedIndex
                return nil
            }
            if token.kind == .symbol(.greaterThan) {
                if refs.isEmpty {
                    index = savedIndex
                    return nil
                }
                _ = consume()
                return refs
            }
            if !refs.isEmpty {
                guard consumeIf(.symbol(.comma)) != nil else {
                    index = savedIndex
                    return nil
                }
                if matches(.symbol(.greaterThan)) {
                    _ = consume()
                    return refs
                }
            }
            guard let parsed = TypeRefParserCore.parseTypeRefPrefix(
                tokens[index...],
                interner: interner,
                astArena: astArena,
                options: options,
                diagnostics: diagnostics,
                recursionDepth: recursionDepth
            ) else {
                index = savedIndex
                return nil
            }
            index += parsed.consumed
            refs.append(parsed.ref)
        }
    }

}
