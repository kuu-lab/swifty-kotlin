
extension BuildASTPhase.ExpressionParser {
    func looksLikeFunctionTypeCallableReferenceReceiver(from startIndex: Int) -> Bool {
        let scan = LeanParser.functionTypeCallableReceiverScan(
            tokenKinds: tokens[startIndex...].map(\.kind)
        )
        return scan?.matched ?? false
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

    func tryParseExplicitTypeArgs() -> [TypeRefID]? {
        guard matches(.symbol(.lessThan)) else { return nil }
        let savedIndex = index
        var options = TypeRefParserCore.Options.expressionInline
        options.allowFunctionType = true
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
