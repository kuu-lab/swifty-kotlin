
extension BuildASTPhase.ExpressionParser {
    func parseLambdaLiteral(
        label: InternedString? = nil,
        start: SourceLocation? = nil
    ) -> ExprID? {
        guard matches(.symbol(.lBrace)) else {
            return nil
        }
        let savedIndex = index
        guard let openBrace = consume() else {
            return nil
        }

        let (bodyTokens, end, balanced) = consumeBalancedBraceBody(fallbackEnd: openBrace.range.end)
        guard balanced else {
            index = savedIndex
            return nil
        }

        if let arrowIndex = lambdaArrowIndex(in: bodyTokens) {
            let paramTokens = Array(bodyTokens[..<arrowIndex])
            let lambdaBodySlice = bodyTokens[(arrowIndex + 1)...]

            let bodyStart = astArena.exprs.count
            let parsedBody = parseLambdaBody(bodySlice: lambdaBodySlice, fallbackStart: openBrace.range.end)
            var bodyNames = Set(lambdaBodySlice.compactMap { tokenText($0) })
            bodyNames.formUnion(astArena.exprs.dropFirst(bodyStart).compactMap { expr -> InternedString? in
                switch expr {
                case let .nameRef(name, _), let .callableRef(_, name, _): name
                default: nil
                }
            })
            let parsedParams = parseLambdaParams(from: paramTokens, avoidingNames: bodyNames)
            let range = SourceRange(start: start ?? openBrace.range.start, end: end)
            let bodyExpr = wrapLambdaDestructuring(params: parsedParams, body: parsedBody, range: range)
            let lambdaID = astArena.appendExpr(.lambdaLiteral(
                params: parsedParams.map(\.name), body: bodyExpr, label: label, range: range
            ))
            if parsedParams.contains(where: { $0.typeRef != nil }) {
                astArena.setLambdaParamTypeRefs(parsedParams.map(\.typeRef), for: lambdaID)
            }
            return lambdaID
        }

        // `{ x: -> x }` — a `:` that introduces a parameter type annotation
        // with no type before `->` is rejected by kotlinc. Without this the
        // brace falls through to statement parsing and reports a misleading
        // unresolved-name error for the body instead.
        if let arrowIndex = LeanParser.emptyLambdaParamTypeArrowIndex(in: bodyTokens, diagnostics: diagnostics) {
            diagnostics?.error(
                "KSWIFTK-PARSE-0020",
                "Expected type after ':'.",
                range: bodyTokens[arrowIndex].range
            )
        }

        let bodyExpr = parseLambdaBody(bodySlice: bodyTokens[...], fallbackStart: openBrace.range.end)
        let range = SourceRange(start: start ?? openBrace.range.start, end: end)
        return astArena.appendExpr(.lambdaLiteral(params: [], body: bodyExpr, label: label, range: range))
    }

    func parseObjectLiteral() -> ExprID? {
        guard let objectToken = consume() else {
            return nil
        }
        var superTypes: [TypeRefID] = []
        var superTypeEntries: [SuperTypeEntry] = []
        var superTypeConstructorArgs: [CallArgument] = []
        var end = objectToken.range.end
        var bodyTokens: [Token] = []

        if consumeIf(.symbol(.colon)) != nil {
            let headerStart = index
            let headerTokens = tokens[headerStart...]
            var entryStart = 0
            while entryStart < headerTokens.count {
                let entryParser = BuildASTPhase.ExpressionParser(
                    tokens: headerTokens[(headerTokens.startIndex + entryStart)...],
                    interner: interner,
                    astArena: astArena,
                    diagnostics: diagnostics,
                    recursionState: recursionState
                )
                guard let typeToken = entryParser.current(),
                      let superType = entryParser.parseTypeReference(
                        typeToken.range,
                        allowFunctionType: true,
                        recursionDepth: 0
                      )
                else {
                    index = headerTokens.startIndex + entryStart
                    break
                }
                let typeStart = typeToken.range.start
                let typeEnd = entryParser.index > entryParser.tokens.startIndex
                    ? tokens[entryParser.index - 1].range.end
                    : typeStart
                var constructorArgs: [CallArgument] = []
                var hasConstructorCallSyntax = false
                if entryParser.matches(.symbol(.lParen)) {
                    hasConstructorCallSyntax = true
                    let open = entryParser.consume()
                    constructorArgs = entryParser.parseCallArguments()
                    if let open {
                        _ = entryParser.consumeCallArgumentsClose(open: open)
                    }
                }
                let delegateMarker: LeanParser.SupertypeDelegateMarker
                if entryParser.matches(.softKeyword(.by)) {
                    delegateMarker = .at(entryParser.index - headerTokens.startIndex)
                } else {
                    delegateMarker = .none
                }
                guard let scan = LeanParser.scanSupertypeHeader(
                    in: headerTokens,
                    from: entryStart,
                    mode: .anonymousObject,
                    diagnostics: diagnostics,
                    delegateMarker: delegateMarker,
                    stopAfterFirstEntry: true
                ), let scannedEntry = scan.entries.first,
                    scannedEntry.range.lowerBound == entryStart
                else {
                    break
                }
                let entryEnd = headerTokens.startIndex + scannedEntry.range.upperBound
                let parserPositionMatchesEntry: Bool
                if case let .at(delegateIndex) = delegateMarker {
                    parserPositionMatchesEntry = delegateIndex == entryParser.index - headerTokens.startIndex
                } else {
                    parserPositionMatchesEntry = entryParser.index == entryEnd
                }
                guard parserPositionMatchesEntry else {
                    index = entryParser.index
                    break
                }

                var delegateExpression: ExprID?
                if case let .at(delegateIndex) = delegateMarker {
                    let delegateToken = headerTokens[headerTokens.startIndex + delegateIndex]
                    let delegateStart = headerTokens.startIndex + delegateIndex + 1
                    let delegateTokens = headerTokens[delegateStart..<entryEnd]
                    let delegateParser = BuildASTPhase.ExpressionParser(
                        tokens: delegateTokens,
                        interner: interner,
                        astArena: astArena,
                        diagnostics: diagnostics,
                        recursionState: recursionState
                    )
                    let diagnosticsBefore = diagnostics?.diagnostics.count ?? 0
                    delegateExpression = delegateParser.parse()
                    if delegateExpression == nil,
                       (diagnostics?.diagnostics.count ?? 0) == diagnosticsBefore
                    {
                        diagnostics?.error(
                            "KSWIFTK-PARSE-0001",
                            "Expected expression.",
                            range: delegateParser.current()?.range ?? delegateToken.range
                        )
                    }
                }

                superTypes.append(superType)
                if !constructorArgs.isEmpty {
                    superTypeConstructorArgs = constructorArgs
                }
                superTypeEntries.append(SuperTypeEntry(
                    typeRef: superType,
                    delegateExpression: delegateExpression,
                    constructorArgs: constructorArgs,
                    hasConstructorCallSyntax: hasConstructorCallSyntax,
                    range: SourceRange(start: typeStart, end: typeEnd)
                ))
                if scannedEntry.stop == .comma {
                    entryStart = scan.boundaryIndex + 1
                    index = headerTokens.startIndex + entryStart
                    continue
                }
                index = headerTokens.startIndex + scan.boundaryIndex
                break
            }
            if index > 0 {
                end = tokens[index - 1].range.end
            }
        }

        if matches(.symbol(.lBrace)), let openBrace = consume() {
            (bodyTokens, end, _) = consumeBalancedBraceBody(fallbackEnd: openBrace.range.end)
        }

        let range = SourceRange(start: objectToken.range.start, end: end)
        let declID = parseObjectLiteralDecl(
            superTypes: superTypes,
            superTypeEntries: superTypeEntries,
            superTypeConstructorArgs: superTypeConstructorArgs,
            bodyTokens: bodyTokens,
            range: range
        )
        return astArena.appendExpr(.objectLiteral(superTypes: superTypes, decl: declID, range: range))
    }

    func parseCallableReference(
        receiver: ExprID? = nil,
        receiverTypeRef: TypeRefID? = nil,
        receiverTypeRange: SourceRange? = nil
    ) -> ExprID? {
        guard let opToken = consume() else {
            return nil
        }
        guard let memberToken = current() else {
            diagnostics?.error(
                "KSWIFTK-PARSE-0014",
                "Expected an identifier after '::'.",
                range: opToken.range
            )
            return nil
        }
        let memberName: InternedString?
        if case .keyword(.class) = memberToken.kind {
            memberName = interner.intern("class")
        } else {
            memberName = tokenText(memberToken)
        }
        guard let memberName else {
            diagnostics?.error(
                "KSWIFTK-PARSE-0014",
                "Expected an identifier after '::'.",
                range: opToken.range
            )
            return nil
        }
        _ = consume()
        let range = SourceRange(
            start: receiver.flatMap { astArena.exprRange($0)?.start }
                ?? receiverTypeRange?.start
                ?? opToken.range.start,
            end: memberToken.range.end
        )
        let reference = astArena.appendExpr(.callableRef(receiver: receiver, member: memberName, range: range))
        if let receiverTypeRef {
            astArena.setCallableRefReceiverTypeRef(reference, typeRef: receiverTypeRef)
        }
        return reference
    }

    private func consumeBalancedBraceBody(
        fallbackEnd: SourceLocation
    ) -> (bodyTokens: [Token], end: SourceLocation, balanced: Bool) {
        let bodyStart = index
        var depth = 1
        var end = fallbackEnd
        while let token = current() {
            _ = consume()
            end = token.range.end
            switch token.kind {
            case .symbol(.lBrace):
                depth += 1
            case .symbol(.rBrace):
                depth -= 1
            default:
                break
            }
            if depth == 0 {
                break
            }
        }
        let bodyEnd = depth == 0 ? index - 1 : index
        return (Array(tokens[bodyStart..<bodyEnd]), end, depth == 0)
    }

    func braceGroupStartsLambdaLiteral() -> Bool {
        guard matches(.symbol(.lBrace)) else {
            return false
        }
        var depth = 0
        var offset = index
        while offset < tokens.endIndex {
            switch tokens[offset].kind {
            case .symbol(.lBrace):
                depth += 1
            case .symbol(.rBrace):
                depth -= 1
            default:
                break
            }
            if depth == 0 {
                break
            }
            offset += 1
        }
        guard depth == 0 else {
            return false
        }
        let bodyTokens = Array(tokens[(index + 1) ..< offset])
        return lambdaArrowIndex(in: bodyTokens) != nil
    }

    private func lambdaArrowIndex(in tokens: [Token]) -> Int? {
        var depth = BuildASTPhase.BracketDepth()
        var candidates: [Int] = []
        for (idx, token) in tokens.enumerated() {
            if token.kind == .symbol(.arrow), depth.isAtTopLevel {
                candidates.append(idx)
            }
            depth.track(token.kind)
        }
        // A parameter with a function type (`f: (Int) -> Int`) places an
        // extra top-level `->` inside the parameter list, while an `as`/`is`
        // function-type operand in the body (`s as (Int) -> Int`) places one
        // after it. The lambda arrow is the last `->` whose prefix is a
        // well-formed parameter list — matching kotlinc, which parses the
        // parameter list (types included) and then expects `->`.
        for candidate in candidates.reversed() {
            if isWellFormedLambdaParameterList(tokens[..<candidate]) {
                return candidate
            }
        }
        return nil
    }

    struct LambdaParam {
        let name: InternedString
        let typeRef: TypeRefID?
        let destructuringNames: [InternedString?]?
        let destructuringProperties: [InternedString?]?
        let destructuringMutableFlags: [Bool]?
        let destructuringSyntax: ForDestructuringSyntax?
    }

    private func parseLambdaParams(
        from tokens: [Token],
        avoidingNames: Set<InternedString>
    ) -> [LambdaParam] {
        guard !tokens.isEmpty else {
            return []
        }

        guard let segments = LeanParser.lambdaParameterRanges(
            in: tokens, preservingEmptyRanges: false, diagnostics: diagnostics
        ) else { return [] }

        var params: [LambdaParam] = []
        var usedNames = avoidingNames.union(tokens.compactMap { tokenText($0) })
        for (index, range) in segments.enumerated() {
            let segment = Array(tokens[range])
            if let closeIndex = lambdaDestructuringCloseIndex(in: segment[...]),
               let destructuring = extractDestructuringParameter(from: Array(segment[...closeIndex]))
            {
                var parameterName = interner.intern("__destructured_\(index)")
                while usedNames.contains(parameterName) {
                    parameterName = interner.intern(interner.resolve(parameterName) + "_")
                }
                usedNames.insert(parameterName)
                params.append(LambdaParam(
                    name: parameterName,
                    typeRef: parseLambdaParamTypeAnnotation(in: segment, after: closeIndex),
                    destructuringNames: destructuring.names,
                    destructuringProperties: destructuring.properties,
                    destructuringMutableFlags: destructuring.mutableFlags,
                    destructuringSyntax: destructuring.syntax
                ))
                continue
            }
            guard let nameIndex = segment.firstIndex(where: { token in
                token.kind.isLabelName
            }), let name = tokenText( segment[nameIndex]) else {
                continue
            }
            params.append(LambdaParam(
                name: name,
                typeRef: parseLambdaParamTypeAnnotation(in: segment, after: nameIndex),
                destructuringNames: nil,
                destructuringProperties: nil,
                destructuringMutableFlags: nil,
                destructuringSyntax: nil
            ))
        }
        return params
    }

    private func parseLambdaParamTypeAnnotation(in segment: [Token], after nameIndex: Int) -> TypeRefID? {
        let colonIndex = nameIndex + 1
        guard colonIndex < segment.count, segment[colonIndex].kind == .symbol(.colon) else {
            return nil
        }
        var options = TypeRefParserCore.Options.expressionInline
        options.allowFunctionType = true
        guard let parsed = TypeRefParserCore.parseTypeRefPrefix(
            segment[(colonIndex + 1)...],
            interner: interner,
            astArena: astArena,
            options: options,
            diagnostics: diagnostics,
            recursionDepth: recursionDepth
        ) else {
            let following = colonIndex + 1 < segment.count ? segment[colonIndex + 1] : nil
            diagnostics?.error(
                "KSWIFTK-PARSE-0020",
                "Expected type after ':'.",
                range: following?.range ?? segment[colonIndex].range
            )
            return nil
        }
        return parsed.ref
    }

    private func extractDestructuringParameter(
        from paramTokens: [Token]
    ) -> (names: [InternedString?], properties: [InternedString?], mutableFlags: [Bool], syntax: ForDestructuringSyntax)? {
        guard paramTokens.count >= 2,
              let syntax = lambdaDestructuringSyntax(for: paramTokens[0].kind),
              let closeIndex = lambdaDestructuringCloseIndex(in: paramTokens[...]),
              closeIndex == paramTokens.count - 1
        else { return nil }
        let innerTokens = Array(paramTokens.dropFirst().dropLast())
        guard isDestructuringEntries(innerTokens[...]) else { return nil }
        let entries = parseDestructuringEntries(from: innerTokens)
        return entries.names.isEmpty ? nil : (entries.names, entries.properties, entries.mutableFlags, syntax)
    }

    private func parseDestructuringEntries(
        from innerTokens: [Token]
    ) -> (names: [InternedString?], properties: [InternedString?], mutableFlags: [Bool]) {
        if let scan = leanDestructuringScan(innerTokens[...]) {
            var names: [InternedString?] = []
            var properties: [InternedString?] = []
            var declaredMutability: [Bool?] = []
            for entry in scan.entries {
                let nameToken = innerTokens[entry.nameIndex]
                if let interned = tokenText(nameToken),
                   case .identifier = nameToken.kind, interner.resolve(interned) == "_"
                {
                    names.append(nil)
                } else {
                    names.append(tokenText(nameToken))
                }
                if let propertyIndex = entry.propertyIndex {
                    properties.append(tokenText(innerTokens[propertyIndex]))
                } else {
                    properties.append(nil)
                }
                declaredMutability.append(entry.hasValVar ? entry.mutable : nil)
            }
            let hasDeclaringEntries = declaredMutability.contains { $0 != nil }
            return (names, properties, hasDeclaringEntries ? declaredMutability.map { $0 ?? false } : [])
        }
        var names: [InternedString?] = []
        var properties: [InternedString?] = []
        var declaredMutability: [Bool?] = []
        var depth = BuildASTPhase.BracketDepth()
        var entryStart = innerTokens.startIndex
        for index in innerTokens.indices {
            if innerTokens[index].kind == .symbol(.comma), depth.isAtTopLevel {
                appendDestructuringName(
                    in: innerTokens[entryStart ..< index],
                    to: &names, properties: &properties, declaredMutability: &declaredMutability
                )
                entryStart = index + 1
            }
            depth.track(innerTokens[index].kind)
        }
        appendDestructuringName(
            in: innerTokens[entryStart...],
            to: &names, properties: &properties, declaredMutability: &declaredMutability
        )
        let hasDeclaringEntries = declaredMutability.contains { $0 != nil }
        return (names, properties, hasDeclaringEntries ? declaredMutability.map { $0 ?? false } : [])
    }

    private func appendDestructuringName(
        in entry: ArraySlice<Token>,
        to names: inout [InternedString?],
        properties: inout [InternedString?],
        declaredMutability: inout [Bool?]
    ) {
        guard !entry.isEmpty else { return }
        var firstIndex = entry.startIndex
        var entryMutable: Bool?
        if entry[firstIndex].kind == .keyword(.val) || entry[firstIndex].kind == .keyword(.var) {
            entryMutable = entry[firstIndex].kind == .keyword(.var)
            firstIndex = entry.index(after: firstIndex)
        }
        guard firstIndex < entry.endIndex,
              let name = tokenText(entry[firstIndex])
        else {
            return
        }
        var property: InternedString?
        var depth = BuildASTPhase.BracketDepth()
        var scan = entry.index(after: firstIndex)
        while scan < entry.endIndex {
            if entry[scan].kind == .symbol(.assign), depth.isAtTopLevel {
                let propertyIndex = entry.index(after: scan)
                if propertyIndex < entry.endIndex,
                   let alias = tokenText(entry[propertyIndex])
                {
                    property = alias
                }
                break
            }
            depth.track(entry[scan].kind)
            scan = entry.index(after: scan)
        }
        if case .identifier = entry[firstIndex].kind, interner.resolve(name) == "_" {
            names.append(nil)
        } else {
            names.append(name)
        }
        properties.append(property)
        declaredMutability.append(entryMutable)
    }

    private func wrapLambdaDestructuring(
        params: [LambdaParam],
        body: ExprID,
        range: SourceRange
    ) -> ExprID {
        let declarations = params.compactMap { param -> ExprID? in
            guard let names = param.destructuringNames,
                  let syntax = param.destructuringSyntax
            else { return nil }
            let initializer = astArena.appendExpr(.nameRef(param.name, range))
            let declaration = astArena.appendExpr(.destructuringDecl(
                names: names, isMutable: false, initializer: initializer, range: range
            ))
            astArena.setDestructuringDeclLayout(
                DestructuringDeclLayout(
                    syntax: syntax,
                    properties: param.destructuringProperties
                        ?? Array(repeating: nil, count: names.count),
                    mutableFlags: param.destructuringMutableFlags ?? []
                ),
                for: declaration
            )
            return declaration
        }
        guard !declarations.isEmpty else { return body }
        return astArena.appendExpr(.blockExpr(
            statements: declarations, trailingExpr: body, range: range
        ))
    }

    /// (function types included). A body expression like `s as (Int) -> Int`
    /// leaves an `->` in the brace group; the strict check keeps it from being
    /// mistaken for `s as (Int)` parameters — `{ s as () -> Int }` is a lambda
    /// whose body casts `s`, and `if (c) { s as () -> Int }` is a plain block.
    private func isWellFormedLambdaParameterList(_ tokens: ArraySlice<Token>) -> Bool {
        if tokens.isEmpty { return true }
        let params = Array(tokens)
        if extractDestructuringParameter(from: params) != nil { return true }
        guard let segments = LeanParser.lambdaParameterRanges(
            in: params, preservingEmptyRanges: true, diagnostics: diagnostics
        ) else { return false }
        for range in segments {
            guard isWellFormedLambdaParamSegment(params[range]) else {
                return false
            }
        }
        return true
    }

    private func leanLambdaParamSegmentCheck(_ segment: ArraySlice<Token>) -> Bool? {
        let tokens = Array(segment)
        guard !tokens.isEmpty, tokens.count <= 64 else { return tokens.isEmpty ? false : nil }
        var words: [UInt64] = []
        var annotationEnds: [UInt64] = []
        for (index, token) in tokens.enumerated() {
            var word = lambdaParamSegmentClassCode(of: token.kind)
            if tokenText(token) != nil {
                word |= 1 << 5
            }
            words.append(word)
            if token.kind == .symbol(.at),
               let annotation = AnnotationParsingSupport.parseAnnotation(
                   from: tokens, start: index, interner: interner, allowUseSiteTarget: true
               )
            {
                annotationEnds.append(UInt64(annotation.nextIndex + 1))
            } else {
                annotationEnds.append(0)
            }
        }
        guard let scan = LeanParser.lambdaParamSegmentScan(tokenWords: words, annotationEnds: annotationEnds) else {
            return nil
        }
        guard scan.structuralValid else { return false }
        for range in scan.typeRanges {
            guard range.start < range.end, range.end <= tokens.count else { return nil }
            let typeTokens = Array(tokens[range.start ..< range.end])
            var options = TypeRefParserCore.Options.expressionInline
            options.allowFunctionType = true
            guard let parsed = TypeRefParserCore.parseTypeRefPrefix(
                typeTokens[...],
                interner: interner,
                astArena: astArena,
                options: options,
                diagnostics: nil,
                recursionDepth: recursionDepth
            ), parsed.consumed == typeTokens.count else {
                return false
            }
        }
        return true
    }

    private func lambdaParamSegmentClassCode(of kind: TokenKind) -> UInt64 {
        switch kind {
        case .symbol(.comma): return 0
        case .symbol(.assign): return 1
        case .keyword(.val): return 2
        case .keyword(.var): return 3
        case .symbol(.lParen): return 4
        case .symbol(.rParen): return 5
        case .symbol(.lBracket): return 6
        case .symbol(.rBracket): return 7
        case .symbol(.lBrace): return 8
        case .symbol(.rBrace): return 9
        case .symbol(.lessThan): return 10
        case .symbol(.greaterThan): return 11
        case .symbol(.at): return 12
        case .symbol(.colon): return 13
        case .templateExprStart: return 14
        case .templateExprEnd: return 15
        default: return 16
        }
    }

    private func isWellFormedLambdaParamSegment(_ segment: ArraySlice<Token>) -> Bool {
        if let result = leanLambdaParamSegmentCheck(segment) {
            return result
        }
        var idx = segment.startIndex
        while idx < segment.endIndex, segment[idx].kind == .symbol(.at),
              let annotation = AnnotationParsingSupport.parseAnnotation(
                  from: Array(segment), start: idx - segment.startIndex,
                  interner: interner, allowUseSiteTarget: true
              )
        {
            idx = segment.startIndex + annotation.nextIndex
        }
        guard idx < segment.endIndex else { return false }
        if lambdaDestructuringSyntax(for: segment[idx].kind) != nil {
            guard let closeIndex = lambdaDestructuringCloseIndex(in: segment[idx...]),
                  isDestructuringEntries(segment[(idx + 1)..<closeIndex])
            else {
                return false
            }
            idx = closeIndex + 1
        } else {
            guard tokenText( segment[idx]) != nil else {
                return false
            }
            idx += 1
        }
        if idx == segment.endIndex { return true }
        guard segment[idx].kind == .symbol(.colon) else { return false }
        let typeTokens = segment[(idx + 1)...]
        guard !typeTokens.isEmpty else { return false }
        var options = TypeRefParserCore.Options.expressionInline
        options.allowFunctionType = true
        guard let parsed = TypeRefParserCore.parseTypeRefPrefix(
            typeTokens,
            interner: interner,
            astArena: astArena,
            options: options,
            diagnostics: nil,
            recursionDepth: recursionDepth
        ) else {
            return false
        }
        return parsed.consumed == typeTokens.count
    }

    private func lambdaDestructuringCloseIndex(in tokens: ArraySlice<Token>) -> Int? {
        guard let openingKind = tokens.first?.kind else { return nil }
        let closingKind: TokenKind
        switch openingKind {
        case .symbol(.lParen): closingKind = .symbol(.rParen)
        case .symbol(.lBracket): closingKind = .symbol(.rBracket)
        default: return nil
        }
        var depth = 0
        for idx in tokens.indices {
            if tokens[idx].kind == openingKind {
                depth += 1
            } else if tokens[idx].kind == closingKind {
                depth -= 1
                if depth == 0 { return idx }
            }
        }
        return nil
    }

    private func lambdaDestructuringSyntax(for openingKind: TokenKind) -> ForDestructuringSyntax? {
        switch openingKind {
        case .symbol(.lParen): .parentheses
        case .symbol(.lBracket): .squareBrackets
        default: nil
        }
    }

    private func leanDestructuringScan(_ inner: ArraySlice<Token>) -> LeanParser.LambdaDestructuringScan? {
        let tokens = Array(inner)
        guard !tokens.isEmpty, tokens.count <= 32 else { return nil }
        var words: [UInt64] = []
        var annotationEnds: [UInt64] = []
        for (index, token) in tokens.enumerated() {
            var word = lambdaDestructuringClassCode(of: token.kind)
            if tokenText(token) != nil {
                word |= 1 << 5
            }
            words.append(word)
            if token.kind == .symbol(.at),
               let annotation = AnnotationParsingSupport.parseAnnotation(
                   from: tokens, start: index, interner: interner, allowUseSiteTarget: true
               )
            {
                annotationEnds.append(UInt64(annotation.nextIndex + 1))
            } else {
                annotationEnds.append(0)
            }
        }
        var typeBits: [UInt64] = []
        typeBits.reserveCapacity(tokens.count * tokens.count)
        for start in 0 ..< tokens.count {
            for end in 0 ... tokens.count {
                var bit: UInt64 = 0
                if start < end {
                    let typeTokens = Array(tokens[start ..< end])
                    var options = TypeRefParserCore.Options.expressionInline
                    options.allowFunctionType = true
                    if let parsed = TypeRefParserCore.parseTypeRefPrefix(
                        typeTokens[...],
                        interner: interner,
                        astArena: astArena,
                        options: options,
                        diagnostics: nil,
                        recursionDepth: recursionDepth
                    ), parsed.consumed == typeTokens.count {
                        bit = 1
                    }
                }
                typeBits.append(bit)
            }
        }
        return LeanParser.lambdaDestructuringScan(
            tokenWords: words, annotationEnds: annotationEnds, typeBits: typeBits
        )
    }

    private func lambdaDestructuringClassCode(of kind: TokenKind) -> UInt64 {
        switch kind {
        case .symbol(.comma): return 0
        case .symbol(.assign): return 1
        case .keyword(.val): return 2
        case .keyword(.var): return 3
        case .symbol(.lParen): return 4
        case .symbol(.rParen): return 5
        case .symbol(.lBracket): return 6
        case .symbol(.rBracket): return 7
        case .symbol(.lBrace): return 8
        case .symbol(.rBrace): return 9
        case .symbol(.lessThan): return 10
        case .symbol(.greaterThan): return 11
        case .symbol(.at): return 12
        case .symbol(.colon): return 13
        case .templateExprStart: return 14
        case .templateExprEnd: return 15
        default: return 16
        }
    }

    private func isDestructuringEntries(_ inner: ArraySlice<Token>) -> Bool {
        if let scan = leanDestructuringScan(inner) {
            return scan.valid
        }
        guard !inner.isEmpty else { return false }
        var depth = BuildASTPhase.BracketDepth()
        var entryStart = inner.startIndex
        var entryCount = 0
        var fullFormEntryCount = 0
        for idx in inner.indices {
            if inner[idx].kind == .symbol(.comma), depth.isAtTopLevel {
                let entry = inner[entryStart ..< idx]
                guard isDestructuringEntry(entry) else { return false }
                entryCount += 1
                if entry.first?.kind == .keyword(.val) || entry.first?.kind == .keyword(.var) {
                    fullFormEntryCount += 1
                }
                entryStart = idx + 1
            }
            depth.track(inner[idx].kind)
        }
        if entryStart < inner.endIndex {
            let entry = inner[entryStart...]
            guard isDestructuringEntry(entry) else { return false }
            entryCount += 1
            if entry.first?.kind == .keyword(.val) || entry.first?.kind == .keyword(.var) {
                fullFormEntryCount += 1
            }
        }
        return fullFormEntryCount == 0 || fullFormEntryCount == entryCount
    }

    private func isDestructuringEntry(_ entry: ArraySlice<Token>) -> Bool {
        guard let first = entry.first else { return false }
        let isFullForm = first.kind == .keyword(.val) || first.kind == .keyword(.var)
        let declaration = isFullForm ? entry.dropFirst() : entry
        guard let declarationName = declaration.first,
              tokenText(declarationName) != nil
        else {
            return false
        }

        var depth = BuildASTPhase.BracketDepth()
        var assignmentIndex: Int?
        for index in declaration.indices.dropFirst() {
            if declaration[index].kind == .symbol(.assign), depth.isAtTopLevel {
                assignmentIndex = index
                break
            }
            depth.track(declaration[index].kind)
        }
        if let assignmentIndex {
            guard isFullForm,
                  isWellFormedLambdaParamSegment(declaration[declaration.startIndex ..< assignmentIndex])
            else {
                return false
            }
            let property = declaration.index(after: assignmentIndex)
            return property < declaration.endIndex
                && declaration.index(after: property) == declaration.endIndex
                && tokenText(declaration[property]) != nil
        }

        return isWellFormedLambdaParamSegment(declaration)
    }

}
