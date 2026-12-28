
extension BuildASTPhase {
    static func localPropertyHead(_ tokens: ArraySlice<Token>) -> (index: Int, isMutable: Bool, isLateinit: Bool)? {
        var isLateinit = false
        var index = tokens.startIndex
        while index < tokens.endIndex,
              case let .keyword(keyword) = tokens[index].kind,
              Self.isLocalStatementModifierKeyword(keyword)
        {
            if keyword == .lateinit { isLateinit = true }
            index = tokens.index(after: index)
        }
        guard index < tokens.endIndex else {
            return nil
        }
        switch tokens[index].kind {
        case .keyword(.val): return (index, false, isLateinit)
        case .keyword(.var): return (index, true, isLateinit)
        default: return nil
        }
    }

    func parseLocalDeclarationExpr(
        from statementTokens: [Token],
        interner: StringInterner,
        astArena: ASTArena
    ) -> ExprID? {
        let statementTokens = Self.skipLeadingLocalDeclarationLabels(statementTokens)
        guard !statementTokens.isEmpty else {
            return nil
        }
        if Self.isFullFormDestructuringHead(statementTokens) {
            return Self.parseDestructuringDeclarationExpr(
                from: statementTokens, startIndex: -1, isMutable: false,
                interner: interner, astArena: astArena, diagnostics: diagnostics
            )
        }
        guard let propertyHead = Self.localPropertyHead(statementTokens[...]) else {
            return nil
        }
        let startIndex = propertyHead.index
        let isMutable = propertyHead.isMutable
        Self.diagnoseModifiers(
            statementTokens[..<startIndex].compactMap { ModifierOccurrence($0) },
            at: isMutable ? .localVar : .localVal,
            diagnostics: diagnostics
        )

        if let destructuringResult = Self.parseDestructuringDeclarationExpr(
            from: statementTokens,
            startIndex: startIndex,
            isMutable: isMutable,
            interner: interner,
            astArena: astArena,
            diagnostics: diagnostics
        ) {
            return destructuringResult
        }

        let context = LocalStatementCoreContext(
            interner: interner,
            astArena: astArena,
            parseExpression: { tokens in
                ExpressionParser(
                    tokens: tokens, interner: interner, astArena: astArena, diagnostics: self.diagnostics
                ).parse()
            },
            parseTypeReference: { typeTokens in
                self.parseTypeRef(from: typeTokens, interner: interner, astArena: astArena)
            },
            resolveDeclarationName: { token, interner in
                guard TypeRefParserCore.isDeclarationNameToken(token.kind) else {
                    return nil
                }
                return self.internedIdentifier(from: token, interner: interner)
            },
            diagnostics: self.diagnostics
        )
        return LocalStatementCore.parseLocalDeclaration(
            from: statementTokens,
            context: context,
            options: .declaration
        )
    }

    func parseLocalAssignmentExpr(
        from statementTokens: [Token],
        interner: StringInterner,
        astArena: ASTArena
    ) -> ExprID? {
        let context = LocalStatementCoreContext(
            interner: interner,
            astArena: astArena,
            parseExpression: { tokens in
                ExpressionParser(
                    tokens: tokens, interner: interner, astArena: astArena, diagnostics: self.diagnostics
                ).parse()
            },
            parseTypeReference: { _ in nil },
            resolveDeclarationName: { _, _ in nil },
            diagnostics: self.diagnostics
        )
        return LocalStatementCore.parseLocalAssignment(
            from: statementTokens,
            context: context,
            options: .blockExpression
        )
    }

    static func parseDestructuringDeclarationStatement(
        from statementTokens: [Token],
        interner: StringInterner,
        astArena: ASTArena,
        diagnostics: DiagnosticEngine? = nil,
        suppressesLocalModifierDiagnostics: Bool = false
    ) -> ExprID? {
        if isFullFormDestructuringHead(statementTokens) {
            return parseDestructuringDeclarationExpr(
                from: statementTokens, startIndex: -1, isMutable: false,
                interner: interner, astArena: astArena, diagnostics: diagnostics
            )
        }
        guard let propertyHead = Self.localPropertyHead(statementTokens[...]) else {
            return nil
        }
        let startIndex = propertyHead.index
        let isMutable = propertyHead.isMutable
        if !suppressesLocalModifierDiagnostics {
            diagnoseModifiers(
                statementTokens[..<startIndex].compactMap { ModifierOccurrence($0) },
                at: isMutable ? .localVar : .localVal,
                diagnostics: diagnostics
            )
        }
        return parseDestructuringDeclarationExpr(
            from: statementTokens,
            startIndex: startIndex,
            isMutable: isMutable,
            interner: interner,
            astArena: astArena,
            diagnostics: diagnostics
        )
    }

    static func isFullFormDestructuringHead(_ tokens: [Token]) -> Bool {
        guard tokens.count > 2,
              tokens[0].kind == .symbol(.lParen) || tokens[0].kind == .symbol(.lBracket)
        else { return false }
        return tokens[1].kind == .keyword(.val) || tokens[1].kind == .keyword(.var)
    }

    static func parseDestructuringDeclarationExpr(
        from statementTokens: [Token],
        startIndex: Int,
        isMutable: Bool,
        interner: StringInterner,
        astArena: ASTArena,
        diagnostics: DiagnosticEngine? = nil
    ) -> ExprID? {
        guard let plan = LeanParser.scanLocalDestructuring(
            statementTokens, startIndex: startIndex, interner: interner, diagnostics: diagnostics
        ) else {
            return nil
        }
        func internName(at index: Int?) -> InternedString? {
            guard let index else { return nil }
            switch statementTokens[index].kind {
            case let .identifier(name), let .backtickedIdentifier(name): return name
            case let .keyword(keyword): return interner.intern(keyword.rawValue)
            case let .softKeyword(keyword): return interner.intern(keyword.rawValue)
            default: return nil
            }
        }
        var names: [InternedString?] = []
        var properties: [InternedString?] = []
        for entry in plan.entries {
            names.append(internName(at: entry.name))
            properties.append(internName(at: entry.property))
        }
        let initializerTokens = statementTokens[plan.initializerStart...].filter { token in
            token.kind != .symbol(.semicolon)
        }
        guard !initializerTokens.isEmpty else {
            return nil
        }
        let parser = ExpressionParser(
            tokens: initializerTokens[...], interner: interner, astArena: astArena, diagnostics: diagnostics
        )
        guard let initializerExpr = parser.parse() else {
            return nil
        }

        let rangeStart = statementTokens[0].range.start
        let end = astArena.exprRange(initializerExpr)?.end ?? statementTokens.last?.range.end ?? statementTokens[max(startIndex, 0)].range.end
        let range = SourceRange(start: rangeStart, end: end)

        let declExpr = astArena.appendExpr(.destructuringDecl(
            names: names,
            isMutable: isMutable,
            initializer: initializerExpr,
            range: range
        ))
        astArena.setDestructuringDeclLayout(
            DestructuringDeclLayout(
                syntax: statementTokens[plan.opening].kind == .symbol(.lBracket) ? .squareBrackets : .parentheses,
                properties: properties,
                mutableFlags: plan.entries.compactMap(\.isMutable)
            ),
            for: declExpr
        )
        return declExpr
    }
}
