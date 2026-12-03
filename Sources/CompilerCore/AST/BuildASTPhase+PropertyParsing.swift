
extension BuildASTPhase {
    func declarationPropertyName(
        from nodeID: NodeID,
        in arena: SyntaxArena,
        interner: StringInterner
    ) -> InternedString {
        let tokens = propertyHeadTokens(from: nodeID, in: arena, interner: interner)
        var sawValOrVar = false
        for token in tokens {
            switch token.kind {
            case .keyword(.val), .keyword(.var):
                sawValOrVar = true
                continue
            default:
                break
            }
            guard sawValOrVar,
                  let name = internedIdentifier(from: token, interner: interner)
            else {
                continue
            }
            return name
        }
        return declarationName(from: nodeID, in: arena, interner: interner)
    }

    func declarationIsVar(from nodeID: NodeID, in arena: SyntaxArena) -> Bool {
        for child in arena.children(of: nodeID) {
            if case let .token(tokenID) = child,
               let token = resolveToken(tokenID, in: arena),
               token.kind == .keyword(.var)
            {
                return true
            }
        }
        return false
    }

    func declarationPropertyInitializer(
        from nodeID: NodeID,
        in arena: SyntaxArena,
        interner: StringInterner,
        astArena: ASTArena
    ) -> ExprID? {
        let tokens = propertyHeadTokens(from: nodeID, in: arena, interner: interner, includingTrailingLambdaTokens: true)
        guard !tokens.isEmpty else {
            return nil
        }

        var assignIndex: Int?
        var depth = BracketDepth()
        for (index, token) in tokens.enumerated() {
            if case .softKeyword(.by) = token.kind, depth.isAtTopLevel {
                return nil
            }
            if token.kind == .symbol(.assign), depth.isAtTopLevel {
                assignIndex = index
                break
            }
            depth.track(token.kind)
        }

        guard let assignIndex else {
            return nil
        }
        let start = assignIndex + 1
        guard start < tokens.count else {
            return nil
        }
        let exprTokens = filterTopLevelSemicolons(tokens[start...])
        guard !exprTokens.isEmpty else {
            return nil
        }
        let parser = ExpressionParser(
            tokens: exprTokens[...], interner: interner, astArena: astArena, diagnostics: diagnostics
        )
        return parser.parse()
    }

    func declarationPropertyAccessors(
        from nodeID: NodeID,
        in arena: SyntaxArena,
        interner: StringInterner,
        astArena: ASTArena
    ) -> (getter: PropertyAccessorDecl?, setter: PropertyAccessorDecl?) {
        var getter: PropertyAccessorDecl?
        var setter: PropertyAccessorDecl?

        if let accessorBlockID = arena.children(of: nodeID).compactMap({ child -> NodeID? in
            guard case let .node(childID) = child,
                  arena.node(childID).kind == .block
            else {
                return nil
            }
            return childID
        }).first {
            let directTokens = collectDirectTokens(from: nodeID, in: arena)
            var foundSiblingBlockAccessor = false
            if inlineAccessorStartIndex(in: directTokens, bodyIsSiblingBlock: true) != nil {
                let siblingResult = siblingBlockAccessors(
                    from: nodeID, in: arena, interner: interner, astArena: astArena
                )
                getter = siblingResult.getter
                setter = siblingResult.setter
                foundSiblingBlockAccessor = getter != nil || setter != nil
            }
            // A block after an initializer or delegate belongs to that expression.
            // Its object members must not become accessors of the outer property.
            let hasInitializerOrDelegate = directTokens.contains {
                $0.kind == .symbol(.assign) || $0.kind == .softKeyword(.by)
            }
            if !foundSiblingBlockAccessor, !hasInitializerOrDelegate {
                for child in arena.children(of: accessorBlockID) {
                    processAccessorChild(
                        child,
                        in: arena,
                        interner: interner,
                        astArena: astArena,
                        getter: &getter,
                        setter: &setter
                    )
                }
                return (getter, setter)
            }
        }

        var hasAccessorNode = false
        var pendingAccessorPrefixTokens: [Token]?
        for child in arena.children(of: nodeID) {
            if case let .node(childID) = child,
               arena.node(childID).kind == .propertyAccessor
            {
                let firstToken = collectTokens(from: childID, in: arena).first
                if let firstToken, case .softKeyword(.field) = firstToken.kind {
                    continue
                }
                hasAccessorNode = true
                if pendingAccessorPrefixTokens == nil {
                    pendingAccessorPrefixTokens = headTrailingAccessorModifierTokens(
                        from: nodeID, in: arena, interner: interner
                    )
                }
                var prefixTokens = pendingAccessorPrefixTokens ?? []
                pendingAccessorPrefixTokens = []
                if let last = prefixTokens.last,
                   last.range.end.offset > arena.node(childID).range.start.offset
                {
                    prefixTokens = []
                }
                let hasBlock = arena.children(of: childID).contains { child in
                    if case let .node(grandchildID) = child {
                        return arena.node(grandchildID).kind == .block
                    }
                    return false
                }
                if hasBlock {
                    processPropertyAccessorWithBlock(
                        childID,
                        in: arena,
                        interner: interner,
                        astArena: astArena,
                        leadingPrefixTokens: prefixTokens,
                        getter: &getter,
                        setter: &setter
                    )
                } else {
                    let result = parseInlineAccessors(
                        from: prefixTokens + collectTokens(from: childID, in: arena),
                        nodeRange: arena.node(childID).range,
                        interner: interner, astArena: astArena,
                        isAccessorNode: true
                    )
                    if getter == nil { getter = result.getter }
                    if setter == nil { setter = result.setter }
                }
            }
        }
        if hasAccessorNode {
            // A semicolon can split accessors asymmetrically: the first inline
            // accessor remains as direct tokens on the property node while a
            // following accessor is wrapped in its own `.propertyAccessor`
            // child. Parse that direct-token prefix as well, otherwise a
            // `var` with `get() ...; set(...) ...` loses its getter entirely.
            let directTokens = collectDirectTokens(from: nodeID, in: arena)
            if inlineAccessorStartIndex(in: directTokens) != nil {
                let directAccessorTokens = directTokens
                let directResult = parseInlineAccessors(
                    from: directAccessorTokens,
                    nodeRange: arena.node(nodeID).range,
                    interner: interner,
                    astArena: astArena
                )
                if getter == nil { getter = directResult.getter }
                if setter == nil { setter = directResult.setter }
            }
            return (getter, setter)
        }

        if getter != nil || setter != nil {
            return (getter, setter)
        }
        let allTokens = collectTokens(from: nodeID, in: arena)
        return parseInlineAccessors(from: allTokens, nodeRange: arena.node(nodeID).range, interner: interner, astArena: astArena)
    }

    private func classifyInlineAccessorToken(_ kind: TokenKind) -> UInt64 {
        switch kind {
        case .softKeyword(.get): return 1
        case .softKeyword(.set): return 2
        case .symbol(.dot): return 3
        case .symbol(.questionDot): return 4
        case .symbol(.lParen): return 5
        case .symbol(.rParen): return 6
        case .symbol(.colon): return 7
        case .symbol(.assign): return 8
        case .symbol(.lBrace): return 9
        case .symbol(.rBrace): return 10
        case .symbol(.semicolon): return 11
        case .symbol(.lessThan): return 12
        case .symbol(.greaterThan): return 13
        case .symbol(.lBracket): return 14
        case .symbol(.rBracket): return 15
        case .templateExprStart: return 16
        case .templateExprEnd: return 17
        case .keyword(.val), .keyword(.var): return 18
        case .softKeyword(.by): return 19
        case .keyword(.public), .keyword(.private), .keyword(.internal),
             .keyword(.protected), .keyword(.inline):
            return 20
        default: return 0
        }
    }

    func inlineAccessorStartIndex(in tokens: [Token], bodyIsSiblingBlock: Bool = false) -> Int? {
        if tokens.count <= 4096 {
            var input: [UInt64] = [UInt64(tokens.count), bodyIsSiblingBlock ? 1 : 0]
            input.reserveCapacity(2 + tokens.count)
            for token in tokens {
                input.append(classifyInlineAccessorToken(token.kind))
            }
            if let result = LeanParser.inlineAccessorScan(input) {
                return result == 0 ? nil : result - 1
            }
        }
        return inlineAccessorStartIndexFallback(in: tokens, bodyIsSiblingBlock: bodyIsSiblingBlock)
    }

    private func inlineAccessorStartIndexFallback(in tokens: [Token], bodyIsSiblingBlock: Bool = false) -> Int? {
        for (index, token) in tokens.enumerated() {
            let isAccessorKeyword = switch token.kind {
            case .softKeyword(.get), .softKeyword(.set):
                true
            default:
                false
            }
            guard isAccessorKeyword else { continue }
            if index > 0 {
                switch tokens[index - 1].kind {
                case .symbol(.dot), .symbol(.questionDot):
                    continue
                default:
                    break
                }
            }
            if case .softKeyword(.set) = token.kind,
               isBareDefaultSetter(in: tokens[...], at: index)
            {
                return index
            }
            guard index + 1 < tokens.count,
                  tokens[index + 1].kind == .symbol(.lParen)
            else {
                continue
            }
            let afterClose = skipBalancedBracket(
                in: tokens,
                from: index + 1,
                open: .symbol(.lParen),
                close: .symbol(.rParen)
            )
            guard afterClose > index + 1 else {
                continue
            }
            var bodyStart = afterClose
            if bodyStart < tokens.count, tokens[bodyStart].kind == .symbol(.colon) {
                bodyStart += 1
                var typeDepth = BracketDepth()
                while bodyStart < tokens.count {
                    if typeDepth.isAtTopLevel {
                        switch tokens[bodyStart].kind {
                        case .symbol(.assign), .symbol(.lBrace):
                            break
                        default:
                            typeDepth.track(tokens[bodyStart].kind)
                            bodyStart += 1
                            continue
                        }
                        break
                    }
                    typeDepth.track(tokens[bodyStart].kind)
                    bodyStart += 1
                }
            }
            guard bodyStart < tokens.count else {
                if bodyIsSiblingBlock { return index }
                continue
            }
            switch tokens[bodyStart].kind {
            case .symbol(.assign), .symbol(.lBrace):
                return index
            default:
                continue
            }
        }
        return nil
    }

    private func isBareDefaultSetter(in tokens: ArraySlice<Token>, at index: Int) -> Bool {
        guard tokens.indices.contains(index),
              case .softKeyword(.set) = tokens[index].kind
        else {
            return false
        }

        let afterSetter = tokens.index(after: index)
        if afterSetter < tokens.endIndex {
            guard tokens[afterSetter].kind == .symbol(.semicolon),
                  tokens.index(after: afterSetter) == tokens.endIndex
            else {
                return false
            }
        }

        guard let propertyIndex = tokens[..<index].lastIndex(where: {
            $0.kind == .keyword(.val) || $0.kind == .keyword(.var)
        }) else {
            return false
        }

        var sawTypeSeparator = false
        var sawTypeToken = false
        var depth = BracketDepth()
        for token in tokens[(propertyIndex + 1) ..< index] {
            if depth.isAtTopLevel {
                switch token.kind {
                case .symbol(.colon):
                    sawTypeSeparator = true
                case .symbol(.assign), .softKeyword(.by):
                    return false
                default:
                    break
                }
                if sawTypeSeparator {
                    switch token.kind {
                    case .keyword(.public), .keyword(.private), .keyword(.internal),
                         .keyword(.protected), .keyword(.inline):
                        break
                    default:
                        sawTypeToken = true
                    }
                }
            }
            depth.track(token.kind)
        }
        return sawTypeSeparator && sawTypeToken
    }

    private func accessorVisibility(in tokensBeforeAccessor: [Token]) -> Visibility? {
        let propertyStart = tokensBeforeAccessor.lastIndex { token in
            token.kind == .keyword(.val) || token.kind == .keyword(.var)
        }
        let previousAccessor = tokensBeforeAccessor.lastIndex { token in
            token.kind == .softKeyword(.get) || token.kind == .softKeyword(.set)
        }
        let startIndex = max(propertyStart ?? -1, previousAccessor ?? -1) + 1

        for token in tokensBeforeAccessor.dropFirst(startIndex).reversed() {
            guard case let .keyword(keyword) = token.kind else { continue }
            switch keyword {
            case .public: return .public
            case .private: return .private
            case .internal: return .internal
            case .protected: return .protected
            default: continue
            }
        }
        return nil
    }

    private func accessorIsInline(in tokensBeforeAccessor: [Token]) -> Bool {
        let start = tokensBeforeAccessor.lastIndex {
            $0.kind == .keyword(.val) || $0.kind == .keyword(.var)
                || $0.kind == .softKeyword(.get) || $0.kind == .softKeyword(.set)
        }.map { $0 + 1 } ?? 0
        var depth = BracketDepth()
        for index in start ..< tokensBeforeAccessor.count {
            let token = tokensBeforeAccessor[index]
            let isNameToken = index > start
                && (tokensBeforeAccessor[index - 1].kind == .symbol(.at)
                    || tokensBeforeAccessor[index - 1].kind == .symbol(.dot)
                    || tokensBeforeAccessor[index - 1].kind == .symbol(.colon)
                    || tokensBeforeAccessor[index - 1].kind == .symbol(.arrow)
                    || tokensBeforeAccessor[index - 1].kind == .symbol(.assign))
            if depth.isAtTopLevel, token.kind == .keyword(.inline), !isNameToken { return true }
            depth.track(token.kind)
        }
        return false
    }

    private func accessorAnnotations(from tokens: [Token], interner: StringInterner) -> [AnnotationNode] {
        for start in tokens.indices where tokens[start].kind == .symbol(.at) {
            var index = start
            var annotations: [AnnotationNode] = []
            var reachesEnd = true
            while index < tokens.count {
                if tokens[index].kind == .symbol(.at),
                   let parsed = AnnotationParsingSupport.parseAnnotation(
                       from: tokens, start: index, interner: interner, allowUseSiteTarget: true
                   ) {
                    annotations.append(parsed.annotation)
                    index = parsed.nextIndex
                } else if isAccessorModifierKeyword(tokens[index].kind) {
                    index += 1
                } else {
                    reachesEnd = false
                    break
                }
            }
            if reachesEnd, index == tokens.count, !annotations.isEmpty { return annotations }
        }
        return []
    }

    private func parseInlineAccessors(
        from allTokens: [Token],
        nodeRange: SourceRange,
        interner: StringInterner,
        astArena: ASTArena,
        isAccessorNode: Bool = false
    ) -> (getter: PropertyAccessorDecl?, setter: PropertyAccessorDecl?) {
        var getter: PropertyAccessorDecl?
        var setter: PropertyAccessorDecl?
        var remaining = allTokens[...]

        while let startIdx = topLevelAccessorKeywordIndex(in: remaining) {
            let tokensBeforeAccessor = Array(remaining[..<startIdx])
            let annotations = accessorAnnotations(from: tokensBeforeAccessor, interner: interner)
            let token = remaining[startIdx]
            let kind: PropertyAccessorKind
            switch token.kind {
            case .softKeyword(.get): kind = .getter
            case .softKeyword(.set): kind = .setter
            default:
                remaining = remaining[(startIdx + 1)...]
                continue
            }

            let hasParameterList = startIdx + 1 < remaining.endIndex
                && remaining[startIdx + 1].kind == .symbol(.lParen)
            let explicitAccessorVisibility = accessorVisibility(in: tokensBeforeAccessor)
            if !hasParameterList,
               isAccessorNode || (kind == .setter
                   && (explicitAccessorVisibility != nil || isBareDefaultSetter(in: remaining, at: startIdx)))
            {
                let accessor = PropertyAccessorDecl(
                    range: isAccessorNode ? nodeRange : token.range,
                    kind: kind,
                    annotations: annotations,
                    visibility: explicitAccessorVisibility
                )
                switch kind {
                case .getter: if getter == nil { getter = accessor }
                case .setter: if setter == nil { setter = accessor }
                }
                remaining = remaining[(startIdx + 1)...]
                continue
            }
            guard hasParameterList else {
                remaining = remaining[(startIdx + 1)...]
                continue
            }
            let accessorTokens = Array(remaining[startIdx...])
            diagnoseUnexpectedGetterParameters(kind: kind, headerTokens: accessorTokens)

            var closeParenIdx = startIdx + 2
            var depth = 1
            while closeParenIdx < remaining.endIndex {
                if remaining[closeParenIdx].kind == .symbol(.lParen) { depth += 1 }
                if remaining[closeParenIdx].kind == .symbol(.rParen) {
                    depth -= 1
                    if depth == 0 { break }
                }
                closeParenIdx += 1
            }
            guard closeParenIdx < remaining.endIndex else {
                remaining = remaining[(startIdx + 1)...]
                continue
            }

            let parameterName: InternedString?
            if kind == .setter {
                let parenTokens = Array(remaining[(startIdx + 1) ... closeParenIdx])
                parameterName = setterParameterName(from: parenTokens, interner: interner)
            } else {
                parameterName = nil
            }

            var afterParen = closeParenIdx + 1
            if afterParen < remaining.endIndex,
               remaining[afterParen].kind == .symbol(.colon)
            {
                let colonToken = remaining[afterParen]
                afterParen += 1
                var sawTypeToken = false
                var typeDepth = BracketDepth()
                while afterParen < remaining.endIndex {
                    if typeDepth.isAtTopLevel {
                        switch remaining[afterParen].kind {
                        case .symbol(.assign), .symbol(.lBrace):
                            break
                        default:
                            typeDepth.track(remaining[afterParen].kind)
                            sawTypeToken = true
                            afterParen += 1
                            continue
                        }
                        break
                    }
                    typeDepth.track(remaining[afterParen].kind)
                    sawTypeToken = true
                    afterParen += 1
                }
                if !sawTypeToken {
                    let following = afterParen < remaining.endIndex ? remaining[afterParen] : nil
                    diagnostics?.error(
                        "KSWIFTK-PARSE-0020",
                        "Expected type after ':'.",
                        range: following?.range ?? colonToken.range
                    )
                }
            }
            let body: FunctionBody
            if afterParen < remaining.endIndex,
               remaining[afterParen].kind == .symbol(.assign)
            {
                let exprStart = afterParen + 1
                var exprEnd = remaining.endIndex
                var bodyDepth = BracketDepth()
                let bodyTokens = Array(remaining)
                let exprStartOffset = exprStart - remaining.startIndex
                for bodyIndex in exprStartOffset ..< bodyTokens.endIndex {
                    let token = bodyTokens[bodyIndex]
                    switch token.kind {
                    case .softKeyword(.get), .softKeyword(.set):
                        let precededByNavigation = bodyIndex > exprStartOffset
                            && (bodyTokens[bodyIndex - 1].kind == .symbol(.dot)
                                || bodyTokens[bodyIndex - 1].kind == .symbol(.questionDot)
                                || bodyTokens[bodyIndex - 1].kind == .symbol(.doubleColon))
                        if bodyDepth.isAtTopLevel,
                           !precededByNavigation,
                           isAccessorHeader(in: bodyTokens, at: bodyIndex)
                        {
                            exprEnd = remaining.startIndex + bodyIndex
                        }
                    default:
                        break
                    }
                    if exprEnd != remaining.endIndex { break }
                    bodyDepth.track(token.kind)
                }
                let exprTokens = Array(remaining[exprStart ..< exprEnd])
                if !exprTokens.isEmpty {
                    let parser = ExpressionParser(
                        tokens: ArraySlice(exprTokens), interner: interner, astArena: astArena,
                        diagnostics: diagnostics
                    )
                    if let exprID = parser.parse(),
                       let range = astArena.exprRange(exprID)
                    {
                        body = .expr(exprID, range)
                    } else {
                        body = .unit
                    }
                } else {
                    body = .unit
                }
                remaining = remaining[exprEnd...]
            } else if afterParen < remaining.endIndex,
                      remaining[afterParen].kind == .symbol(.lBrace)
            {
                var depth = 1
                var braceEnd = afterParen + 1
                while braceEnd < remaining.endIndex, depth > 0 {
                    if remaining[braceEnd].kind == .symbol(.lBrace) { depth += 1 }
                    if remaining[braceEnd].kind == .symbol(.rBrace) { depth -= 1 }
                    braceEnd += 1
                }
                // Parse the braces as a statement block: a single-expression
                // parse would keep only the first of `{ a(); b = v }`'s
                // statements and silently drop the rest.
                let blockTokens = Array(remaining[afterParen ..< braceEnd])
                if let blockExprID = ExpressionParser(
                    tokens: ArraySlice(blockTokens), interner: interner, astArena: astArena,
                    diagnostics: diagnostics
                ).parseBlockExpression(),
                    case let .blockExpr(statements, trailingExpr, blockRange)? = astArena.expr(blockExprID)
                {
                    body = .block(statements + (trailingExpr.map { [$0] } ?? []), blockRange)
                } else {
                    body = .unit
                }
                remaining = remaining[braceEnd...]
            } else {
                body = .unit
                remaining = remaining[afterParen...]
            }

            let accessorEndIndex = remaining.startIndex
            let lastConsumed = accessorEndIndex > startIdx ? allTokens[accessorEndIndex - 1] : token
            let accessorRange = SourceRange(start: token.range.start, end: lastConsumed.range.end)
            let accessor = PropertyAccessorDecl(
                range: accessorRange,
                kind: kind,
                annotations: annotations,
                visibility: accessorVisibility(in: tokensBeforeAccessor),
                isInline: accessorIsInline(in: tokensBeforeAccessor),
                parameterName: parameterName,
                returnType: accessorReturnType(
                    from: accessorTokens,
                    kind: kind,
                    interner: interner,
                    astArena: astArena
                ),
                body: body
            )
            switch kind {
            case .getter:
                if getter == nil { getter = accessor }
            case .setter:
                if setter == nil { setter = accessor }
            }
        }

        return (getter, setter)
    }

    private func isAccessorHeader(in tokens: [Token], at start: Int) -> Bool {
        guard start + 1 < tokens.endIndex,
              tokens[start + 1].kind == .symbol(.lParen)
        else {
            return false
        }

        let isGetter: Bool
        switch tokens[start].kind {
        case .softKeyword(.get): isGetter = true
        case .softKeyword(.set): isGetter = false
        default: return false
        }

        let afterClose = skipBalancedBracket(
            in: tokens,
            from: start + 1,
            open: .symbol(.lParen),
            close: .symbol(.rParen)
        )
        guard afterClose > start + 2 else { return false }

        if isGetter, afterClose != start + 3 { return false }

        var bodyStart = afterClose
        if bodyStart < tokens.endIndex,
           tokens[bodyStart].kind == .symbol(.colon)
        {
            bodyStart += 1
            var typeDepth = BracketDepth()
            while bodyStart < tokens.endIndex {
                if typeDepth.isAtTopLevel {
                    switch tokens[bodyStart].kind {
                    case .symbol(.assign), .symbol(.lBrace):
                        break
                    default:
                        typeDepth.track(tokens[bodyStart].kind)
                        bodyStart += 1
                        continue
                    }
                    break
                }
                typeDepth.track(tokens[bodyStart].kind)
                bodyStart += 1
            }
        }

        guard bodyStart < tokens.endIndex else { return false }
        switch tokens[bodyStart].kind {
        case .symbol(.assign), .symbol(.lBrace):
            return true
        default:
            return false
        }
    }

    func accessorReturnType(
        from tokens: [Token],
        kind: PropertyAccessorKind,
        interner: StringInterner,
        astArena: ASTArena
    ) -> TypeRefID? {
        guard kind == .getter,
              let openParenIndex = tokens.firstIndex(where: { $0.kind == .symbol(.lParen) })
        else {
            return nil
        }
        let afterParen = skipBalancedBracket(
            in: tokens,
            from: openParenIndex,
            open: .symbol(.lParen),
            close: .symbol(.rParen)
        )
        guard afterParen < tokens.endIndex,
              tokens[afterParen].kind == .symbol(.colon)
        else {
            return nil
        }

        let typeStart = afterParen + 1
        var typeEnd = typeStart
        var depth = BracketDepth()
        while typeEnd < tokens.endIndex {
            let token = tokens[typeEnd]
            if depth.isAtTopLevel {
                switch token.kind {
                case .symbol(.assign), .symbol(.lBrace), .symbol(.semicolon),
                     .softKeyword(.get), .softKeyword(.set):
                    return parseTypeRef(
                        from: Array(tokens[typeStart ..< typeEnd]),
                        interner: interner,
                        astArena: astArena
                    )
                default:
                    break
                }
            }
            depth.track(token.kind)
            typeEnd += 1
        }
        return parseTypeRef(
            from: Array(tokens[typeStart ..< typeEnd]),
            interner: interner,
            astArena: astArena
        )
    }

    private func topLevelAccessorKeywordIndex(in tokens: ArraySlice<Token>) -> Int? {
        var depth = BracketDepth()
        for index in tokens.indices {
            let token = tokens[index]
            if depth.isBracketBraceParenTopLevel,
               token.kind == .softKeyword(.get) || token.kind == .softKeyword(.set) {
                if index > tokens.startIndex {
                    switch tokens[index - 1].kind {
                    case .symbol(.dot), .symbol(.questionDot):
                        continue
                    default:
                        break
                    }
                }
                return index
            }
            depth.track(token.kind)
        }
        return nil
    }

    private func headTrailingAccessorModifierTokens(
        from nodeID: NodeID,
        in arena: SyntaxArena,
        interner: StringInterner
    ) -> [Token] {
        let directTokens = collectDirectTokens(from: nodeID, in: arena)
        guard let start = trailingAccessorModifierStart(in: directTokens, interner: interner) else {
            return []
        }
        return Array(directTokens[start...])
    }

    private func processPropertyAccessorWithBlock(
        _ accessorNodeID: NodeID,
        in arena: SyntaxArena,
        interner: StringInterner,
        astArena: ASTArena,
        leadingPrefixTokens: [Token] = [],
        getter: inout PropertyAccessorDecl?,
        setter: inout PropertyAccessorDecl?
    ) {
        let rawHeaderTokens = leadingPrefixTokens + collectDirectTokens(from: accessorNodeID, in: arena).filter { token in
            token.kind != .symbol(.semicolon)
        }
        guard let accessorStart = inlineAccessorStartIndex(in: rawHeaderTokens, bodyIsSiblingBlock: true) else { return }
        let annotations = annotationsFromTokens(Array(rawHeaderTokens[..<accessorStart]), interner: interner)
        let headerTokens = Array(rawHeaderTokens[accessorStart...])
        guard let firstToken = headerTokens.first else { return }

        let kind: PropertyAccessorKind
        switch firstToken.kind {
        case .softKeyword(.get): kind = .getter
        case .softKeyword(.set): kind = .setter
        default: return
        }
        diagnoseUnexpectedGetterParameters(kind: kind, headerTokens: headerTokens)

        let parameterName: InternedString? = kind == .setter
            ? setterParameterName(from: headerTokens, interner: interner)
            : nil

        let body = accessorBody(
            statementID: accessorNodeID,
            headerTokens: headerTokens,
            in: arena,
            interner: interner,
            astArena: astArena
        )
        let accessor = PropertyAccessorDecl(
            range: arena.node(accessorNodeID).range,
            kind: kind,
            annotations: annotations,
            visibility: accessorVisibility(in: Array(rawHeaderTokens[..<accessorStart])),
            isInline: accessorIsInline(in: Array(rawHeaderTokens[..<accessorStart])),
            parameterName: parameterName,
            returnType: accessorReturnType(
                from: headerTokens,
                kind: kind,
                interner: interner,
                astArena: astArena
            ),
            body: body
        )
        switch kind {
        case .getter: if getter == nil { getter = accessor }
        case .setter: if setter == nil { setter = accessor }
        }
    }

    private func processAccessorChild(
        _ child: SyntaxChild,
        in arena: SyntaxArena,
        interner: StringInterner,
        astArena: ASTArena,
        getter: inout PropertyAccessorDecl?,
        setter: inout PropertyAccessorDecl?
    ) {
        guard case let .node(statementID) = child,
              isStatementLikeKind(arena.node(statementID).kind)
        else {
            return
        }

        let rawHeaderTokens = collectDirectTokens(from: statementID, in: arena).filter { token in
            token.kind != .symbol(.semicolon)
        }
        guard let accessorStart = inlineAccessorStartIndex(in: rawHeaderTokens, bodyIsSiblingBlock: true) else { return }
        let annotations = annotationsFromTokens(Array(rawHeaderTokens[..<accessorStart]), interner: interner)
        let headerTokens = Array(rawHeaderTokens[accessorStart...])
        guard let firstToken = headerTokens.first else {
            return
        }

        let kind: PropertyAccessorKind
        switch firstToken.kind {
        case .softKeyword(.get): kind = .getter
        case .softKeyword(.set): kind = .setter
        default: return
        }
        diagnoseUnexpectedGetterParameters(kind: kind, headerTokens: headerTokens)

        let parameterName: InternedString? = kind == .setter
            ? setterParameterName(from: headerTokens, interner: interner)
            : nil

        let body = accessorBody(
            statementID: statementID,
            headerTokens: headerTokens,
            in: arena,
            interner: interner,
            astArena: astArena
        )
        let accessor = PropertyAccessorDecl(
            range: arena.node(statementID).range,
            kind: kind,
            annotations: annotations,
            visibility: accessorVisibility(in: Array(rawHeaderTokens[..<accessorStart])),
            isInline: accessorIsInline(in: Array(rawHeaderTokens[..<accessorStart])),
            parameterName: parameterName,
            returnType: accessorReturnType(
                from: headerTokens,
                kind: kind,
                interner: interner,
                astArena: astArena
            ),
            body: body
        )
        switch kind {
        case .getter: if getter == nil { getter = accessor }
        case .setter: if setter == nil { setter = accessor }
        }
    }

    func setterParameterName(
        from headerTokens: [Token],
        interner: StringInterner
    ) -> InternedString? {
        guard let openParenIndex = headerTokens.firstIndex(where: { $0.kind == .symbol(.lParen) }) else {
            return nil
        }
        var depth = 0
        var nameZoneTokens: [Token] = []
        var colonIndex: Int?
        var sawTokenAfterColon = false
        for index in (openParenIndex + 1) ..< headerTokens.count {
            let token = headerTokens[index]
            if token.kind == .symbol(.rParen), depth == 0 {
                break
            }
            switch token.kind {
            case .symbol(.lParen), .symbol(.lBracket):
                depth += 1
            case .symbol(.rParen), .symbol(.rBracket):
                depth -= 1
            default:
                break
            }
            if depth == 0, token.kind == .symbol(.colon), colonIndex == nil {
                colonIndex = index
                continue
            }
            if colonIndex != nil {
                sawTokenAfterColon = true
            } else if depth == 0 {
                nameZoneTokens.append(token)
            }
        }
        if let colonIndex, !sawTokenAfterColon {
            let following = colonIndex + 1 < headerTokens.count ? headerTokens[colonIndex + 1] : nil
            diagnostics?.error(
                "KSWIFTK-PARSE-0020",
                "Expected type after ':'.",
                range: following?.range ?? headerTokens[colonIndex].range
            )
        }
        let nameIndex = nameZoneTokens.lastIndex(where: { token in
            internedIdentifier(from: token, interner: interner) != nil
                && TypeRefParserCore.isDeclarationNameToken(token.kind)
        })
        let modifierEntries = nameZoneTokens.indices.prefix(nameIndex ?? nameZoneTokens.count).compactMap { index in
            let followingIndex = index + 1
            let followingRange = nameZoneTokens.indices.contains(followingIndex)
                ? nameZoneTokens[followingIndex].range
                : nil
            return ModifierOccurrence(nameZoneTokens[index], followingRange: followingRange)
        }
        Self.diagnoseModifiers(modifierEntries, at: .setter, diagnostics: diagnostics)
        guard let nameIndex else {
            return nil
        }
        return internedIdentifier(from: nameZoneTokens[nameIndex], interner: interner)
    }

    private func siblingBlockAccessors(
        from nodeID: NodeID,
        in arena: SyntaxArena,
        interner: StringInterner,
        astArena: ASTArena
    ) -> (getter: PropertyAccessorDecl?, setter: PropertyAccessorDecl?) {
        enum Item {
            case token(Token)
            case block(NodeID)
        }
        var items: [Item] = []
        for child in arena.children(of: nodeID) {
            switch child {
            case let .token(tokenID):
                if let token = resolveToken(tokenID, in: arena) {
                    items.append(.token(token))
                }
            case let .node(childID):
                if arena.node(childID).kind == .block {
                    items.append(.block(childID))
                }
            }
        }

        func isAccessorStart(_ index: Int) -> Bool {
            guard case let .token(token) = items[index] else { return false }
            switch token.kind {
            case .softKeyword(.get), .softKeyword(.set): break
            default: return false
            }
            guard index + 1 < items.count,
                  case let .token(next) = items[index + 1],
                  next.kind == .symbol(.lParen)
            else {
                return false
            }
            if index > 0, case let .token(previous) = items[index - 1] {
                switch previous.kind {
                case .symbol(.dot), .symbol(.questionDot): return false
                default: break
                }
            }
            return true
        }

        let starts = items.indices.filter(isAccessorStart)
        var getter: PropertyAccessorDecl?
        var setter: PropertyAccessorDecl?
        for (position, start) in starts.enumerated() {
            let end = position + 1 < starts.count ? starts[position + 1] : items.count
            var headerTokens: [Token] = []
            var accessorTokens: [Token] = []
            var firstBlock: NodeID?
            for item in items[start ..< end] {
                switch item {
                case let .token(token):
                    accessorTokens.append(token)
                    if token.kind != .symbol(.semicolon) { headerTokens.append(token) }
                case let .block(blockID):
                    accessorTokens.append(contentsOf: collectTokens(from: blockID, in: arena))
                    if firstBlock == nil { firstBlock = blockID }
                }
            }
            guard case let .softKeyword(keyword) = headerTokens[0].kind else { continue }
            let kind: PropertyAccessorKind = keyword == .get ? .getter : .setter
            diagnoseUnexpectedGetterParameters(kind: kind, headerTokens: headerTokens)
            let prefixTokens = items[..<start].compactMap { item -> Token? in
                if case let .token(token) = item { return token }
                return nil
            }
            var accessorRange = arena.node(nodeID).range
            if case let .token(startToken) = items[start], let lastToken = accessorTokens.last {
                accessorRange = SourceRange(start: startToken.range.start, end: lastToken.range.end)
            }
            let accessor = PropertyAccessorDecl(
                range: accessorRange,
                kind: kind,
                annotations: accessorAnnotations(
                    from: prefixTokens, interner: interner
                ),
                visibility: accessorVisibility(in: prefixTokens),
                isInline: accessorIsInline(in: prefixTokens),
                parameterName: kind == .setter
                    ? setterParameterName(from: headerTokens, interner: interner)
                    : nil,
                returnType: accessorReturnType(
                    from: headerTokens,
                    kind: kind,
                    interner: interner,
                    astArena: astArena
                ),
                body: accessorBody(
                    headerTokens: headerTokens, accessorTokens: accessorTokens, firstBlock: firstBlock,
                    in: arena, interner: interner, astArena: astArena
                )
            )
            switch kind {
            case .getter: if getter == nil { getter = accessor }
            case .setter: if setter == nil { setter = accessor }
            }
        }
        return (getter, setter)
    }

    func accessorBody(
        statementID: NodeID,
        headerTokens: [Token],
        in arena: SyntaxArena,
        interner: StringInterner,
        astArena: ASTArena
    ) -> FunctionBody {
        let firstBlock = arena.children(of: statementID).compactMap { child -> NodeID? in
            guard case let .node(nodeID) = child,
                  arena.node(nodeID).kind == .block else { return nil }
            return nodeID
        }.first
        return accessorBody(
            headerTokens: headerTokens, accessorTokens: collectTokens(from: statementID, in: arena),
            firstBlock: firstBlock,
            in: arena, interner: interner, astArena: astArena
        )
    }

    private func reportEmptyAccessorReturnType(in headerTokens: [Token]) {
        var index = 1
        var parenDepth = 0
        while index < headerTokens.count {
            let token = headerTokens[index]
            if token.kind == .symbol(.lParen) {
                parenDepth += 1
            } else if token.kind == .symbol(.rParen) {
                parenDepth -= 1
                if parenDepth == 0 {
                    index += 1
                    break
                }
            }
            index += 1
        }
        guard index < headerTokens.count, headerTokens[index].kind == .symbol(.colon) else {
            return
        }
        let colonToken = headerTokens[index]
        var sawTypeToken = false
        var typeDepth = BracketDepth()
        var cursor = index + 1
        while cursor < headerTokens.count {
            let token = headerTokens[cursor]
            if typeDepth.isAtTopLevel, token.kind == .symbol(.assign) {
                break
            }
            typeDepth.track(token.kind)
            sawTypeToken = true
            cursor += 1
        }
        if !sawTypeToken {
            let following = cursor < headerTokens.count ? headerTokens[cursor] : nil
            diagnostics?.error(
                "KSWIFTK-PARSE-0020",
                "Expected type after ':'.",
                range: following?.range ?? colonToken.range
            )
        }
    }

    /// Index of the `=` that opens an expression accessor body: the first
    /// top-level `=` after the parameter list's closing `)`. An `=` inside
    /// parenthesized annotation arguments in the return type (for example
    /// `get(): @Mark(value = 7) Int`) or inside the accessor block must not
    /// be mistaken for the body start.
    private func accessorBodyAssignIndex(in tokens: [Token]) -> Int? {
        var depth = 0
        var sawParameterList = false
        for (index, token) in tokens.enumerated() {
            switch token.kind {
            case .symbol(.lParen), .symbol(.lBracket), .symbol(.lBrace):
                depth += 1
            case .symbol(.rParen), .symbol(.rBracket), .symbol(.rBrace):
                depth -= 1
                if depth == 0, token.kind == .symbol(.rParen), !sawParameterList {
                    sawParameterList = true
                }
            case .symbol(.assign) where depth == 0 && sawParameterList:
                return index
            default:
                break
            }
        }
        return nil
    }

    private func diagnoseUnexpectedGetterParameters(
        kind: PropertyAccessorKind,
        headerTokens: [Token]
    ) {
        guard kind == .getter,
              headerTokens.count > 2,
              headerTokens[0].kind == .softKeyword(.get),
              headerTokens[1].kind == .symbol(.lParen)
        else { return }
        var depth = 1
        var index = 2
        while index < headerTokens.count {
            switch headerTokens[index].kind {
            case .symbol(.lParen), .symbol(.lBracket), .symbol(.lBrace):
                depth += 1
            case .symbol(.rParen), .symbol(.rBracket), .symbol(.rBrace):
                depth -= 1
                if depth == 0 {
                    if index > 2 {
                        diagnostics?.error(
                            "KSWIFTK-PARSE-0031",
                            "Getter cannot have parameters.",
                            range: headerTokens[2].range
                        )
                    }
                    return
                }
            default:
                break
            }
            index += 1
        }
    }

    private func accessorBody(
        headerTokens: [Token],
        accessorTokens: [Token],
        firstBlock: NodeID?,
        in arena: SyntaxArena,
        interner: StringInterner,
        astArena: ASTArena
    ) -> FunctionBody {
        reportEmptyAccessorReturnType(in: headerTokens)
        if let assignIndex = accessorBodyAssignIndex(in: accessorTokens) {
            let exprTokens = Array(accessorTokens[(assignIndex + 1)...])
            if let exprID = ExpressionParser(
                tokens: ArraySlice(exprTokens), interner: interner,
                astArena: astArena, diagnostics: diagnostics
            ).parse(), let range = astArena.exprRange(exprID) {
                return .expr(exprID, range)
            }
            return .unit
        }

        if let nestedBlockID = firstBlock {
            let exprs = blockExpressions(
                from: nestedBlockID,
                in: arena,
                interner: interner,
                astArena: astArena
            )
            return .block(exprs, arena.node(nestedBlockID).range)
        }

        return .unit
    }

    func declarationExplicitBackingField(
        from nodeID: NodeID,
        in arena: SyntaxArena,
        interner: StringInterner,
        astArena: ASTArena
    ) -> ExplicitBackingField? {
        for child in arena.children(of: nodeID) {
            guard case let .node(childID) = child,
                  arena.node(childID).kind == .propertyAccessor
            else { continue }
            let tokens = collectTokens(from: childID, in: arena)
            guard let firstToken = tokens.first,
                  case .softKeyword(.field) = firstToken.kind
            else { continue }
            return parseExplicitBackingFieldTokens(tokens, interner: interner, astArena: astArena)
        }

        if let blockID = arena.children(of: nodeID).compactMap({ child -> NodeID? in
            guard case let .node(childID) = child,
                  arena.node(childID).kind == .block
            else { return nil }
            return childID
        }).first {
            for child in arena.children(of: blockID) {
                guard case let .node(stmtID) = child,
                      isStatementLikeKind(arena.node(stmtID).kind)
                else { continue }
                let tokens = collectDirectTokens(from: stmtID, in: arena)
                guard let firstToken = tokens.first,
                      case .softKeyword(.field) = firstToken.kind
                else { continue }
                let allTokens = collectTokens(from: stmtID, in: arena)
                return parseExplicitBackingFieldTokens(allTokens, interner: interner, astArena: astArena)
            }
        }

        return nil
    }

    private func parseExplicitBackingFieldTokens(
        _ tokens: [Token],
        interner: StringInterner,
        astArena: ASTArena
    ) -> ExplicitBackingField? {
        guard tokens.count >= 2 else { return nil }
        var index = 1

        var fieldType: TypeRefID?
        if tokens[index].kind == .symbol(.colon) {
            let colonToken = tokens[index]
            index += 1
            var typeTokens: [Token] = []
            var depth = BracketDepth()
            while index < tokens.count {
                let token = tokens[index]
                if token.kind == .symbol(.assign), depth.isAtTopLevel {
                    break
                }
                depth.track(token.kind)
                typeTokens.append(token)
                index += 1
            }
            fieldType = parseTypeRef(from: typeTokens, interner: interner, astArena: astArena)
            if fieldType == nil {
                let following = index < tokens.count ? tokens[index] : nil
                diagnostics?.error(
                    "KSWIFTK-PARSE-0020",
                    "Expected type after ':'.",
                    range: following?.range ?? colonToken.range
                )
            }
        }

        guard index < tokens.count, tokens[index].kind == .symbol(.assign) else {
            let trailingTokens = tokens.dropFirst(index)
            guard fieldType != nil,
                  trailingTokens.allSatisfy({ $0.kind == .symbol(.semicolon) })
            else {
                return nil
            }
            return ExplicitBackingField(type: fieldType)
        }
        index += 1

        let exprTokens = tokens[index...].filter { $0.kind != .symbol(.semicolon) }
        guard !exprTokens.isEmpty else { return nil }
        let parser = ExpressionParser(
            tokens: ArraySlice(exprTokens), interner: interner, astArena: astArena, diagnostics: diagnostics
        )
        guard let initExpr = parser.parse() else { return nil }

        return ExplicitBackingField(type: fieldType, initializer: initExpr)
    }
}
