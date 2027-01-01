
extension TokenKind {
    // The lexer emits one token for adjacent question marks.
    var isNullableReferenceMarker: Bool {
        self == .symbol(.question) || self == .symbol(.questionQuestion)
    }
}

enum TypeRefParserCore {
    struct Options {
        var allowFunctionType: Bool
        var reserveVarianceKeywords: Bool

        static let declaration = Options(allowFunctionType: true, reserveVarianceKeywords: true)
        static let expressionInline = Options(allowFunctionType: false, reserveVarianceKeywords: false)
    }

    struct TypeRefParseResult {
        let ref: TypeRefID
        let consumed: Int
    }

    private final class ParseInput {
        let slice: ArraySlice<Token>
        let interner: StringInterner
        let astArena: ASTArena
        let options: Options
        lazy var array = Array(slice)

        var count: Int { slice.count }

        init(_ slice: ArraySlice<Token>, interner: StringInterner, astArena: ASTArena, options: Options) {
            self.slice = slice
            self.interner = interner
            self.astArena = astArena
            self.options = options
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

    // A leading :: can extend an expression such as "val f = List<Int>?"
    // but starts a new statement after "val f: List<Int>?" or "x as T?".
    static func endsWithNullableReceiver<Tokens: BidirectionalCollection>(
        _ tokens: Tokens
    ) -> Bool where Tokens.Element == Token {
        guard tokens.last?.kind.isNullableReferenceMarker == true else { return false }
        var reversed = tokens.reversed().makeIterator()
        var current = reversed.next()
        while let marker = current, marker.kind.isNullableReferenceMarker {
            guard !marker.leadingTrivia.contains(.newline) else { return false }
            current = reversed.next()
        }
        while true {
            if current?.kind == .symbol(.greaterThan) {
                var depth = 1
                while depth > 0 {
                    guard let token = reversed.next() else { return false }
                    if token.kind == .symbol(.greaterThan) { depth += 1 }
                    if token.kind == .symbol(.lessThan) { depth -= 1 }
                }
                current = reversed.next()
            }
            guard let name = current, isTypeLikeNameToken(name.kind) else { return false }
            current = reversed.next()
            if current?.kind != .symbol(.dot) { break }
            current = reversed.next()
        }
        switch current?.kind {
        case .symbol(.colon), .keyword(.as), .keyword(.is): return false
        case .symbol(.question): return reversed.next()?.kind != .keyword(.as)
        default: return true
        }
    }

    // Kotlin permits repeated nullable markers on a reference receiver.
    // No newline is allowed before a marker. The :: itself can start a line.
    static func nullableReferenceSeparator(in suffix: ArraySlice<Token>) -> Int? {
        var end = suffix.startIndex
        while end < suffix.endIndex, suffix[end].kind.isNullableReferenceMarker {
            guard !suffix[end].leadingTrivia.contains(.newline) else { return nil }
            end += 1
        }
        guard end > suffix.startIndex, end < suffix.endIndex, suffix[end].kind == .symbol(.doubleColon)
        else { return nil }
        return end
    }

    static func parseCallableReceiverPrefix(
        _ tokens: ArraySlice<Token>, interner: StringInterner, astArena: ASTArena, recursionDepth: Int
    ) -> TypeRefParseResult? {
        guard let parsed = parseTypeRefPrefix(
            tokens, interner: interner, astArena: astArena, options: .declaration, recursionDepth: recursionDepth
        ) else { return nil }
        let next = tokens.startIndex + parsed.consumed
        guard parsed.consumed > 0, next < tokens.endIndex else { return nil }
        let consumedMarker = tokens[next - 1].kind == .symbol(.question)
        if !consumedMarker, tokens[next].kind == .symbol(.doubleColon) { return parsed }
        let start = consumedMarker ? next - 1 : next
        guard let end = nullableReferenceSeparator(in: tokens[start...]) else { return nil }
        let ref = consumedMarker ? parsed.ref : rewriteTypeRef(parsed.ref, astArena: astArena, diagnostics: nil)
        guard let ref else { return nil }
        return TypeRefParseResult(ref: ref, consumed: end - tokens.startIndex)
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
        let input = ParseInput(tokens, interner: interner, astArena: astArena, options: options)
        guard let parsed = parseTypeRefPrefix(
            input, from: 0, diagnostics: diagnostics, recursionDepth: recursionDepth
        ) else {
            return nil
        }
        return TypeRefParseResult(ref: parsed.ref, consumed: parsed.next)
    }

    private static func parseTypeRefPrefix(
        _ input: ParseInput,
        from start: Int,
        diagnostics: DiagnosticEngine?,
        recursionDepth: Int
    ) -> (ref: TypeRefID, next: Int)? {
        guard recursionDepth <= maxRecursionDepth else {
            reportTypeRecursionDepthExceeded(
                diagnostics: diagnostics,
                range: start < input.count ? input[start].range : nil
            )
            return nil
        }

        guard let first = parseSingleTypeRefPrefix(
            input, from: start, diagnostics: diagnostics, recursionDepth: recursionDepth
        ) else {
            return nil
        }

        var next = first.next
        var parts: [TypeRefID] = [first.ref]

        while next < input.count, input[next].kind == .symbol(.amp) {
            let saved = next
            next += 1
            guard let part = parseSingleTypeRefPrefix(
                input, from: next, diagnostics: diagnostics, recursionDepth: recursionDepth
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

        let intersection = input.astArena.appendTypeRef(.intersection(parts: parts))
        return (intersection, next)
    }

    private static func parseSingleTypeRefPrefix(
        _ input: ParseInput,
        from start: Int,
        diagnostics: DiagnosticEngine?,
        recursionDepth: Int
    ) -> (ref: TypeRefID, next: Int)? {
        guard start < input.count else {
            return nil
        }

        guard recursionDepth <= maxRecursionDepth else {
            reportTypeRecursionDepthExceeded(
                diagnostics: diagnostics,
                range: start < input.count ? input[start].range : nil
            )
            return nil
        }

        if input[start].kind == .symbol(.at) {
            var annotations: [AnnotationNode] = []
            var next = start
            while let parsedAnnotation = AnnotationParsingSupport.parseAnnotation(
                from: input.array,
                start: next,
                interner: input.interner,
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
                      input, from: next, diagnostics: diagnostics, recursionDepth: recursionDepth + 1
                  )
            else {
                return nil
            }
            let annotated = input.astArena.appendTypeRef(.annotated(base: base.ref, annotations: annotations))
            return (annotated, base.next)
        }

        if input.options.allowFunctionType,
           let functionType = parseFunctionTypeRefPrefix(
               input, from: start, diagnostics: diagnostics, recursionDepth: recursionDepth
           )
        {
            return functionType
        }

        if input[start].kind == .symbol(.lParen) {
            guard let header = LeanParser.functionTypeParenHeader(
                in: input.array,
                from: start,
                diagnostics: diagnostics
            ), case let .grouped(closeParen) = header,
                let inner = parseTypeRefPrefix(
                    input, from: start + 1, diagnostics: diagnostics, recursionDepth: recursionDepth + 1
                ),
                inner.next == closeParen
            else {
                return nil
            }

            var next = closeParen + 1
            var ref = inner.ref
            if next < input.count, input[next].kind == .symbol(.question) {
                next += 1
                guard let rewritten = rewriteTypeRef(ref, astArena: input.astArena, diagnostics: diagnostics) else {
                    return nil
                }
                ref = rewritten
            }
            if next < input.count, input[next].kind == .symbol(.arrow) {
                // `(T) -> U` reaching here means the caller disallowed function
                // types; returning just `T` would leave `-> U` dangling.
                return nil
            }
            return (ref, next)
        }

        guard let firstName = identifier(from: input[start], in: input) else {
            return nil
        }

        var segments: [NamedTypeSegment] = [NamedTypeSegment(name: firstName)]
        var next = start + 1

        if next < input.count,
           let parsedArgs = parseTypeArgRefsPrefix(
               input, from: next, diagnostics: diagnostics, recursionDepth: recursionDepth
           )
        {
            segments[0] = NamedTypeSegment(name: firstName, args: parsedArgs.args)
            next = parsedArgs.next
        }

        while next + 1 < input.count,
              input[next].kind == .symbol(.dot),
              let name = identifier(from: input[next + 1], in: input)
        {
            segments.append(NamedTypeSegment(name: name))
            next += 2

            if next < input.count,
               let parsedArgs = parseTypeArgRefsPrefix(
                   input, from: next, diagnostics: diagnostics, recursionDepth: recursionDepth
               )
            {
                segments[segments.count - 1] = NamedTypeSegment(name: name, args: parsedArgs.args)
                next = parsedArgs.next
            }
        }

        let receiverRef = input.astArena.appendTypeRef(nominalTypeRef(segments, nullable: false))
        if input.options.allowFunctionType {
            if let receiverFnType = parseReceiverFunctionTypeRefSuffix(
                input,
                from: next,
                contextReceivers: [],
                receiver: receiverRef,
                isSuspend: false,
                diagnostics: diagnostics,
                recursionDepth: recursionDepth
            ) {
                return receiverFnType
            }
        }

        if next < input.count, input[next].kind == .symbol(.question) {
            guard let rewritten = rewriteTypeRef(receiverRef, astArena: input.astArena, diagnostics: diagnostics) else {
                return nil
            }
            return (rewritten, next + 1)
        }
        return (receiverRef, next)
    }

    private static func nominalTypeRef(_ segments: [NamedTypeSegment], nullable: Bool) -> TypeRef {
        if segments.dropLast().contains(where: { !$0.args.isEmpty }) {
            return .qualifiedNamed(segments: segments, nullable: nullable)
        }
        return .named(path: segments.map(\.name), args: segments.last?.args ?? [], nullable: nullable)
    }

    private static func parseTypeArgRefsPrefix(
        _ input: ParseInput,
        from start: Int,
        diagnostics: DiagnosticEngine?,
        recursionDepth: Int
    ) -> (args: [TypeArgRef], next: Int)? {
        guard start < input.count,
              let opening = typeRefArgumentAction(
                  in: input, at: start, phase: .opening, diagnostics: diagnostics
              ),
              opening == .opened
        else { return nil }

        var args: [TypeArgRef] = []
        var next = start + 1
        var phase = LeanParser.TypeRefArgumentPhase.firstArgument

        while true {
            guard let action = typeRefArgumentAction(
                in: input, at: next, phase: phase, diagnostics: diagnostics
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
                let typeStart = action == .invariant ? next : next + 1
                guard let inner = parseTypeRefPrefix(
                    input, from: typeStart, diagnostics: diagnostics, recursionDepth: recursionDepth + 1
                ), inner.next > typeStart, inner.next <= input.count else {
                    return nil
                }
                switch action {
                case .inProjection: args.append(.in(inner.ref))
                case .outProjection: args.append(.out(inner.ref))
                default: args.append(.invariant(inner.ref))
                }
                next = inner.next
                phase = .afterArgument
            }
        }
    }

    private static func typeRefArgumentAction(
        in input: ParseInput,
        at index: Int,
        phase: LeanParser.TypeRefArgumentPhase,
        diagnostics: DiagnosticEngine?
    ) -> LeanParser.TypeRefArgumentAction? {
        let token = index >= 0 && index < input.count ? input[index] : nil
        return LeanParser.typeRefArgumentAction(
            for: token?.kind ?? .eof,
            phase: phase,
            diagnostics: diagnostics,
            range: token?.rangeIfAvailable
        )
    }

    private static func parseFunctionTypeRefPrefix(
        _ input: ParseInput,
        from start: Int,
        diagnostics: DiagnosticEngine?,
        recursionDepth: Int
    ) -> (ref: TypeRefID, next: Int)? {
        guard let prefix = LeanParser.functionTypePrefix(
            in: input.array,
            from: start,
            diagnostics: diagnostics
        ) else {
            return nil
        }

        let contextReceivers: [TypeRefID]
        if let parameterRange = prefix.contextParameterRange {
            guard parameterRange.lowerBound >= 2 else {
                return nil
            }
            let contextStart = parameterRange.lowerBound - 2
            guard let parsedContext = parseContextFunctionTypeParams(
                input, from: contextStart, diagnostics: diagnostics, recursionDepth: recursionDepth
            ), parsedContext.next == parameterRange.upperBound + 1 else {
                return nil
            }
            contextReceivers = parsedContext.refs
        } else {
            contextReceivers = []
        }

        switch prefix.kind {
        case .none:
            return nil
        case .annotation:
            // into the parsed type. Re-dispatch only when the result is a
            // function type so `suspend @A Int` stays an error, as in kotlinc.
            guard let parsed = parseSingleTypeRefPrefix(
                input, from: prefix.bodyStart, diagnostics: diagnostics, recursionDepth: recursionDepth + 1
            ), let wrapped = rewriteTypeRef(
                parsed.ref,
                astArena: input.astArena,
                diagnostics: diagnostics,
                group: TypeRefGroup(contextReceivers: contextReceivers, isSuspend: true, nullable: false)
            ), unwrapsToFunctionType(wrapped, astArena: input.astArena) else {
                return nil
            }
            return (wrapped, parsed.next)
        case .receiver:
            guard let receiverParse = parseNamedTypeOnly(
                input, from: prefix.bodyStart, diagnostics: diagnostics, recursionDepth: recursionDepth
            ), let receiverFunctionType = parseReceiverFunctionTypeRefSuffix(
                input,
                from: receiverParse.next,
                contextReceivers: contextReceivers,
                receiver: receiverParse.ref,
                isSuspend: prefix.isSuspend,
                diagnostics: diagnostics,
                recursionDepth: recursionDepth
            ) else {
                return nil
            }
            return receiverFunctionType
        case .parenthesized:
            guard let header = LeanParser.functionTypeParenHeader(
                in: input.array,
                from: prefix.bodyStart,
                diagnostics: diagnostics
            ) else {
                return nil
            }

            switch header {
            case let .function(closeParen):
                guard let params = parseFunctionParamRefs(
                    in: input,
                    range: (prefix.bodyStart + 1) ..< closeParen,
                    diagnostics: diagnostics,
                    recursionDepth: recursionDepth
                ), let returnRef = parseTypeRefPrefix(
                    input, from: closeParen + 2, diagnostics: diagnostics, recursionDepth: recursionDepth + 1
                ) else {
                    return nil
                }

                let ref = input.astArena.appendTypeRef(.functionType(
                    contextReceivers: contextReceivers,
                    receiver: nil,
                    params: params,
                    returnType: returnRef.ref,
                    isSuspend: prefix.isSuspend,
                    nullable: false
                ))
                return (ref, returnRef.next)

            case let .grouped(closeParen):
                guard let inner = parseTypeRefPrefix(
                    input,
                    from: prefix.bodyStart + 1,
                    diagnostics: diagnostics,
                    recursionDepth: recursionDepth + 1
                ), inner.next == closeParen,
                    let end = LeanParser.functionTypeNullableSuffixEnd(
                        in: input.array,
                        from: closeParen + 1,
                        diagnostics: diagnostics
                    )
                else {
                    return nil
                }
                let nullable = end > closeParen + 1
                guard let receiver = nullable
                    ? rewriteTypeRef(inner.ref, astArena: input.astArena, diagnostics: diagnostics)
                    : inner.ref
                else {
                    return nil
                }
                if let receiverFnType = parseReceiverFunctionTypeRefSuffix(
                    input,
                    from: end,
                    contextReceivers: contextReceivers,
                    receiver: receiver,
                    isSuspend: prefix.isSuspend,
                    diagnostics: diagnostics,
                    recursionDepth: recursionDepth
                ) {
                    return receiverFnType
                }
                guard let grouped = rewriteTypeRef(
                    inner.ref,
                    astArena: input.astArena,
                    diagnostics: diagnostics,
                    group: TypeRefGroup(
                        contextReceivers: contextReceivers,
                        isSuspend: prefix.isSuspend,
                        nullable: nullable
                    )
                ) else {
                    return nil
                }
                return (grouped, end)

            case .notOpen, .unterminated:
                return nil
            }
        }
    }

    private struct TypeRefGroup {
        let contextReceivers: [TypeRefID]
        let isSuspend: Bool
        let nullable: Bool
    }

    private enum TypeRefLeafKind: UInt8 {
        case missing, nullableType, intersection
    }

    private enum TypeRefRewriteAction: UInt8 {
        case reject, reuseRoot, reuseLeaf, replaceLeaf
    }

    private static func rewriteTypeRef(
        _ refID: TypeRefID,
        astArena: ASTArena,
        diagnostics: DiagnosticEngine?,
        group: TypeRefGroup? = nil
    ) -> TypeRefID? {
        var leafID = refID
        var leaf = astArena.typeRef(leafID)
        var annotationLayers: [[AnnotationNode]] = []
        while case let .annotated(base, annotations) = leaf {
            annotationLayers.append(annotations)
            leafID = base
            leaf = astArena.typeRef(base)
        }

        let shape: (kind: TypeRefLeafKind, nullable: Bool, isSuspend: Bool) = switch leaf {
        case let .named(_, _, nullable), let .qualifiedNamed(_, nullable):
            (.nullableType, nullable, false)
        case let .functionType(_, _, _, _, isSuspend, nullable):
            (.nullableType, nullable, isSuspend)
        case .intersection:
            (.intersection, false, false)
        case .none:
            (.missing, false, false)
        case .annotated:
            preconditionFailure("Expected a type reference without annotation wrappers")
        }

        guard let depth = UInt8(exactly: annotationLayers.count),
              let plan = LeanParser.runScan(NullableTypeRefInput(
                  leafKind: shape.kind.rawValue,
                  annotationDepth: depth,
                  grouped: group != nil,
                  nullable: group?.nullable ?? true,
                  isSuspend: group?.isSuspend ?? false,
                  hasContextReceivers: group.map { !$0.contextReceivers.isEmpty } ?? false,
                  innerNullable: shape.nullable,
                  innerSuspend: shape.isSuspend
              ), capacityBoost: annotationLayers.count),
              let action = TypeRefRewriteAction(rawValue: plan.action),
              plan.annotations.allSatisfy({ $0 < UInt64(depth) })
        else {
            LeanParser.reportUnavailable(diagnostics, at: nil)
            return nil
        }

        switch action {
        case .reject:
            return nil
        case .reuseRoot:
            return refID
        case .reuseLeaf:
            break
        case .replaceLeaf:
            let replacement: TypeRef
            switch leaf {
            case let .named(path, args, _):
                replacement = .named(path: path, args: args, nullable: plan.nullable)
            case let .qualifiedNamed(segments, _):
                replacement = .qualifiedNamed(segments: segments, nullable: plan.nullable)
            case let .functionType(contextReceivers, receiver, params, returnType, _, _):
                replacement = .functionType(
                    contextReceivers: (group?.contextReceivers ?? []) + contextReceivers,
                    receiver: receiver,
                    params: params,
                    returnType: returnType,
                    isSuspend: plan.isSuspend,
                    nullable: plan.nullable
                )
            case .none, .annotated, .intersection:
                LeanParser.reportUnavailable(diagnostics, at: nil)
                return nil
            }
            leafID = astArena.appendTypeRef(replacement)
        }

        for index in plan.annotations {
            leafID = astArena.appendTypeRef(.annotated(base: leafID, annotations: annotationLayers[Int(index)]))
        }
        return leafID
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
        case .symbol(.lessThan): return 11
        case .symbol(.greaterThan): return 12
        default: return 0
        }
    }

    /// Lean-driven scan: the comma boundaries and close position come from
    /// the verified scan; each segment is validated by parsing it as a type
    /// reference exactly covering the segment, as in the original.
    private static func parseContextFunctionTypeParams(
        _ input: ParseInput,
        from start: Int,
        diagnostics: DiagnosticEngine?,
        recursionDepth: Int
    ) -> (refs: [TypeRefID], next: Int)? {
        guard start < input.count,
              case .softKeyword(.context) = input[start].kind,
              start + 1 < input.count,
              input[start + 1].kind == .symbol(.lParen)
        else {
            return nil
        }

        let count = input.count - start
        var words: [UInt64] = []
        words.reserveCapacity(count)
        for index in start ..< input.count {
            words.append(classifyContextParamToken(input[index].kind))
        }
        let scanOutcome = requireLeanResult(LeanParser.contextParamsScan(tokens: words))
        guard let outcome = scanOutcome else { return nil }
        var refs: [TypeRefID] = []
        var segStart = 2
        // A final comma is an actual boundary, but the empty final segment
        // after it is not another context type.
        let boundaries = outcome.commas.last == outcome.closeIndex - 1
            ? outcome.commas : outcome.commas + [outcome.closeIndex]
        for boundary in boundaries {
            let absStart = start + segStart
            let absEnd = start + boundary
            guard absStart < absEnd,
                  let parsed = parseTypeRefPrefix(
                      input, from: absStart, diagnostics: diagnostics, recursionDepth: recursionDepth + 1
                  ),
                  parsed.next == absEnd
            else {
                return nil
            }
            refs.append(parsed.ref)
            segStart = boundary + 1
        }
        guard !refs.isEmpty else { return nil }
        return (refs, start + outcome.closeIndex + 1)
    }

    private static func parseFunctionParamRefs(
        in input: ParseInput,
        range: Range<Int>,
        diagnostics: DiagnosticEngine?,
        recursionDepth: Int
    ) -> [TypeRefID]? {
        guard !range.isEmpty else {
            return []
        }

        var refs: [TypeRefID] = []
        var segmentStart = range.lowerBound
        while segmentStart < range.upperBound {
            guard let boundary = LeanParser.nextFunctionParameterBoundary(
                in: input.array,
                from: segmentStart,
                to: range.upperBound
            ),
                  boundary.typeStart < boundary.separator,
                  let parsed = parseTypeRefPrefix(
                      input,
                      from: boundary.typeStart,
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

    private static func identifier(from token: Token, in input: ParseInput) -> InternedString? {
        guard isTypeNameToken(token.kind, options: input.options) else {
            return nil
        }

        switch token.kind {
        case let .identifier(name), let .backtickedIdentifier(name):
            return name
        case let .keyword(keyword):
            return input.interner.intern(keyword.rawValue)
        case let .softKeyword(keyword):
            return input.interner.intern(keyword.rawValue)
        default:
            return nil
        }
    }

    private static func isTypeNameToken(_ kind: TokenKind, options: Options) -> Bool {
        kind.isLabelName && !(options.reserveVarianceKeywords && kind == .softKeyword(.out))
    }

    private static func classifyNamedTypeToken(_ token: Token, in input: ParseInput) -> UInt64 {
        if identifier(from: token, in: input) != nil {
            return 1
        }
        switch token.kind {
        case .symbol(.dot): return 2
        case .symbol(.lessThan): return 3
        case .symbol(.question): return 4
        default: return 0
        }
    }

    /// Lean-driven implementation: token classes and type-argument widths are
    /// precomputed host-side (the recursive type-argument parse stays in
    /// Swift), while the segment boundary loop, nullable suffix consumption,
    /// and final stop position come from the verified Lean scan.
    private static func parseNamedTypeOnly(
        _ input: ParseInput,
        from start: Int,
        diagnostics: DiagnosticEngine?,
        recursionDepth: Int
    ) -> (ref: TypeRefID, next: Int)? {
        let windowCount = input.count - start
        guard windowCount > 0 else { return nil }

        var pairs: [UInt64] = []
        pairs.reserveCapacity(2 * windowCount)
        var cachedArgs: [Int: (args: [TypeArgRef], next: Int)] = [:]
        for offset in 0 ..< windowCount {
            let pos = start + offset
            let cls = classifyNamedTypeToken(input[pos], in: input)
            var width: UInt64 = 0
            if cls == 3,
               let parsedArgs = parseTypeArgRefsPrefix(
                   input, from: pos, diagnostics: nil, recursionDepth: recursionDepth
               )
            {
                width = UInt64(parsedArgs.next - pos)
                cachedArgs[offset] = parsedArgs
            }
            pairs.append(cls)
            pairs.append(width)
        }
        guard let outcome = LeanParser.namedTypeScan(pairs: pairs) else {
            LeanParser.reportUnavailable(diagnostics, at: input[start].range)
            return nil
        }
        guard outcome.success else { return nil }
        guard outcome.consumed <= windowCount else {
            LeanParser.reportUnavailable(diagnostics, at: input[start].range)
            return nil
        }

        // Replay the scan's decisions to build the real type reference.
        var segments: [NamedTypeSegment] = []
        var cursor = 0
        while segments.count < outcome.segments {
            guard cursor < outcome.consumed,
                  let name = identifier(from: input[start + cursor], in: input)
            else {
                return nil
            }
            cursor += 1
            var args: [TypeArgRef] = []
            if cursor < outcome.consumed, cachedArgs[cursor] != nil,
               let reparsed = parseTypeArgRefsPrefix(
                   input, from: start + cursor, diagnostics: diagnostics, recursionDepth: recursionDepth
               )
            {
                args = reparsed.args
                cursor = reparsed.next - start
            }
            segments.append(NamedTypeSegment(name: name, args: args))
            if cursor + 1 < outcome.consumed,
               input[start + cursor].kind == .symbol(.dot)
            {
                cursor += 1
            } else {
                break
            }
        }
        guard segments.count == outcome.segments,
              cursor == outcome.consumed - (outcome.nullable ? 1 : 0)
        else {
            return nil
        }
        let next = start + outcome.consumed
        let ref = input.astArena.appendTypeRef(nominalTypeRef(segments, nullable: outcome.nullable))
        return (ref, next)
    }

    private static func parseReceiverFunctionTypeRefSuffix(
        _ input: ParseInput,
        from receiverEnd: Int,
        contextReceivers: [TypeRefID],
        receiver: TypeRefID,
        isSuspend: Bool,
        diagnostics: DiagnosticEngine?,
        recursionDepth: Int
    ) -> (ref: TypeRefID, next: Int)? {
        guard let delimiter = LeanParser.receiverFunctionTypeDelimiter(
            in: input.array,
            from: receiverEnd,
            diagnostics: diagnostics
        ), let header = LeanParser.functionTypeParenHeader(
            in: input.array,
            from: delimiter.parenStart,
            diagnostics: diagnostics
        ), case let .function(closeParen) = header else {
            return nil
        }
        let parenStart = delimiter.parenStart

        guard let params = parseFunctionParamRefs(
            in: input,
            range: (parenStart + 1) ..< closeParen,
            diagnostics: diagnostics,
            recursionDepth: recursionDepth
        ) else {
            return nil
        }

        let returnStart = closeParen + 2
        guard let returnRef = parseTypeRefPrefix(
            input, from: returnStart, diagnostics: diagnostics, recursionDepth: recursionDepth + 1
        ) else {
            return nil
        }

        guard let rewrittenReceiver = delimiter.nullable
            ? rewriteTypeRef(receiver, astArena: input.astArena, diagnostics: diagnostics)
            : receiver
        else {
            return nil
        }
        let ref = input.astArena.appendTypeRef(.functionType(
            contextReceivers: contextReceivers,
            receiver: rewrittenReceiver,
            params: params,
            returnType: returnRef.ref,
            isSuspend: isSuspend,
            nullable: false
        ))

        return (ref, returnRef.next)
    }
}
