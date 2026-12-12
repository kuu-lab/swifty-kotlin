
extension BuildASTPhase {
    func declarationTypeParameters(
        from nodeID: NodeID,
        in arena: SyntaxArena,
        interner: StringInterner,
        astArena: ASTArena? = nil
    ) -> [TypeParamDecl] {
        for child in arena.children(of: nodeID) {
            if case let .node(childID) = child,
               arena.node(childID).kind == .typeArgs
            {
                let tokens = collectTokens(from: childID, in: arena)
                return parseTypeParamTokens(tokens, interner: interner, astArena: astArena)
            }
        }
        return []
    }

    func parseTypeParamTokens(
        _ tokens: [Token],
        interner: StringInterner,
        astArena: ASTArena?
    ) -> [TypeParamDecl] {
        LeanParser.parseTypeParameterDeclarations(
            tokens, interner: interner, astArena: astArena, diagnostics: diagnostics
        ) ?? []
    }

    func declarationWhereClauses(
        from nodeID: NodeID,
        in arena: SyntaxArena,
        interner: StringInterner,
        astArena: ASTArena
    ) -> [(name: InternedString, bound: TypeRefID)] {
        declarationWhereClauseInfo(
            from: nodeID,
            in: arena,
            interner: interner,
            astArena: astArena
        ).whereClauses
    }

    func declarationWhereClauseInfo(
        from nodeID: NodeID,
        in arena: SyntaxArena,
        interner: StringInterner,
        astArena: ASTArena
    ) -> (
        whereClauses: [(name: InternedString, bound: TypeRefID)],
        range: SourceRange?
    ) {
        let tokens = arena.node(nodeID).kind == .propertyDecl
            ? propertyHeadTokens(from: nodeID, in: arena, interner: interner)
            : collectTokens(from: nodeID, in: arena)
        let startIndex: Int?
        if arena.node(nodeID).kind == .funDecl {
            startIndex = findFunctionWhereKeywordIndex(in: tokens)
        } else {
            startIndex = LeanParser.findWhereKeywordIndex(in: tokens, diagnostics: diagnostics)
        }
        guard let startIndex else {
            return (whereClauses: [], range: nil)
        }
        let clauses = parseWhereClauseEntries(
            tokens: tokens,
            startIndex: startIndex,
            interner: interner,
            astArena: astArena,
            propertyAccessors: arena.node(nodeID).kind == .propertyDecl
        )
        return (whereClauses: clauses, range: tokens[startIndex].range)
    }

    private func findFunctionWhereKeywordIndex(in tokens: [Token]) -> Int? {
        guard let parameterCloseIndex = firstFunctionParameterCloseParen(in: tokens) else {
            return nil
        }

        var depth = BracketDepth()
        for index in (parameterCloseIndex + 1) ..< tokens.count {
            let token = tokens[index]
            if depth.isAtTopLevel {
                if case .softKeyword(.where) = token.kind,
                   index + 2 < tokens.count,
                   TypeRefParserCore.isTypeLikeNameToken(tokens[index + 1].kind),
                   tokens[index + 2].kind == .symbol(.colon)
                {
                    return index
                }
                if token.kind == .symbol(.assign)
                    || token.kind == .symbol(.lBrace)
                    || token.kind == .symbol(.semicolon)
                {
                    return nil
                }
            }
            depth.track(token.kind)
        }
        return nil
    }

    func parseWhereClauseEntries(
        tokens: [Token], startIndex: Int,
        interner: StringInterner, astArena: ASTArena, propertyAccessors: Bool
    ) -> [(name: InternedString, bound: TypeRefID)] {
        var result: [(name: InternedString, bound: TypeRefID)] = []
        var index = startIndex + 1
        while index < tokens.count {
            let token = tokens[index]
            if token.kind == .symbol(.lBrace)
                || token.kind == .symbol(.semicolon)
                || token.kind == .symbol(.assign)
            {
                break
            }
            guard TypeRefParserCore.isTypeLikeNameToken(token.kind),
                  let name = internedIdentifier(from: token, interner: interner)
            else {
                index += 1
                continue
            }
            index += 1
            guard index < tokens.count, tokens[index].kind == .symbol(.colon) else {
                continue
            }
            let colonToken = tokens[index]
            index += 1
            guard let boundEnd = LeanParser.whereClauseBoundEnd(
                in: tokens, from: index, diagnostics: diagnostics
            ), boundEnd >= index, boundEnd <= tokens.count else {
                return result
            }
            let boundTokens = Array(tokens[index ..< boundEnd])
            index = boundEnd
            if let parsed = TypeRefParserCore.parseTypeRefPrefix(
                boundTokens[...], interner: interner, astArena: astArena,
                options: .declaration, diagnostics: diagnostics
            ), parsed.consumed == boundTokens.count
                || (propertyAccessors && isAccessorModifierSuffix(
                    Array(boundTokens.dropFirst(parsed.consumed)), interner: interner
                ))
            {
                result.append((name: name, bound: parsed.ref))
            } else {
                diagnostics?.error(
                    "KSWIFTK-PARSE-0020",
                    "Expected type after ':'.",
                    range: boundTokens.first?.range ?? colonToken.range
                )
            }
            if index < tokens.count, tokens[index].kind == .symbol(.comma) {
                index += 1
            }
        }
        return result
    }

    private func isAccessorModifierSuffix(_ tokens: [Token], interner: StringInterner) -> Bool {
        var index = 0
        while index < tokens.count {
            switch tokens[index].kind {
            case .keyword(.inline), .keyword(.public), .keyword(.private), .keyword(.protected), .keyword(.internal):
                index += 1
            case .symbol(.at):
                guard let annotation = AnnotationParsingSupport.parseAnnotation(
                    from: tokens, start: index, interner: interner, allowUseSiteTarget: true
                ) else { return false }
                index = annotation.nextIndex
            default:
                return false
            }
        }
        return !tokens.isEmpty
    }

    func applyWhereClauses(
        _ typeParams: [TypeParamDecl],
        whereClauses: [(name: InternedString, bound: TypeRefID)]
    ) -> [TypeParamDecl] {
        guard !whereClauses.isEmpty else { return typeParams }
        let clausesByName = Dictionary(grouping: whereClauses, by: \.name)
        return typeParams.map { param in
            let paramClauses = clausesByName[param.name] ?? []
            guard !paramClauses.isEmpty else {
                return param
            }
            let mergedBounds = param.upperBounds + paramClauses.map(\.bound)
            return TypeParamDecl(
                name: param.name,
                variance: param.variance,
                isReified: param.isReified,
                upperBounds: mergedBounds,
                annotations: param.annotations
            )
        }
    }
}
