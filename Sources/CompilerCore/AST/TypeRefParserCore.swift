
enum TypeRefParserCore {
    struct Options {
        var allowQualifiedPath: Bool
        var allowFunctionType: Bool
        var allowKeywordIdentifiers: Bool
        var reserveVarianceKeywords: Bool
        var allowTypeAnnotations: Bool

        static let declaration = Options(
            allowQualifiedPath: true,
            allowFunctionType: true,
            allowKeywordIdentifiers: true,
            reserveVarianceKeywords: true,
            allowTypeAnnotations: true
        )

        static let expressionInline = Options(
            allowQualifiedPath: true,
            allowFunctionType: false,
            allowKeywordIdentifiers: true,
            reserveVarianceKeywords: false,
            allowTypeAnnotations: true
        )
    }

    struct TypeRefParseResult {
        let ref: TypeRefID
        let consumed: Int
    }

    private final class TokenBuffer {
        let slice: ArraySlice<Token>
        lazy var array = Array(slice)

        var count: Int { slice.count }

        init(_ slice: ArraySlice<Token>) {
            self.slice = slice
        }

        subscript(index: Int) -> Token {
            slice[slice.startIndex + index]
        }
    }

    // Function-type recursion retains several native frames per nested type.
    // Keep enough headroom for the smaller stacks used by macOS test workers.
    static let maxRecursionDepth = 32

    private static func reportTypeRecursionDepthExceeded(
        diagnostics: DiagnosticEngine?,
        range: SourceRange?
    ) {
        diagnostics?.error(
            "KSWIFTK-PARSE-TYPE-DEPTH",
            "Type nesting is too deep (exceeded maximum depth of \(maxRecursionDepth))",
            range: range
        )
    }

    static func isTypeLikeNameToken(_ kind: TokenKind) -> Bool {
        isTypeNameToken(kind, options: .declaration)
    }

    static func isDeclarationNameToken(_ kind: TokenKind) -> Bool {
        if case .softKeyword(.out) = kind {
            return true
        }
        return isTypeLikeNameToken(kind)
    }

    static func parseTypeRefPrefix(
        _ tokens: ArraySlice<Token>,
        interner: StringInterner,
        astArena: ASTArena,
        options: Options,
        diagnostics: DiagnosticEngine? = nil,
        recursionDepth: Int = 0
    ) -> TypeRefParseResult? {
        guard !tokens.isEmpty else {
            return nil
        }
        let buffer = TokenBuffer(tokens)
        guard let parsed = parseTypeRefPrefix(
            buffer,
            from: 0,
            interner: interner,
            astArena: astArena,
            options: options,
            diagnostics: diagnostics,
            recursionDepth: recursionDepth
        ) else {
            return nil
        }
        return TypeRefParseResult(ref: parsed.ref, consumed: parsed.next)
    }

    private static func parseTypeRefPrefix(
        _ tokens: TokenBuffer,
        from start: Int,
        interner: StringInterner,
        astArena: ASTArena,
        options: Options,
        diagnostics: DiagnosticEngine?,
        recursionDepth: Int
    ) -> (ref: TypeRefID, next: Int)? {
        guard recursionDepth <= maxRecursionDepth else {
            reportTypeRecursionDepthExceeded(
                diagnostics: diagnostics,
                range: start < tokens.count ? tokens[start].range : nil
            )
            return nil
        }

        guard let first = parseSingleTypeRefPrefix(
            tokens,
            from: start,
            interner: interner,
            astArena: astArena,
            options: options,
            diagnostics: diagnostics,
            recursionDepth: recursionDepth
        ) else {
            return nil
        }

        var next = first.next
        var parts: [TypeRefID] = [first.ref]

        while next < tokens.count, tokens[next].kind == .symbol(.amp) {
            let saved = next
            next += 1
            guard let part = parseSingleTypeRefPrefix(
                tokens,
                from: next,
                interner: interner,
                astArena: astArena,
                options: options,
                diagnostics: diagnostics,
                recursionDepth: recursionDepth
            ) else {
                next = saved
                break
            }
            parts.append(part.ref)
            next = part.next
        }

        if parts.count == 1 {
            return (first.ref, next)
        }

        let intersection = astArena.appendTypeRef(.intersection(parts: parts))
        return (intersection, next)
    }

    private static func parseSingleTypeRefPrefix(
        _ tokens: TokenBuffer,
        from start: Int,
        interner: StringInterner,
        astArena: ASTArena,
        options: Options,
        diagnostics: DiagnosticEngine?,
        recursionDepth: Int
    ) -> (ref: TypeRefID, next: Int)? {
        guard start < tokens.count else {
            return nil
        }

        guard recursionDepth <= maxRecursionDepth else {
            reportTypeRecursionDepthExceeded(
                diagnostics: diagnostics,
                range: start < tokens.count ? tokens[start].range : nil
            )
            return nil
        }

        if options.allowTypeAnnotations, tokens[start].kind == .symbol(.at) {
            var annotations: [AnnotationNode] = []
            var next = start
            while let parsedAnnotation = AnnotationParsingSupport.parseAnnotation(
                from: tokens.array,
                start: next,
                interner: interner,
                allowUseSiteTarget: false,
                typeContext: true
            ) {
                if parsedAnnotation.invalidUseSiteTargetRange != nil {
                    diagnostics?.error(
                        "KSWIFTK-PARSE-TYPE-ANNOTATION",
                        "Use-site targets are not allowed on type annotations.",
                        range: parsedAnnotation.invalidUseSiteTargetRange
                    )
                }
                annotations.append(parsedAnnotation.annotation)
                next = parsedAnnotation.nextIndex
            }
            guard !annotations.isEmpty,
                  let base = parseSingleTypeRefPrefix(
                      tokens,
                      from: next,
                      interner: interner,
                      astArena: astArena,
                      options: Options(
                          allowQualifiedPath: options.allowQualifiedPath,
                          allowFunctionType: options.allowFunctionType,
                          allowKeywordIdentifiers: options.allowKeywordIdentifiers,
                          reserveVarianceKeywords: options.reserveVarianceKeywords,
                          allowTypeAnnotations: true
                      ),
                      diagnostics: diagnostics,
                      recursionDepth: recursionDepth + 1
                  )
            else {
                return nil
            }
            let annotated = astArena.appendTypeRef(.annotated(base: base.ref, annotations: annotations))
            return (annotated, base.next)
        }

        if options.allowFunctionType,
           let functionType = parseFunctionTypeRefPrefix(
               tokens,
               from: start,
               interner: interner,
               astArena: astArena,
               options: options,
               diagnostics: diagnostics,
               recursionDepth: recursionDepth
           )
        {
            return functionType
        }

        if tokens[start].kind == .symbol(.lParen),
           let closeParen = findMatchingCloseParen(in: tokens, from: start, diagnostics: diagnostics),
           let inner = parseTypeRefPrefix(
               tokens,
               from: start + 1,
               interner: interner,
               astArena: astArena,
               options: options,
               diagnostics: diagnostics,
               recursionDepth: recursionDepth + 1
           ),
           inner.next == closeParen
        {
            var next = closeParen + 1
            var ref = inner.ref
            if next < tokens.count, tokens[next].kind == .symbol(.question) {
                next += 1
                ref = nullableVariant(of: ref, astArena: astArena)
            }
            if next < tokens.count, tokens[next].kind == .symbol(.arrow) {
                // `(T) -> U` reaching here means the caller disallowed function
                // types; returning just `T` would leave `-> U` dangling.
                return nil
            }
            return (ref, next)
        }

        guard let firstName = identifier(
            from: tokens[start],
            interner: interner,
            options: options
        ) else {
            return nil
        }

        var segments: [NamedTypeSegment] = [NamedTypeSegment(name: firstName)]
        var next = start + 1

        if next < tokens.count,
           let parsedArgs = parseTypeArgRefsPrefix(
               tokens,
               from: next,
               interner: interner,
               astArena: astArena,
               options: options,
               diagnostics: diagnostics,
               recursionDepth: recursionDepth
           )
        {
            segments[0] = NamedTypeSegment(name: firstName, args: parsedArgs.args)
            next = parsedArgs.next
        }

        if options.allowQualifiedPath {
            while next + 1 < tokens.count,
                  tokens[next].kind == .symbol(.dot),
                  let name = identifier(from: tokens[next + 1], interner: interner, options: options)
            {
                segments.append(NamedTypeSegment(name: name))
                next += 2

                if next < tokens.count,
                   let parsedArgs = parseTypeArgRefsPrefix(
                       tokens,
                       from: next,
                       interner: interner,
                       astArena: astArena,
                       options: options,
                       diagnostics: diagnostics,
                       recursionDepth: recursionDepth
                   )
                {
                    segments[segments.count - 1] = NamedTypeSegment(name: name, args: parsedArgs.args)
                    next = parsedArgs.next
                }
            }
        }

        let receiverTypeRef: TypeRef = if segments.dropLast().contains(where: { !$0.args.isEmpty }) {
            .qualifiedNamed(segments: segments, nullable: false)
        } else {
            .named(path: segments.map(\.name), args: segments.last?.args ?? [], nullable: false)
        }
        let receiverRef = astArena.appendTypeRef(receiverTypeRef)
        if options.allowFunctionType {
            if let receiverFnType = parseReceiverFunctionTypeRefSuffix(
                tokens,
                from: next,
                contextReceivers: [],
                receiver: receiverRef,
                isSuspend: false,
                interner: interner,
                astArena: astArena,
                options: options,
                diagnostics: diagnostics,
                recursionDepth: recursionDepth
            ) {
                return receiverFnType
            }
        }

        if next < tokens.count, tokens[next].kind == .symbol(.question) {
            return (nullableVariant(of: receiverRef, astArena: astArena), next + 1)
        }
        return (receiverRef, next)
    }

    private static func parseTypeArgRefsPrefix(
        _ tokens: TokenBuffer,
        from start: Int,
        interner: StringInterner,
        astArena: ASTArena,
        options: Options,
        diagnostics: DiagnosticEngine?,
        recursionDepth: Int
    ) -> (args: [TypeArgRef], next: Int)? {
        guard start < tokens.count,
              let opening = typeRefArgumentAction(
                  in: tokens, at: start, phase: .opening, diagnostics: diagnostics
              ),
              opening == .opened
        else { return nil }

        guard recursionDepth <= maxRecursionDepth else {
            reportTypeRecursionDepthExceeded(
                diagnostics: diagnostics,
                range: start < tokens.count ? tokens[start].range : nil
            )
            return nil
        }

        var args: [TypeArgRef] = []
        var next = start + 1
        var phase = LeanParser.TypeRefArgumentPhase.firstArgument

        while true {
            guard let action = typeRefArgumentAction(
                in: tokens, at: next, phase: phase, diagnostics: diagnostics
            ) else {
                return nil
            }

            switch action {
            case .reject, .opened:
                return nil
            case .close:
                return (args, next + 1)
            case .comma:
                next += 1
                phase = .afterComma
            case .star:
                args.append(.star)
                next += 1
                phase = .afterArgument
            case .invariant, .inProjection, .outProjection:
                let variance: TypeVariance
                let typeStart: Int
                switch action {
                case .invariant:
                    variance = .invariant
                    typeStart = next
                case .inProjection:
                    variance = .in
                    typeStart = next + 1
                case .outProjection:
                    variance = .out
                    typeStart = next + 1
                default:
                    return nil
                }

                guard let inner = parseTypeRefPrefix(
                    tokens,
                    from: typeStart,
                    interner: interner,
                    astArena: astArena,
                    options: options,
                    diagnostics: diagnostics,
                    recursionDepth: recursionDepth + 1
                ), inner.next > typeStart, inner.next <= tokens.count else {
                    return nil
                }
                switch variance {
                case .invariant:
                    args.append(.invariant(inner.ref))
                case .out:
                    args.append(.out(inner.ref))
                case .in:
                    args.append(.in(inner.ref))
                }
                next = inner.next
                phase = .afterArgument
            }
        }
    }

    private static func typeRefArgumentAction(
        in tokens: TokenBuffer,
        at index: Int,
        phase: LeanParser.TypeRefArgumentPhase,
        diagnostics: DiagnosticEngine?
    ) -> LeanParser.TypeRefArgumentAction? {
        let token = index >= 0 && index < tokens.count ? tokens[index] : nil
        return LeanParser.typeRefArgumentAction(
            for: token?.kind ?? .eof,
            phase: phase,
            diagnostics: diagnostics,
            range: token?.rangeIfAvailable
        )
    }

    private static func parseFunctionTypeRefPrefix(
        _ tokens: TokenBuffer,
        from start: Int,
        interner: StringInterner,
        astArena: ASTArena,
        options: Options,
        diagnostics: DiagnosticEngine?,
        recursionDepth: Int
    ) -> (ref: TypeRefID, next: Int)? {
        guard recursionDepth <= maxRecursionDepth else {
            reportTypeRecursionDepthExceeded(
                diagnostics: diagnostics,
                range: start < tokens.count ? tokens[start].range : nil
            )
            return nil
        }

        var next = start
        var contextReceivers: [TypeRefID] = []
        var isSuspend = false

        if next < tokens.count, isSuspendModifierToken(tokens[next].kind) {
            isSuspend = true
            next += 1
        }

        if let parsedContext = parseContextFunctionTypeParams(
            tokens,
            from: next,
            interner: interner,
            astArena: astArena,
            options: options,
            diagnostics: diagnostics,
            recursionDepth: recursionDepth
        ) {
            contextReceivers = parsedContext.refs
            next = parsedContext.next
        }

        if !isSuspend, next < tokens.count, isSuspendModifierToken(tokens[next].kind) {
            isSuspend = true
            next += 1
        }

        // into the parsed type. Re-dispatch only when the result is a
        // function type so `suspend @A Int` stays an error, as in kotlinc.
        if isSuspend, next < tokens.count, tokens[next].kind == .symbol(.at) {
            guard let parsed = parseSingleTypeRefPrefix(
                tokens,
                from: next,
                interner: interner,
                astArena: astArena,
                options: options,
                diagnostics: diagnostics,
                recursionDepth: recursionDepth + 1
            ), let wrapped = wrapTypeRefInGroup(
                parsed.ref,
                astArena: astArena,
                contextReceivers: contextReceivers,
                isSuspend: true,
                nullable: false
            ), unwrapsToFunctionType(wrapped, astArena: astArena) else {
                return nil
            }
            return (wrapped, parsed.next)
        }

        if (isSuspend || !contextReceivers.isEmpty),
           next < tokens.count,
           tokens[next].kind != .symbol(.lParen)
        {
            guard let receiverParse = parseNamedTypeOnly(
                tokens, from: next, interner: interner, astArena: astArena, options: options, diagnostics: diagnostics, recursionDepth: recursionDepth
            ),
                let receiverFunctionType = parseReceiverFunctionTypeRefSuffix(
                    tokens,
                    from: receiverParse.next,
                    contextReceivers: contextReceivers,
                    receiver: receiverParse.ref,
                    isSuspend: isSuspend,
                    interner: interner,
                    astArena: astArena,
                    options: options,
                    diagnostics: diagnostics,
                    recursionDepth: recursionDepth
                )
            else {
                return nil
            }
            return receiverFunctionType
        }

        guard next < tokens.count,
              tokens[next].kind == .symbol(.lParen)
        else {
            return nil
        }

        guard let closeParen = findMatchingCloseParen(in: tokens, from: next, diagnostics: diagnostics) else {
            return nil
        }

        guard closeParen + 1 < tokens.count,
              tokens[closeParen + 1].kind == .symbol(.arrow)
        else {
            guard let inner = parseTypeRefPrefix(
                tokens,
                from: next + 1,
                interner: interner,
                astArena: astArena,
                options: options,
                diagnostics: diagnostics,
                recursionDepth: recursionDepth + 1
            ),
                  inner.next == closeParen
            else {
                return nil
            }
            var end = closeParen + 1
            var nullable = false
            while end < tokens.count, tokens[end].kind == .symbol(.question) {
                nullable = true
                end += 1
            }
            let receiver = nullable ? nullableVariant(of: inner.ref, astArena: astArena) : inner.ref
            if let receiverFnType = parseReceiverFunctionTypeRefSuffix(
                tokens,
                from: end,
                contextReceivers: contextReceivers,
                receiver: receiver,
                isSuspend: isSuspend,
                interner: interner,
                astArena: astArena,
                options: options,
                diagnostics: diagnostics,
                recursionDepth: recursionDepth
            ) {
                return receiverFnType
            }
            guard let grouped = wrapTypeRefInGroup(
                inner.ref,
                astArena: astArena,
                contextReceivers: contextReceivers,
                isSuspend: isSuspend,
                nullable: nullable
            )
            else {
                return nil
            }
            return (grouped, end)
        }

        guard let params = parseFunctionParamRefs(
            in: tokens,
            range: (next + 1) ..< closeParen,
            interner: interner,
            astArena: astArena,
            options: options,
            diagnostics: diagnostics,
            recursionDepth: recursionDepth
        ) else {
            return nil
        }

        let returnStart = closeParen + 2
        guard let returnRef = parseTypeRefPrefix(
            tokens,
            from: returnStart,
            interner: interner,
            astArena: astArena,
            options: options,
            diagnostics: diagnostics,
            recursionDepth: recursionDepth + 1
        ) else {
            return nil
        }

        let ref = astArena.appendTypeRef(.functionType(
            contextReceivers: contextReceivers,
            receiver: nil,
            params: params,
            returnType: returnRef.ref,
            isSuspend: isSuspend,
            nullable: false
        ))

        return (ref, returnRef.next)
    }

    private static func wrapTypeRefInGroup(
        _ refID: TypeRefID,
        astArena: ASTArena,
        contextReceivers: [TypeRefID],
        isSuspend: Bool,
        nullable: Bool
    ) -> TypeRefID? {
        guard let ref = astArena.typeRef(refID) else {
            return nil
        }
        if !nullable, contextReceivers.isEmpty, !isSuspend {
            return refID
        }
        switch ref {
        case let .named(path, args, innerNullable):
            return astArena.appendTypeRef(.named(path: path, args: args, nullable: innerNullable || nullable))
        case let .qualifiedNamed(segments, innerNullable):
            return astArena.appendTypeRef(.qualifiedNamed(segments: segments, nullable: innerNullable || nullable))
        case let .functionType(innerContextReceivers, receiver, params, returnType, innerIsSuspend, innerNullable):
            return astArena.appendTypeRef(.functionType(
                contextReceivers: contextReceivers + innerContextReceivers,
                receiver: receiver,
                params: params,
                returnType: returnType,
                isSuspend: isSuspend || innerIsSuspend,
                nullable: innerNullable || nullable
            ))
        case let .annotated(base, annotations):
            guard let wrappedBase = wrapTypeRefInGroup(
                base,
                astArena: astArena,
                contextReceivers: contextReceivers,
                isSuspend: isSuspend,
                nullable: nullable
            ) else {
                return nil
            }
            return astArena.appendTypeRef(.annotated(base: wrappedBase, annotations: annotations))
        case .intersection:
            return nullable ? nil : refID
        }
    }

    private static func unwrapsToFunctionType(_ refID: TypeRefID, astArena: ASTArena) -> Bool {
        var current = refID
        while let ref = astArena.typeRef(current) {
            switch ref {
            case .functionType:
                return true
            case let .annotated(base, _):
                current = base
            case .named, .qualifiedNamed, .intersection:
                return false
            }
        }
        return false
    }

    private static func isSuspendModifierToken(_ kind: TokenKind) -> Bool {
        if case .keyword(.suspend) = kind {
            return true
        }
        if case let .softKeyword(keyword) = kind {
            return keyword.rawValue == "suspend"
        }
        return false
    }

    private static func classifyContextParamToken(_ kind: TokenKind) -> UInt64 {
        switch kind {
        case .softKeyword(.context): return 1
        case .symbol(.lParen): return 2
        case .symbol(.rParen): return 3
        case .symbol(.comma): return 4
        case .symbol(.lBracket): return 5
        case .symbol(.rBracket): return 6
        case .symbol(.lBrace): return 7
        case .symbol(.rBrace): return 8
        case .templateExprStart: return 9
        case .templateExprEnd: return 10
        default: return 0
        }
    }

    /// Lean-driven scan: the comma boundaries and close position come from
    /// the verified scan; each segment is validated by parsing it as a type
    /// reference exactly covering the segment, as in the original.
    private static func leanScanContextParams(
        _ tokens: TokenBuffer,
        from start: Int,
        interner: StringInterner,
        astArena: ASTArena,
        options: Options,
        diagnostics: DiagnosticEngine?,
        recursionDepth: Int
    ) -> (refs: [TypeRefID], next: Int)?? {
        let count = tokens.count - start
        var input: [UInt64] = [UInt64(count)]
        input.reserveCapacity(1 + count)
        for index in start ..< tokens.count {
            input.append(classifyContextParamToken(tokens[index].kind))
        }
        guard let scanOutcome = LeanParser.contextParamsScan(input) else { return nil }
        guard let outcome = scanOutcome else {
            // The scan itself failed — the shape is invalid, matching the
            // original's nil result.
            return .some(nil)
        }
        var refs: [TypeRefID] = []
        var segStart = 2
        let boundaries = outcome.commas + [outcome.closeIndex]
        for boundary in boundaries {
            let absStart = start + segStart
            let absEnd = start + boundary
            guard absStart < absEnd,
                  let parsed = parseTypeRefPrefix(
                      tokens,
                      from: absStart,
                      interner: interner,
                      astArena: astArena,
                      options: options,
                      diagnostics: diagnostics,
                      recursionDepth: recursionDepth + 1
                  ),
                  parsed.next == absEnd
            else {
                return .some(nil)
            }
            refs.append(parsed.ref)
            segStart = boundary + 1
        }
        guard !refs.isEmpty else { return .some(nil) }
        return .some((refs, start + outcome.closeIndex + 1))
    }

    private static func parseContextFunctionTypeParams(
        _ tokens: TokenBuffer,
        from start: Int,
        interner: StringInterner,
        astArena: ASTArena,
        options: Options,
        diagnostics: DiagnosticEngine?,
        recursionDepth: Int
    ) -> (refs: [TypeRefID], next: Int)? {
        guard start < tokens.count,
              case .softKeyword(.context) = tokens[start].kind,
              start + 1 < tokens.count,
              tokens[start + 1].kind == .symbol(.lParen)
        else {
            return nil
        }

        guard recursionDepth <= maxRecursionDepth else {
            reportTypeRecursionDepthExceeded(
                diagnostics: diagnostics,
                range: start < tokens.count ? tokens[start].range : nil
            )
            return nil
        }

        if tokens.count - start <= 512,
           let leanResult = leanScanContextParams(
               tokens, from: start, interner: interner, astArena: astArena,
               options: options, diagnostics: diagnostics, recursionDepth: recursionDepth
           )
        {
            return leanResult
        }

        var next = start + 2
        var depth = 1
        var currentStart = next
        var refs: [TypeRefID] = []
        var bracketDepth = BuildASTPhase.BracketDepth()

        while next < tokens.count {
            let token = tokens[next]
            if token.kind == .symbol(.lParen) {
                depth += 1
            } else if token.kind == .symbol(.rParen) {
                depth -= 1
                if depth == 0 {
                    guard currentStart < next,
                          let parsed = parseTypeRefPrefix(
                              tokens,
                              from: currentStart,
                              interner: interner,
                              astArena: astArena,
                              options: options,
                              diagnostics: diagnostics,
                              recursionDepth: recursionDepth + 1
                          ),
                          parsed.next == next
                    else {
                        return nil
                    }
                    refs.append(parsed.ref)
                    return refs.isEmpty ? nil : (refs, next + 1)
                }
            } else if token.kind == .symbol(.comma), depth == 1, bracketDepth.isAtTopLevel {
                guard currentStart < next,
                      let parsed = parseTypeRefPrefix(
                          tokens,
                          from: currentStart,
                          interner: interner,
                          astArena: astArena,
                          options: options,
                          diagnostics: diagnostics,
                          recursionDepth: recursionDepth + 1
                      ),
                      parsed.next == next
                else {
                    return nil
                }
                refs.append(parsed.ref)
                currentStart = next + 1
            }

            if depth == 1 {
                bracketDepth.track(token.kind)
            }
            next += 1
        }

        return nil
    }

    private static func parseFunctionParamRefs(
        in tokens: TokenBuffer,
        range: Range<Int>,
        interner: StringInterner,
        astArena: ASTArena,
        options: Options,
        diagnostics: DiagnosticEngine?,
        recursionDepth: Int
    ) -> [TypeRefID]? {
        guard recursionDepth <= maxRecursionDepth else {
            reportTypeRecursionDepthExceeded(
                diagnostics: diagnostics,
                range: range.lowerBound < tokens.count ? tokens[range.lowerBound].range : nil
            )
            return nil
        }

        guard !range.isEmpty else {
            return []
        }

        var refs: [TypeRefID] = []
        var segmentStart = range.lowerBound
        while segmentStart < range.upperBound {
            guard let boundary = LeanParser.nextFunctionParameterBoundary(
                in: tokens.array,
                from: segmentStart,
                to: range.upperBound
            ),
                  boundary.typeStart < boundary.separator,
                  let parsed = parseTypeRefPrefix(
                      tokens,
                      from: boundary.typeStart,
                      interner: interner,
                      astArena: astArena,
                      options: options,
                      diagnostics: diagnostics,
                      recursionDepth: recursionDepth + 1
                  ),
                  parsed.next == boundary.separator
            else {
                return nil
            }
            refs.append(parsed.ref)
            segmentStart = boundary.hasComma ? boundary.separator + 1 : range.upperBound
        }

        return refs
    }

    private static func nullableVariant(of ref: TypeRefID, astArena: ASTArena) -> TypeRefID {
        switch astArena.typeRef(ref) {
        case let .named(path, args, nullable):
            return nullable ? ref : astArena.appendTypeRef(.named(path: path, args: args, nullable: true))
        case let .qualifiedNamed(segments, nullable):
            return nullable ? ref : astArena.appendTypeRef(.qualifiedNamed(segments: segments, nullable: true))
        case let .functionType(contextReceivers, receiver, params, returnType, isSuspend, nullable):
            return nullable ? ref : astArena.appendTypeRef(.functionType(
                contextReceivers: contextReceivers,
                receiver: receiver,
                params: params,
                returnType: returnType,
                isSuspend: isSuspend,
                nullable: true
            ))
        case let .annotated(base, annotations):
            return astArena.appendTypeRef(.annotated(base: nullableVariant(of: base, astArena: astArena), annotations: annotations))
        case .intersection, .none:
            return ref
        }
    }

    private static func findMatchingCloseParen(
        in tokens: TokenBuffer, from openIndex: Int, diagnostics: DiagnosticEngine?
    ) -> Int? {
        guard openIndex < tokens.count,
              let result = LeanParser.scanBalancedDelimiter(
                  in: tokens.array,
                  from: openIndex,
                  open: .symbol(.lParen),
                  close: .symbol(.rParen),
                  diagnostics: diagnostics
              ), case let .matched(closeIndex) = result else {
            return nil
        }
        return closeIndex
    }

    private static func identifier(
        from token: Token,
        interner: StringInterner,
        options: Options
    ) -> InternedString? {
        guard isTypeNameToken(token.kind, options: options) else {
            return nil
        }

        switch token.kind {
        case let .identifier(name), let .backtickedIdentifier(name):
            return name
        case let .keyword(keyword):
            return interner.intern(keyword.rawValue)
        case let .softKeyword(keyword):
            return interner.intern(keyword.rawValue)
        default:
            return nil
        }
    }

    private static func isTypeNameToken(_ kind: TokenKind, options: Options) -> Bool {
        switch kind {
        case .identifier, .backtickedIdentifier:
            true
        case .keyword:
            options.allowKeywordIdentifiers && kind.isLabelName
        case .softKeyword(.out):
            options.allowKeywordIdentifiers && !options.reserveVarianceKeywords && kind.isLabelName
        case .softKeyword:
            options.allowKeywordIdentifiers && kind.isLabelName
        default:
            false
        }
    }

    private static func classifyNamedTypeToken(
        _ token: Token, interner: StringInterner, options: Options
    ) -> UInt64 {
        if identifier(from: token, interner: interner, options: options) != nil {
            return 1
        }
        switch token.kind {
        case .symbol(.dot): return 2
        case .symbol(.lessThan): return 3
        case .symbol(.question): return 4
        default: return 0
        }
    }

    private static func parseNamedTypeOnly(
        _ tokens: TokenBuffer,
        from start: Int,
        interner: StringInterner,
        astArena: ASTArena,
        options: Options,
        diagnostics: DiagnosticEngine?,
        recursionDepth: Int
    ) -> (ref: TypeRefID, next: Int)? {
        if options.allowQualifiedPath,
           let lean = leanParseNamedTypeOnly(
               tokens, from: start, interner: interner, astArena: astArena,
               options: options, diagnostics: diagnostics, recursionDepth: recursionDepth
           )
        {
            return lean
        }
        return parseNamedTypeOnlyFallback(
            tokens, from: start, interner: interner, astArena: astArena,
            options: options, diagnostics: diagnostics, recursionDepth: recursionDepth
        )
    }

    /// Lean-driven implementation: token classes and type-argument widths are
    /// precomputed host-side (the recursive type-argument parse stays in
    /// Swift), while the segment boundary loop, nullable suffix consumption,
    /// and final stop position come from the verified Lean scan.
    private static func leanParseNamedTypeOnly(
        _ tokens: TokenBuffer,
        from start: Int,
        interner: StringInterner,
        astArena: ASTArena,
        options: Options,
        diagnostics: DiagnosticEngine?,
        recursionDepth: Int
    ) -> (ref: TypeRefID, next: Int)? {
        guard recursionDepth <= maxRecursionDepth else {
            reportTypeRecursionDepthExceeded(
                diagnostics: diagnostics,
                range: start < tokens.count ? tokens[start].range : nil
            )
            return nil
        }
        let scanCap = 512
        let windowCount = min(scanCap, tokens.count - start)
        guard windowCount > 0 else { return nil }

        var input: [UInt64] = [UInt64(windowCount)]
        input.reserveCapacity(1 + 2 * windowCount)
        var cachedArgs: [Int: (args: [TypeArgRef], next: Int)] = [:]
        for offset in 0 ..< windowCount {
            let pos = start + offset
            let cls = classifyNamedTypeToken(tokens[pos], interner: interner, options: options)
            var width: UInt64 = 0
            if cls == 3,
               let parsedArgs = parseTypeArgRefsPrefix(
                   tokens, from: pos, interner: interner, astArena: astArena,
                   options: options, diagnostics: nil, recursionDepth: recursionDepth
               )
            {
                width = UInt64(parsedArgs.next - pos)
                cachedArgs[offset] = parsedArgs
            }
            input.append(cls)
            input.append(width)
        }
        guard let outcome = LeanParser.namedTypeScan(input) else { return nil }
        guard outcome.success else {
            return parseNamedTypeOnlyFallback(
                tokens, from: start, interner: interner, astArena: astArena,
                options: options, diagnostics: diagnostics, recursionDepth: recursionDepth
            )
        }
        guard outcome.consumed <= windowCount else { return nil }

        // Replay the scan's decisions to build the real type reference.
        var segments: [NamedTypeSegment] = []
        var cursor = 0
        var stepCount = 0
        let maxSteps = outcome.segments
        while stepCount < maxSteps {
            guard cursor < outcome.consumed,
                  let name = identifier(from: tokens[start + cursor], interner: interner, options: options)
            else {
                return nil
            }
            cursor += 1
            var args: [TypeArgRef] = []
            if cursor < outcome.consumed, cachedArgs[cursor] != nil,
               let reparsed = parseTypeArgRefsPrefix(
                   tokens, from: start + cursor, interner: interner, astArena: astArena,
                   options: options, diagnostics: diagnostics, recursionDepth: recursionDepth
               )
            {
                args = reparsed.args
                cursor = reparsed.next - start
            }
            segments.append(NamedTypeSegment(name: name, args: args))
            stepCount += 1
            if cursor + 1 < outcome.consumed,
               tokens[start + cursor].kind == .symbol(.dot)
            {
                cursor += 1
            } else {
                break
            }
        }
        guard stepCount == outcome.segments, cursor <= outcome.consumed else {
            return nil
        }
        if cursor != outcome.consumed - (outcome.nullable ? 1 : 0) {
            return nil
        }
        let next = start + outcome.consumed
        let typeRef: TypeRef = if segments.dropLast().contains(where: { !$0.args.isEmpty }) {
            .qualifiedNamed(segments: segments, nullable: outcome.nullable)
        } else {
            .named(path: segments.map(\.name), args: segments.last?.args ?? [], nullable: outcome.nullable)
        }
        let ref = astArena.appendTypeRef(typeRef)
        return (ref, next)
    }

    private static func parseNamedTypeOnlyFallback(
        _ tokens: TokenBuffer,
        from start: Int,
        interner: StringInterner,
        astArena: ASTArena,
        options: Options,
        diagnostics: DiagnosticEngine?,
        recursionDepth: Int
    ) -> (ref: TypeRefID, next: Int)? {
        guard start < tokens.count,
              let firstName = identifier(from: tokens[start], interner: interner, options: options)
        else {
            return nil
        }

        guard recursionDepth <= maxRecursionDepth else {
            reportTypeRecursionDepthExceeded(
                diagnostics: diagnostics,
                range: start < tokens.count ? tokens[start].range : nil
            )
            return nil
        }

        var segments: [NamedTypeSegment] = [NamedTypeSegment(name: firstName)]
        var next = start + 1

        if next < tokens.count,
           let parsedArgs = parseTypeArgRefsPrefix(
               tokens, from: next, interner: interner, astArena: astArena, options: options, diagnostics: diagnostics, recursionDepth: recursionDepth
           )
        {
            segments[0] = NamedTypeSegment(name: firstName, args: parsedArgs.args)
            next = parsedArgs.next
        }

        if options.allowQualifiedPath {
            while next + 1 < tokens.count,
                  tokens[next].kind == .symbol(.dot),
                  let name = identifier(from: tokens[next + 1], interner: interner, options: options)
            {
                segments.append(NamedTypeSegment(name: name))
                next += 2

                if next < tokens.count,
                   let parsedArgs = parseTypeArgRefsPrefix(
                       tokens, from: next, interner: interner, astArena: astArena, options: options, diagnostics: diagnostics, recursionDepth: recursionDepth
                   )
                {
                    segments[segments.count - 1] = NamedTypeSegment(name: name, args: parsedArgs.args)
                    next = parsedArgs.next
                }
            }
        }

        var nullable = false
        if next < tokens.count, tokens[next].kind == .symbol(.question) {
            nullable = true
            next += 1
        }
        let typeRef: TypeRef = if segments.dropLast().contains(where: { !$0.args.isEmpty }) {
            .qualifiedNamed(segments: segments, nullable: nullable)
        } else {
            .named(path: segments.map(\.name), args: segments.last?.args ?? [], nullable: nullable)
        }
        let ref = astArena.appendTypeRef(typeRef)
        return (ref, next)
    }

    private static func parseReceiverFunctionTypeRefSuffix(
        _ tokens: TokenBuffer,
        from receiverEnd: Int,
        contextReceivers: [TypeRefID],
        receiver: TypeRefID,
        isSuspend: Bool,
        interner: StringInterner,
        astArena: ASTArena,
        options: Options,
        diagnostics: DiagnosticEngine?,
        recursionDepth: Int
    ) -> (ref: TypeRefID, next: Int)? {
        var delimiter = receiverEnd
        var receiverNullable = false
        if delimiter < tokens.count, tokens[delimiter].kind == .symbol(.question) {
            receiverNullable = true
            delimiter += 1
        }
        guard delimiter < tokens.count else { return nil }
        switch tokens[delimiter].kind {
        case .symbol(.questionDot):
            receiverNullable = true
        case .symbol(.dot):
            break
        default:
            return nil
        }
        let parenStart = delimiter + 1
        guard parenStart < tokens.count,
              tokens[parenStart].kind == .symbol(.lParen)
        else {
            return nil
        }

        guard recursionDepth <= maxRecursionDepth else {
            reportTypeRecursionDepthExceeded(
                diagnostics: diagnostics,
                range: parenStart < tokens.count ? tokens[parenStart].range : nil
            )
            return nil
        }

        guard let closeParen = findMatchingCloseParen(in: tokens, from: parenStart, diagnostics: diagnostics) else {
            return nil
        }

        guard closeParen + 1 < tokens.count,
              tokens[closeParen + 1].kind == .symbol(.arrow)
        else {
            return nil
        }

        guard let params = parseFunctionParamRefs(
            in: tokens,
            range: (parenStart + 1) ..< closeParen,
            interner: interner,
            astArena: astArena,
            options: options,
            diagnostics: diagnostics,
            recursionDepth: recursionDepth
        ) else {
            return nil
        }

        let returnStart = closeParen + 2
        guard let returnRef = parseTypeRefPrefix(
            tokens,
            from: returnStart,
            interner: interner,
            astArena: astArena,
            options: options,
            diagnostics: diagnostics,
            recursionDepth: recursionDepth + 1
        ) else {
            return nil
        }

        let ref = astArena.appendTypeRef(.functionType(
            contextReceivers: contextReceivers,
            receiver: receiverNullable ? nullableVariant(of: receiver, astArena: astArena) : receiver,
            params: params,
            returnType: returnRef.ref,
            isSuspend: isSuspend,
            nullable: false
        ))

        return (ref, returnRef.next)
    }
}
