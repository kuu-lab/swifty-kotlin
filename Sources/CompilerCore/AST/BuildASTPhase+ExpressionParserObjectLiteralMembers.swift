
extension BuildASTPhase.ExpressionParser {
    func parseObjectLiteralDecl(
        superTypes: [TypeRefID],
        superTypeEntries: [SuperTypeEntry] = [],
        superTypeConstructorArgs: [CallArgument] = [],
        bodyTokens: [Token],
        range: SourceRange
    ) -> DeclID? {
        // KSP-CAP-018: a body with no members (`object : Base(x) {}`) still
        // gets an `ObjectDecl`. Returning `nil` here used to route the literal
        // through `ObjectLiteralLowerer`'s no-decl path, which allocates with
        // `classID = 0` and no `NominalLayout` — so inherited fields had no
        // slots reserved and the superclass constructor was never called.
        // Reading any inherited property then panicked with
        // `kk_array_get_inbounds precondition failed`. Only a *failed* member
        // parse below still returns `nil` (the lenient malformed-body path).
        let statementRanges = objectLiteralMemberRanges(in: bodyTokens)

        var functionDeclIDs: [DeclID] = []
        var propertyDeclIDs: [DeclID] = []
        var nestedClassDeclIDs: [DeclID] = []
        var nestedObjectDeclIDs: [DeclID] = []
        var initBlocks: [FunctionBody] = []
        var classBodyInitOrder: [ClassBodyInitMember] = []
        for (start, end) in statementRanges {
            let group = bodyTokens[start ..< end]
            guard !group.isEmpty else {
                continue
            }
            if let initBlock = parseObjectLiteralInitBlock(from: group) {
                classBodyInitOrder.append(.initBlock(initBlocks.count))
                initBlocks.append(initBlock)
                continue
            }
            // `companion` is not a declaration modifier keyword, so a
            // `companion object` member never reaches the nested-decl path —
            // it used to fail every member parse and silently drop the whole
            // object literal's declaration. kotlinc reports it like any other
            // local context: "modifier 'companion' is not applicable inside
            // 'local class'".
            if let companionRange = objectLiteralCompanionModifierRange(in: group) {
                diagnostics?.error(
                    "KSWIFTK-SEMA-0401",
                    "modifier 'companion' is not applicable inside 'local class'.",
                    range: companionRange
                )
                continue
            }
            if let nestedDecl = parseObjectLiteralNestedDecl(from: group) {
                switch nestedDecl {
                case .classDecl, .interfaceDecl:
                    nestedClassDeclIDs.append(astArena.appendDecl(nestedDecl))
                case .objectDecl:
                    nestedObjectDeclIDs.append(astArena.appendDecl(nestedDecl))
                default:
                    return nil
                }
                continue
            }
            if let functionDecl = parseObjectLiteralFunctionDecl(from: group) {
                functionDeclIDs.append(astArena.appendDecl(.funDecl(functionDecl)))
                continue
            }
            guard let propertyDecl = parseObjectLiteralPropertyDecl(from: group) else {
                return nil
            }
            classBodyInitOrder.append(.property(propertyDeclIDs.count))
            propertyDeclIDs.append(astArena.appendDecl(.propertyDecl(propertyDecl)))
        }

        let syntheticName = interner.intern(
            "__ObjectLiteral_\(range.start.file.rawValue)_\(range.start.offset)_\(range.end.offset)"
        )
        let objectDecl = ObjectDecl(
            range: range,
            name: syntheticName,
            modifiers: [.private],
            superTypes: superTypes,
            superTypeEntries: superTypeEntries,
            superTypeConstructorArgs: superTypeConstructorArgs,
            initBlocks: initBlocks,
            classBodyInitOrder: classBodyInitOrder,
            memberFunctions: functionDeclIDs,
            memberProperties: propertyDeclIDs,
            nestedClasses: nestedClassDeclIDs,
            nestedObjects: nestedObjectDeclIDs
        )
        DeclarationPositionValidator(
            astArena: astArena, interner: interner, diagnostics: diagnostics
        ).validateAnonymousObjectLiteralMembers(objectDecl)
        return astArena.appendDecl(.objectDecl(objectDecl))
    }

    private func parseObjectLiteralNestedDecl(from tokens: ArraySlice<Token>) -> Decl? {
        let sanitized = strippingMemberSeparatorSemicolons(tokens)
        guard objectLiteralMemberStartsWithNestedDecl(sanitized) else {
            return nil
        }
        let parseTokens = objectLiteralMemberParseTokens(from: sanitized)
        let parser = KotlinParser(
            tokens: parseTokens,
            interner: interner,
            diagnostics: diagnostics ?? DiagnosticEngine()
        )
        let parsed = parser.parseFile()
        let builder = BuildASTPhase(diagnostics: diagnostics)

        if let nodeID = firstTopLevelNode(ofKind: .classDecl, in: parsed.arena, root: parsed.root) {
            return .classDecl(builder.makeClassDecl(
                from: nodeID,
                in: parsed.arena,
                interner: interner,
                astArena: astArena
            ))
        }
        if let nodeID = firstTopLevelNode(ofKind: .interfaceDecl, in: parsed.arena, root: parsed.root) {
            return .interfaceDecl(builder.makeInterfaceDecl(
                from: nodeID,
                in: parsed.arena,
                interner: interner,
                astArena: astArena
            ))
        }
        if let nodeID = firstTopLevelNode(ofKind: .objectDecl, in: parsed.arena, root: parsed.root) {
            return .objectDecl(builder.makeObjectDecl(
                from: nodeID,
                in: parsed.arena,
                interner: interner,
                astArena: astArena
            ))
        }
        return nil
    }

    private func objectLiteralMemberStartsWithNestedDecl(_ tokens: [Token]) -> Bool {
        var index = 0
        while index < tokens.count {
            switch tokens[index].kind {
            case .symbol(.at):
                guard let annotation = AnnotationParsingSupport.parseAnnotation(
                    from: tokens,
                    start: index,
                    interner: interner,
                    allowUseSiteTarget: true
                ) else {
                    return false
                }
                index = annotation.nextIndex
            case .keyword(.class), .keyword(.interface), .keyword(.object):
                return true
            case let .keyword(keyword) where KotlinParser.isDeclarationModifierKeyword(keyword):
                index += 1
            default:
                return false
            }
        }
        return false
    }

    private func objectLiteralCompanionModifierRange(
        in memberTokens: ArraySlice<Token>
    ) -> SourceRange? {
        let tokens = Array(memberTokens)
        var index = 0
        while index < tokens.count {
            switch tokens[index].kind {
            case .symbol(.at):
                guard let annotation = AnnotationParsingSupport.parseAnnotation(
                    from: tokens,
                    start: index,
                    interner: interner,
                    allowUseSiteTarget: true
                ) else {
                    return nil
                }
                index = annotation.nextIndex
            case .keyword(.companion):
                return tokens[index].range
            case let .keyword(keyword) where KotlinParser.isDeclarationModifierKeyword(keyword):
                index += 1
            default:
                return nil
            }
        }
        return nil
    }

    private func parseObjectLiteralInitBlock(from tokens: ArraySlice<Token>) -> FunctionBody? {
        let sanitized = strippingMemberSeparatorSemicolons(tokens)
        guard sanitized.count >= 2,
              sanitized[0].kind == .softKeyword(.`init`),
              sanitized[1].kind == .symbol(.lBrace),
              let first = sanitized.first,
              let last = sanitized.last
        else {
            return nil
        }
        let openRange = SourceRange(start: first.range.start, end: first.range.start)
        let closeRange = SourceRange(start: last.range.end, end: last.range.end)
        let wrapped = [
            Token(kind: .keyword(.object), range: openRange),
            Token(kind: .identifier(interner.intern("__ObjectLiteralInit")), range: openRange),
            Token(kind: .symbol(.lBrace), range: openRange),
        ] + sanitized + [Token(kind: .symbol(.rBrace), range: closeRange)]
        let parser = KotlinParser(
            tokens: objectLiteralMemberParseTokens(from: wrapped),
            interner: interner,
            diagnostics: diagnostics ?? DiagnosticEngine()
        )
        let parsed = parser.parseFile()
        guard let objectNodeID = firstTopLevelNode(
            ofKind: .objectDecl,
            in: parsed.arena,
            root: parsed.root
        ) else {
            return nil
        }
        let blocks = BuildASTPhase(diagnostics: diagnostics).declarationInitBlocks(
            from: objectNodeID,
            in: parsed.arena,
            interner: interner,
            astArena: astArena
        )
        guard blocks.count == 1 else {
            return nil
        }
        return blocks[0].body
    }

    private func classifyObjectLiteralMemberToken(_ kind: TokenKind) -> UInt64 {
        let cls: UInt64 = switch kind {
        case .softKeyword(.get): 1
        case .softKeyword(.set): 2
        case .softKeyword(.by): 15
        case .symbol(.semicolon): 16
        case .softKeyword(.context): 17
        case .symbol(.at): 18
        case .symbol(.dot): 19
        case let tokenKind where tokenKind.isLabelName: 20
        default: classifyObjectAccessorToken(kind) % 256
        }
        var word = cls + (BuildASTPhase.isStatementContinuationAtLineEnd(kind) ? 256 : 0)
        if case let .keyword(keyword) = kind, KotlinParser.isDeclarationModifierKeyword(keyword) {
            word += 512
        }
        return word
    }

    private func leanObjectLiteralMemberRanges(
        tokens: [Token], baseRanges: [(Int, Int)]
    ) -> [(Int, Int)]? {
        var input: [UInt64] = [UInt64(tokens.count), UInt64(baseRanges.count)]
        input.reserveCapacity(2 + baseRanges.count * 2 + tokens.count)
        for (start, end) in baseRanges {
            input.append(UInt64(start))
            input.append(UInt64(end))
        }
        for token in tokens {
            input.append(classifyObjectLiteralMemberToken(token.kind))
        }
        return LeanParser.objectLiteralMemberRanges(input, maximumRanges: baseRanges.count)
    }

    private func objectLiteralMemberRanges(in tokens: [Token]) -> [(Int, Int)] {
        let baseRanges = splitBlockTokensIntoStatementRanges(tokens)
        guard !baseRanges.isEmpty else {
            return []
        }
        if tokens.count <= 4096,
           let ranges = leanObjectLiteralMemberRanges(tokens: tokens, baseRanges: baseRanges)
        {
            return ranges
        }
        return legacyObjectLiteralMemberRanges(tokens: tokens, baseRanges: baseRanges)
    }

    private func legacyObjectLiteralMemberRanges(
        tokens: [Token], baseRanges: [(Int, Int)]
    ) -> [(Int, Int)] {
        var merged: [(Int, Int)] = []
        for (start, end) in baseRanges {
            guard start < end else {
                continue
            }
            let currentGroup = tokens[start ..< end]
            if !merged.isEmpty,
               objectLiteralRangeStartsWithAccessor(currentGroup)
               || (objectLiteralRangeStartsWithBlock(currentGroup)
                   && objectLiteralRangeNeedsBraceContinuation(tokens[merged[merged.count - 1].0 ..< merged[merged.count - 1].1]))
            {
                merged[merged.count - 1].1 = end
                continue
            }
            merged.append((start, end))
        }

        // KUU-3175: a `context(...)` clause written on its own line inside an
        // object literal body (`context(i: C)\n    override fun accept()`)
        // lands in its own statement range. It is a declaration prefix, not a
        // member, so no member parser accepts it and `parseObjectLiteralDecl`
        // would return nil — dropping the literal's ObjectDecl and with it
        // every itable entry. Glue the prefix to the declaration that follows.
        var contextMerged: [(Int, Int)] = []
        var pendingPrefixStart: Int? = nil
        for (start, end) in merged {
            if objectLiteralRangeIsDanglingContextClause(tokens[start ..< end]) {
                if pendingPrefixStart == nil {
                    pendingPrefixStart = start
                }
                continue
            }
            contextMerged.append((pendingPrefixStart ?? start, end))
            pendingPrefixStart = nil
        }
        if let pendingPrefixStart, let last = merged.last {
            contextMerged.append((pendingPrefixStart, last.1))
        }
        return contextMerged
    }

    private func objectLiteralRangeIsDanglingContextClause(_ tokens: ArraySlice<Token>) -> Bool {
        var index = tokens.startIndex
        var sawContextClause = false
        while index < tokens.endIndex {
            let kind = tokens[index].kind
            if kind == .symbol(.at) {
                var scan = tokens.index(after: index)
                while scan < tokens.endIndex,
                      tokens[scan].kind.isLabelName || tokens[scan].kind == .symbol(.dot)
                {
                    scan = tokens.index(after: scan)
                }
                if scan < tokens.endIndex, tokens[scan].kind == .symbol(.lParen) {
                    var depth = 0
                    repeat {
                        switch tokens[scan].kind {
                        case .symbol(.lParen): depth += 1
                        case .symbol(.rParen): depth -= 1
                        default: break
                        }
                        scan = tokens.index(after: scan)
                    } while scan < tokens.endIndex && depth > 0
                }
                index = scan
                continue
            }
            if kind == .softKeyword(.context),
               tokens.index(after: index) < tokens.endIndex,
               tokens[tokens.index(after: index)].kind == .symbol(.lParen)
            {
                var scan = tokens.index(after: index)
                var depth = 0
                repeat {
                    switch tokens[scan].kind {
                    case .symbol(.lParen): depth += 1
                    case .symbol(.rParen): depth -= 1
                    default: break
                    }
                    scan = tokens.index(after: scan)
                } while scan < tokens.endIndex && depth > 0
                guard depth == 0 else { return false }
                sawContextClause = true
                index = scan
                continue
            }
            if case let .keyword(keyword) = kind,
               KotlinParser.isDeclarationModifierKeyword(keyword)
            {
                index = tokens.index(after: index)
                continue
            }
            return false
        }
        return sawContextClause
    }

    private func parseObjectLiteralFunctionDecl(from tokens: ArraySlice<Token>) -> FunDecl? {
        let sanitized = strippingMemberSeparatorSemicolons(tokens)
        guard sanitized.contains(where: { $0.kind == .keyword(.fun) }) else {
            return nil
        }
        let parseTokens = objectLiteralMemberParseTokens(from: sanitized)
        let parser = KotlinParser(
            tokens: parseTokens,
            interner: interner,
            diagnostics: diagnostics ?? DiagnosticEngine()
        )
        let parsed = parser.parseFile()
        guard let functionNodeID = firstTopLevelNode(
            ofKind: .funDecl,
            in: parsed.arena,
            root: parsed.root
        ) else {
            return nil
        }
        return BuildASTPhase(diagnostics: diagnostics).makeFunDecl(
            from: functionNodeID,
            in: parsed.arena,
            interner: interner,
            astArena: astArena
        )
    }

    /// Drops only the statement-separator semicolons *between* object literal
    /// members (and any trailing one), keeping semicolons nested inside a
    /// member's own body. A member function separates its statements with them
    /// on a single line — `fun bump(): Int { i = i + 1; return i }` — and
    /// stripping those made the re-parsed body collapse into one malformed
    /// statement, surfacing as `KSWIFTK-TYPE-0001` on the member declaration.
    /// The same applies to accessor bodies and to lambdas inside a property
    /// initializer or `by` delegate expression.
    private func strippingMemberSeparatorSemicolons(
        _ tokens: some Sequence<Token>
    ) -> [Token] {
        var depth = 0
        var result: [Token] = []
        for token in tokens {
            switch token.kind {
            case .symbol(.lBrace), .symbol(.lParen), .symbol(.lBracket):
                depth += 1
            case .symbol(.rBrace), .symbol(.rParen), .symbol(.rBracket):
                depth -= 1
            case .symbol(.semicolon) where depth <= 0:
                continue
            default:
                break
            }
            result.append(token)
        }
        return result
    }

    private func objectLiteralMemberParseTokens(from tokens: [Token]) -> [Token] {
        guard let last = tokens.last else {
            return []
        }
        let eofRange = SourceRange(start: last.range.end, end: last.range.end)
        return tokens + [Token(kind: .eof, range: eofRange)]
    }

    private func firstTopLevelNode(
        ofKind kind: SyntaxKind,
        in arena: SyntaxArena,
        root: NodeID
    ) -> NodeID? {
        for child in arena.children(of: root) {
            guard case let .node(childID) = child else {
                continue
            }
            if arena.node(childID).kind == kind {
                return childID
            }
        }
        return nil
    }

    private func parseObjectLiteralPropertyDecl(from tokens: ArraySlice<Token>) -> PropertyDecl? {
        let sanitized = strippingMemberSeparatorSemicolons(tokens)
        guard let declarationIndex = sanitized.firstIndex(where: {
            $0.kind == .keyword(.val) || $0.kind == .keyword(.var)
        }) else {
            return nil
        }

        let hasLeadingAnnotation = sanitized[..<declarationIndex].contains {
            $0.kind == .symbol(.at)
        }
        let hasTypeParameters = sanitized.index(after: declarationIndex) < sanitized.endIndex
            && sanitized[sanitized.index(after: declarationIndex)].kind == .symbol(.lessThan)
        // `val O.e` inside an object literal is a member extension property:
        // a top-level `.` in the header (before `:`, `=`, or an accessor/`by`
        // suffix) separates the receiver type from the property name. The
        // hand-rolled local-decl prefix parser cannot read receiver-qualified
        // names, so route these through the regular declaration builder, which
        // preserves `PropertyDecl.receiverType`.
        var hasReceiverQualifier = false
        var headerDepth = BuildASTPhase.BracketDepth()
        scanHeader: for token in sanitized.dropFirst(declarationIndex + 1) {
            defer { headerDepth.track(token.kind) }
            guard headerDepth.isAtTopLevel else { continue }
            switch token.kind {
            case .symbol(.dot), .symbol(.questionDot):
                hasReceiverQualifier = true
                break scanHeader
            case .symbol(.colon), .symbol(.assign),
                 .softKeyword(.by), .softKeyword(.get), .softKeyword(.set):
                break scanHeader
            default:
                continue
            }
        }
        if hasLeadingAnnotation || hasTypeParameters || hasReceiverQualifier {
            // The hand-built property path below uses a local-declaration parser
            // that does not consume declaration annotations. Reparse annotated
            // members through the normal declaration builder so their
            // PropertyDecl (and annotation metadata) stays in the object body.
            let parser = KotlinParser(tokens: objectLiteralMemberParseTokens(from: sanitized),
                                      interner: interner, diagnostics: diagnostics ?? DiagnosticEngine())
            let parsed = parser.parseFile()
            guard let node = firstTopLevelNode(ofKind: .propertyDecl, in: parsed.arena, root: parsed.root) else { return nil }
            return BuildASTPhase(diagnostics: diagnostics).makePropertyDecl(from: node, in: parsed.arena,
                                                                           interner: interner, astArena: astArena)
        }
        guard let first = sanitized.first, let last = sanitized.last else {
            return nil
        }

        let propertyRange = SourceRange(start: first.range.start, end: last.range.end)
        guard let prefix = parseObjectLiteralPropertyPrefix(from: sanitized) else {
            return nil
        }

        let suffixTokens = Array(sanitized.dropFirst(prefix.endIndex))
        var getter: PropertyAccessorDecl?
        var setter: PropertyAccessorDecl?
        var delegateExpression: ExprID?
        var delegateBody: FunctionBody?
        var delegateBodyParams: [InternedString] = []

        if !suffixTokens.isEmpty {
            switch suffixTokens[0].kind {
            case .softKeyword(.by):
                let delegateTokens = strippingMemberSeparatorSemicolons(suffixTokens.dropFirst())
                guard let parsedDelegateExpr = parseObjectLiteralExpression(from: delegateTokens) else {
                    return nil
                }
                delegateExpression = parsedDelegateExpr
                if let parsedDelegateBody = objectLiteralDelegateBody(from: parsedDelegateExpr) {
                    delegateBodyParams = parsedDelegateBody.params
                    delegateBody = parsedDelegateBody.body
                }

            case .softKeyword(.get), .softKeyword(.set):
                guard let accessors = parseObjectLiteralAccessors(from: suffixTokens) else {
                    return nil
                }
                getter = accessors.getter
                setter = accessors.setter

            default:
                return nil
            }
        }

        // Keep storage, dispatch, and visibility modifiers when rebuilding an
        // anonymous property. Dropping `override` prevents its accessor from
        // replacing the superclass's abstract vtable slot (KUU-1251); dropping
        // `private`/`internal`/`protected` made the member read as public to
        // the enclosing scope (KUU-3880).
        var modifiers: Modifiers = []
        let declKeywordIndex = sanitized.firstIndex { $0.kind == .keyword(.val) || $0.kind == .keyword(.var) }
            ?? sanitized.endIndex
        for token in sanitized[..<declKeywordIndex] {
            switch token.kind {
            case .keyword(.public): modifiers.insert(.public)
            case .keyword(.private): modifiers.insert(.private)
            case .keyword(.internal): modifiers.insert(.internal)
            case .keyword(.protected): modifiers.insert(.protected)
            case .keyword(.lateinit): modifiers.insert(.lateinit)
            case .keyword(.override): modifiers.insert(.override)
            case .keyword(.open): modifiers.insert(.open)
            case .keyword(.abstract): modifiers.insert(.abstract)
            case .keyword(.final): modifiers.insert(.final)
            default: break
            }
        }

        return PropertyDecl(
            range: propertyRange,
            name: prefix.name,
            modifiers: modifiers,
            type: prefix.typeAnnotation ?? getter?.returnType,
            isVar: prefix.isMutable,
            initializer: prefix.initializer,
            getter: getter,
            setter: setter,
            delegateExpression: delegateExpression,
            delegateBody: delegateBody,
            delegateBodyParams: delegateBodyParams
        )
    }

    private func parseObjectLiteralPropertyPrefix(
        from tokens: [Token]
    ) -> (name: InternedString, isMutable: Bool, typeAnnotation: TypeRefID?, initializer: ExprID?, endIndex: Int)? {
        var searchIndex = 0
        while let accessorIndex = topLevelAccessorStartIndex(in: tokens, from: searchIndex) {
            // A `get`/`set` call inside the initializer (`val x = f() > get() { 1 }`)
            // also matches the accessor heuristic; the truncated prefix is a
            // speculative parse whose diagnostics must not leak when the real
            // full-member parse below wins instead.
            let speculationCheckpoint = diagnostics?.checkpoint()
            if let prefix = parseObjectLiteralLocalDeclPrefix(from: tokens[..<accessorIndex], endIndex: accessorIndex) {
                return prefix
            }
            if let speculationCheckpoint {
                diagnostics?.rollback(to: speculationCheckpoint)
            }
            // `val name get() = ...` has neither a type nor an initializer, so the
            // local-decl parser rejects the prefix. Without this fallback the whole
            // member was re-parsed as one declaration whose `=` (after `get()`)
            // turned the getter body into the property initializer.
            if let bareHeader = parseObjectLiteralBareHeader(from: Array(tokens[..<accessorIndex])) {
                return (bareHeader.name, bareHeader.isMutable, bareHeader.typeAnnotation, nil, accessorIndex)
            }
            searchIndex = accessorIndex + 1
        }

        if let delegateIndex = topLevelDelegateIndex(in: tokens) {
            let speculationCheckpoint = diagnostics?.checkpoint()
            if let prefix = parseObjectLiteralLocalDeclPrefix(from: tokens[..<delegateIndex], endIndex: delegateIndex) {
                return prefix
            }
            if let speculationCheckpoint {
                diagnostics?.rollback(to: speculationCheckpoint)
            }
            if let bareHeader = parseObjectLiteralBareHeader(from: Array(tokens[..<delegateIndex])) {
                return (bareHeader.name, bareHeader.isMutable, bareHeader.typeAnnotation, nil, delegateIndex)
            }
        }

        return parseObjectLiteralLocalDeclPrefix(from: tokens[...], endIndex: tokens.count)
    }

    private func parseObjectLiteralLocalDeclPrefix(
        from tokens: ArraySlice<Token>,
        endIndex: Int
    ) -> (name: InternedString, isMutable: Bool, typeAnnotation: TypeRefID?, initializer: ExprID?, endIndex: Int)? {
        guard !tokens.isEmpty,
              let localDeclExprID = parseLocalDeclFromSlice(
                  tokens, suppressesLocalModifierDiagnostics: true, requiresCompleteInitializer: true
              ),
              let localDeclExpr = astArena.expr(localDeclExprID),
              case let .localDecl(name, isMutable, typeAnnotation, initializer, _, _, _) = localDeclExpr
        else {
            return nil
        }
        return (name, isMutable, typeAnnotation, initializer, endIndex)
    }

    private func parseObjectLiteralBareHeader(
        from tokens: [Token]
    ) -> (name: InternedString, isMutable: Bool, typeAnnotation: TypeRefID?)? {
        var sanitized = tokens.filter { $0.kind != .symbol(.semicolon) }
        if let declIndex = sanitized.firstIndex(where: { $0.kind == .keyword(.val) || $0.kind == .keyword(.var) }) {
            sanitized.removeFirst(declIndex)
        }
        guard sanitized.count >= 2 else {
            return nil
        }

        var depth = BuildASTPhase.BracketDepth()
        for token in sanitized {
            if token.kind == .symbol(.assign), depth.isAtTopLevel {
                return nil
            }
            depth.track(token.kind)
        }

        let isMutable: Bool
        switch sanitized[0].kind {
        case .keyword(.val):
            isMutable = false
        case .keyword(.var):
            isMutable = true
        default:
            return nil
        }

        guard let name = tokenText( sanitized[1]) else {
            return nil
        }

        guard sanitized.count > 2 else {
            return (name, isMutable, nil)
        }
        guard sanitized[2].kind == .symbol(.colon) else {
            return nil
        }

        let typeTokens = Array(sanitized.dropFirst(3))
        guard let typeStart = typeTokens.first?.range else {
            return nil
        }
        let parser = BuildASTPhase.ExpressionParser(
            tokens: typeTokens[...], interner: interner, astArena: astArena, diagnostics: diagnostics
        )
        guard let typeRef = parser.parseTypeReference(typeStart), parser.index == typeTokens.endIndex else {
            return nil
        }
        return (name, isMutable, typeRef)
    }

    private func parseObjectLiteralAccessors(
        from tokens: [Token]
    ) -> (getter: PropertyAccessorDecl?, setter: PropertyAccessorDecl?)? {
        var getter: PropertyAccessorDecl?
        var setter: PropertyAccessorDecl?
        var index = 0

        while index < tokens.count {
            guard let accessorStart = topLevelAccessorStartIndex(in: tokens, from: index),
                  accessorStart == index
            else {
                return nil
            }

            let kind: PropertyAccessorKind
            switch tokens[accessorStart].kind {
            case .softKeyword(.get):
                kind = .getter
            case .softKeyword(.set):
                kind = .setter
            default:
                return nil
            }

            let openParenIndex = accessorStart + 1
            guard openParenIndex < tokens.count,
                  tokens[openParenIndex].kind == .symbol(.lParen),
                  let closeParenIndex = matchingParenIndex(in: tokens, openIndex: openParenIndex)
            else {
                return nil
            }

            let parameterName: InternedString? = if kind == .setter {
                objectLiteralSetterParameterName(from: Array(tokens[openParenIndex ... closeParenIndex]))
            } else {
                nil
            }

            guard let body = parseObjectLiteralAccessorBody(in: tokens, startIndex: closeParenIndex + 1) else {
                return nil
            }
            let rangeEndIndex = body.nextIndex > accessorStart
                ? min(body.nextIndex - 1, tokens.count - 1)
                : closeParenIndex
            let accessorRange = SourceRange(
                start: tokens[accessorStart].range.start,
                end: tokens[rangeEndIndex].range.end
            )
            let accessor = PropertyAccessorDecl(
                range: accessorRange,
                kind: kind,
                parameterName: parameterName,
                returnType: BuildASTPhase(diagnostics: diagnostics ?? DiagnosticEngine())
                    .accessorReturnType(
                        from: Array(tokens[accessorStart ..< body.nextIndex]),
                        kind: kind,
                        interner: interner,
                        astArena: astArena
                    ),
                body: body.functionBody
            )

            switch kind {
            case .getter:
                if getter == nil {
                    getter = accessor
                }
            case .setter:
                if setter == nil {
                    setter = accessor
                }
            }
            index = body.nextIndex
        }

        return (getter, setter)
    }

    private func parseObjectLiteralAccessorBody(
        in tokens: [Token],
        startIndex: Int
    ) -> (functionBody: FunctionBody, nextIndex: Int)? {
        guard startIndex <= tokens.count else {
            return nil
        }
        if startIndex == tokens.count {
            return (.unit, startIndex)
        }

        switch tokens[startIndex].kind {
        case .symbol(.assign):
            let exprStart = startIndex + 1
            var searchIndex = exprStart
            while let nextAccessorIndex = topLevelAccessorStartIndex(in: tokens, from: searchIndex) {
                let prefixTokens = strippingMemberSeparatorSemicolons(tokens[exprStart ..< nextAccessorIndex])
                if let expression = parseObjectLiteralExpression(from: prefixTokens, requiresCompleteExpression: true),
                   let range = astArena.exprRange(expression) {
                    return (.expr(expression, range), nextAccessorIndex)
                }
                searchIndex = nextAccessorIndex + 1
            }
            let exprTokens = strippingMemberSeparatorSemicolons(tokens[exprStart...])
            guard let exprID = parseObjectLiteralExpression(from: exprTokens),
                  let range = astArena.exprRange(exprID)
            else {
                return nil
            }
            return (.expr(exprID, range), tokens.count)

        case .symbol(.lBrace):
            guard let blockEndIndex = matchingBraceIndex(in: tokens, openIndex: startIndex),
                  let blockBody = parseObjectLiteralBlockBody(from: Array(tokens[startIndex ... blockEndIndex]))
            else {
                return nil
            }
            return (blockBody, blockEndIndex + 1)

        default:
            if let nextAccessorIndex = topLevelAccessorStartIndex(in: tokens, from: startIndex),
               nextAccessorIndex == startIndex
            {
                return (.unit, startIndex)
            }
            return nil
        }
    }

    private func parseObjectLiteralExpression(
        from tokens: [Token],
        requiresCompleteExpression: Bool = false
    ) -> ExprID? {
        guard !tokens.isEmpty else {
            return nil
        }
        let parser = BuildASTPhase.ExpressionParser(
            tokens: tokens[...],
            interner: interner,
            astArena: astArena,
            diagnostics: requiresCompleteExpression ? nil : diagnostics
        )
        guard let expression = parser.parse() else { return nil }
        if requiresCompleteExpression,
           parser.index != tokens.endIndex || parser.hasIncompleteExpression {
            return nil
        }
        return expression
    }

    private func parseObjectLiteralBlockBody(from tokens: [Token]) -> FunctionBody? {
        guard !tokens.isEmpty,
              let blockExprID = BuildASTPhase.ExpressionParser(
                  tokens: tokens[...],
                  interner: interner,
                  astArena: astArena,
                  diagnostics: diagnostics
              ).parseBlockExpression(),
              let blockExpr = astArena.expr(blockExprID),
              case let .blockExpr(statements, trailingExpr, range) = blockExpr
        else {
            return nil
        }

        var bodyExprs = statements
        if let trailingExpr {
            bodyExprs.append(trailingExpr)
        }
        return .block(bodyExprs, range)
    }

    private func objectLiteralDelegateBody(from exprID: ExprID) -> (params: [InternedString], body: FunctionBody)? {
        guard let expr = astArena.expr(exprID) else {
            return nil
        }

        let trailingLambdaExprID: ExprID? = switch expr {
        case let .call(_, _, args, _):
            args.last?.expr
        case let .memberCall(_, _, _, args, _):
            args.last?.expr
        default:
            nil
        }

        guard let trailingLambdaExprID,
              let lambdaExpr = astArena.expr(trailingLambdaExprID),
              case let .lambdaLiteral(params, bodyExprID, _, _) = lambdaExpr
        else {
            return nil
        }

        guard let bodyExpr = astArena.expr(bodyExprID) else {
            return nil
        }
        switch bodyExpr {
        case let .blockExpr(statements, trailingExpr, range):
            var exprs = statements
            if let trailingExpr {
                exprs.append(trailingExpr)
            }
            return (params, .block(exprs, range))

        default:
            guard let range = astArena.exprRange(bodyExprID) else {
                return nil
            }
            return (params, .expr(bodyExprID, range))
        }
    }

    private func objectLiteralRangeStartsWithAccessor(_ tokens: ArraySlice<Token>) -> Bool {
        guard let firstToken = tokens.first else {
            return false
        }
        return switch firstToken.kind {
        case .softKeyword(.get), .softKeyword(.set):
            true
        default:
            false
        }
    }

    private func objectLiteralRangeStartsWithBlock(_ tokens: ArraySlice<Token>) -> Bool {
        tokens.first?.kind == .symbol(.lBrace)
    }

    private func objectLiteralRangeNeedsBraceContinuation(_ tokens: ArraySlice<Token>) -> Bool {
        let combined = Array(tokens).filter { $0.kind != .symbol(.semicolon) }
        guard !combined.isEmpty else {
            return false
        }
        if topLevelDelegateIndex(in: combined) != nil {
            return true
        }

        guard let accessorStart = topLevelAccessorStartIndex(in: combined, from: 0, allowIncompleteHeader: true) else {
            return false
        }
        let openParenIndex = accessorStart + 1
        guard openParenIndex < combined.count,
              combined[openParenIndex].kind == .symbol(.lParen),
              let closeParenIndex = matchingParenIndex(in: combined, openIndex: openParenIndex)
        else {
            return false
        }
        return closeParenIndex == combined.count - 1
    }

    private func topLevelDelegateIndex(in tokens: [Token]) -> Int? {
        var depth = BuildASTPhase.BracketDepth()
        for (index, token) in tokens.enumerated() {
            if token.kind == .symbol(.assign), depth.isBracketBraceParenTopLevel {
                return nil
            }
            if case .softKeyword(.by) = token.kind,
               depth.isBracketBraceParenTopLevel
            {
                return index
            }
            depth.track(token.kind)
        }
        return nil
    }

    private func classifyObjectAccessorToken(_ kind: TokenKind) -> UInt64 {
        let cls: UInt64 = switch kind {
        case .softKeyword(.get): 1
        case .softKeyword(.set): 2
        case .symbol(.lParen): 5
        case .symbol(.rParen): 6
        case .symbol(.assign): 7
        case .symbol(.lBrace): 8
        case .symbol(.rBrace): 9
        case .symbol(.lBracket): 10
        case .symbol(.rBracket): 11
        case .symbol(.bang): 12
        case .templateExprStart: 13
        case .templateExprEnd: 14
        default: 0
        }
        return cls + (BuildASTPhase.isStatementContinuationAtLineEnd(kind) ? 256 : 0)
    }

    private func topLevelAccessorStartIndex(
        in tokens: [Token],
        from startIndex: Int,
        allowIncompleteHeader: Bool = false
    ) -> Int? {
        guard startIndex < tokens.count else {
            return nil
        }
        if tokens.count <= 4096 {
            var input: [UInt64] = [
                UInt64(tokens.count), UInt64(startIndex + 1), allowIncompleteHeader ? 1 : 0,
            ]
            input.reserveCapacity(3 + tokens.count)
            for token in tokens {
                input.append(classifyObjectAccessorToken(token.kind))
            }
            if let result = LeanParser.objectAccessorScan(input) {
                return result == 0 ? nil : result - 1
            }
        }
        return topLevelAccessorStartIndexFallback(
            in: tokens, from: startIndex, allowIncompleteHeader: allowIncompleteHeader
        )
    }

    private func topLevelAccessorStartIndexFallback(
        in tokens: [Token],
        from startIndex: Int,
        allowIncompleteHeader: Bool = false
    ) -> Int? {
        guard startIndex < tokens.count else {
            return nil
        }

        var depth = BuildASTPhase.BracketDepth()
        if startIndex > 0 {
            for token in tokens[..<startIndex] {
                depth.track(token.kind)
            }
        }

        for index in startIndex ..< tokens.count {
            let token = tokens[index]
            let isAccessorKeyword = switch token.kind {
            case .softKeyword(.get), .softKeyword(.set):
                true
            default:
                false
            }
            if isAccessorKeyword,
               depth.isBracketBraceParenTopLevel,
               index + 1 < tokens.count,
               tokens[index + 1].kind == .symbol(.lParen)
            {
                if index > 0 {
                    let previous = tokens[index - 1].kind
                    if BuildASTPhase.isStatementContinuationAtLineEnd(previous)
                        || previous == .symbol(.bang)
                    {
                        continue
                    }
                }
                if let closeParen = matchingParenIndex(in: tokens, openIndex: index + 1) {
                    let bodyStart = closeParen + 1
                    if bodyStart < tokens.count {
                        switch tokens[bodyStart].kind {
                        case .symbol(.assign), .symbol(.lBrace):
                            return index
                        default:
                            break
                        }
                    } else if allowIncompleteHeader {
                        return index
                    }
                }
            }
            depth.track(token.kind)
        }
        return nil
    }

    private func matchingParenIndex(in tokens: [Token], openIndex: Int) -> Int? {
        guard openIndex < tokens.count,
              tokens[openIndex].kind == .symbol(.lParen)
        else {
            return nil
        }

        var depth = 1
        for index in (openIndex + 1) ..< tokens.count {
            switch tokens[index].kind {
            case .symbol(.lParen):
                depth += 1
            case .symbol(.rParen):
                depth -= 1
                if depth == 0 {
                    return index
                }
            default:
                break
            }
        }
        return nil
    }

    private func matchingBraceIndex(in tokens: [Token], openIndex: Int) -> Int? {
        guard openIndex < tokens.count,
              tokens[openIndex].kind == .symbol(.lBrace)
        else {
            return nil
        }

        var depth = 1
        for index in (openIndex + 1) ..< tokens.count {
            switch tokens[index].kind {
            case .symbol(.lBrace):
                depth += 1
            case .symbol(.rBrace):
                depth -= 1
                if depth == 0 {
                    return index
                }
            default:
                break
            }
        }
        return nil
    }

    private func objectLiteralSetterParameterName(from tokens: [Token]) -> InternedString? {
        guard let openParenIndex = tokens.firstIndex(where: { $0.kind == .symbol(.lParen) }) else {
            return nil
        }
        for token in tokens[(openParenIndex + 1)...] {
            if token.kind == .symbol(.rParen) {
                break
            }
            if TypeRefParserCore.isDeclarationNameToken(token.kind),
               let name = tokenText(token)
            {
                return name
            }
        }
        return nil
    }

}
