import Foundation

extension LeanParser {
    /// Operation codes this feature passes to the shared `lookahead` entry point.
    private enum TypeParameterOperation: UInt8 {
        case typeParameterUpperBound = 47
    }

    private typealias ProcessTypeParameterEvent = @convention(c) (
        UnsafeMutableRawPointer, Int, Int, Int, Int, Int
    ) -> UInt64
    private typealias ScanTypeParameterDeclarations = @convention(c) (
        UnsafeMutableRawPointer, ReadToken, ProcessTypeParameterEvent, Int, Int
    ) -> UInt64

    private static let scanTypeParameterDeclarationsEntry = featureSymbol(
        "kswiftk_lean_parser_scan_type_parameter_declarations", as: ScanTypeParameterDeclarations.self
    )

    /// Token code the Lean type parameter scan expects for a `reified` modifier.
    private static let reifiedKeywordTokenCode: UInt32 = 91

    private final class TypeParameterParsingState {
        let tokens: [Token]
        let interner: StringInterner
        let astArena: ASTArena?
        let phase: BuildASTPhase
        var pendingAnnotations: [AnnotationNode] = []
        var typeParameters: [TypeParamDecl] = []

        init(
            tokens: [Token], interner: StringInterner, astArena: ASTArena?, diagnostics: DiagnosticEngine?
        ) {
            self.tokens = tokens
            self.interner = interner
            self.astArena = astArena
            self.phase = BuildASTPhase(diagnostics: diagnostics)
        }
    }

    private static let readTypeParameterToken: ReadToken = { state, index in
        let parser = Unmanaged<TypeParameterParsingState>.fromOpaque(state).takeUnretainedValue()
        guard parser.tokens.indices.contains(index) else { return TokenCode.eof.rawValue }
        let token = parser.tokens[index]
        var code: UInt32
        if token.kind == .keyword(.reified) {
            code = reifiedKeywordTokenCode
        } else if token.kind == .symbol(.at),
                  AnnotationParsingSupport.parseAnnotation(
                      from: parser.tokens,
                      start: index,
                      interner: parser.interner,
                      allowUseSiteTarget: false
                  ) == nil
        {
            code = TokenCode.other.rawValue
        } else {
            code = tokenCode(token.kind).rawValue
        }
        if token.kind.isLabelName { code |= 512 }
        if isAnnotationUseSiteTarget(token, interner: parser.interner) { code |= 1024 }
        if TypeRefParserCore.isTypeLikeNameToken(token.kind) { code |= UInt32(1) << 31 }
        return code
    }

    private static let processTypeParameterEvent: ProcessTypeParameterEvent = {
        state, action, index, boundStart, boundEnd, metadata in
        let parser = Unmanaged<TypeParameterParsingState>.fromOpaque(state).takeUnretainedValue()
        switch action {
        case 0:
            guard parser.tokens.indices.contains(index),
                  boundStart > index, boundStart <= parser.tokens.count,
                  let parsed = AnnotationParsingSupport.parseAnnotation(
                      from: parser.tokens,
                      start: index,
                      interner: parser.interner,
                      allowUseSiteTarget: false
                  ),
                  parsed.nextIndex == boundStart
            else { return 0 }
            parser.pendingAnnotations.append(parsed.annotation)
            return 1
        case 1:
            guard parser.tokens.indices.contains(index) else { return 0 }
            let token = parser.tokens[index]
            guard let name = parser.phase.internedIdentifier(from: token, interner: parser.interner) else {
                return 1
            }

            let variance: TypeVariance
            switch metadata & 3 {
            case 0: variance = .invariant
            case 1: variance = .in
            case 2: variance = .out
            default: return 0
            }
            let hasBound = metadata & 8 != 0
            var upperBounds: [TypeRefID] = []
            if hasBound {
                let colonIndex = index + 1
                guard parser.tokens.indices.contains(colonIndex),
                      parser.tokens[colonIndex].kind == .symbol(.colon),
                      boundStart == colonIndex + 1,
                      boundEnd >= boundStart,
                      boundEnd <= parser.tokens.count
                else { return 0 }
                if let astArena = parser.astArena {
                    let boundTokens = Array(parser.tokens[boundStart ..< boundEnd])
                    if let bound = parser.phase.parseTypeRef(
                        from: boundTokens, interner: parser.interner, astArena: astArena
                    ) {
                        upperBounds.append(bound)
                    } else {
                        let following = boundEnd < parser.tokens.count ? parser.tokens[boundEnd] : nil
                        parser.phase.diagnostics?.error(
                            "KSWIFTK-PARSE-0020",
                            "Expected type after ':'.",
                            range: following?.range ?? parser.tokens[colonIndex].range
                        )
                    }
                }
            }

            parser.typeParameters.append(TypeParamDecl(
                name: name,
                variance: variance,
                isReified: metadata & 4 != 0,
                upperBounds: upperBounds,
                annotations: parser.pendingAnnotations
            ))
            parser.pendingAnnotations = []
            return 1
        default:
            return 0
        }
    }

    static func inlineTypeParameterUpperBoundEnd(
        in tokens: [Token], from colonIndex: Int, diagnostics: DiagnosticEngine?
    ) -> Int? {
        guard let endIndex = tokenArrayLookahead(
            tokens, from: colonIndex, operationCode: TypeParameterOperation.typeParameterUpperBound.rawValue,
            diagnostics: diagnostics
        ), endIndex > 0 else { return nil }
        return endIndex
    }

    static func parseTypeParameterDeclarations(
        _ tokens: [Token], interner: StringInterner, astArena: ASTArena?, diagnostics: DiagnosticEngine?
    ) -> [TypeParamDecl]? {
        let failureRange = tokens.first?.rangeIfAvailable
        guard let scanTypeParameterDeclarations = scanTypeParameterDeclarationsEntry else {
            reportUnavailable(diagnostics, at: failureRange)
            return nil
        }
        let state = TypeParameterParsingState(
            tokens: tokens, interner: interner, astArena: astArena, diagnostics: diagnostics
        )
        let result = withExtendedLifetime(state) {
            tokens.withUnsafeBufferPointer { buffer in
                withUnsafePointer(to: buffer) { pointer in
                    scanTypeParameterDeclarations(
                        Unmanaged.passUnretained(state).toOpaque(), readTypeParameterToken,
                        processTypeParameterEvent, buffer.count, 0
                    )
                }
            }
        }
        guard result != UInt64.max,
              let finalIndex = Int(exactly: result), finalIndex == tokens.count
        else {
            reportUnavailable(diagnostics, at: failureRange)
            return nil
        }
        return state.typeParameters
    }

    private static func isAnnotationUseSiteTarget(_ token: Token, interner: StringInterner) -> Bool {
        switch token.kind {
        case let .softKeyword(soft):
            SoftKeyword.useSiteTargets.contains(soft)
        case let .identifier(name), let .backtickedIdentifier(name):
            SoftKeyword.useSiteTargetNames.contains(interner.resolve(name))
        case let .keyword(keyword):
            SoftKeyword.useSiteTargetNames.contains(keyword.rawValue)
        default:
            false
        }
    }
}
