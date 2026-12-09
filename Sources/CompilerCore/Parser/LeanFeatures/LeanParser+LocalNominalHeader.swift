extension LeanParser {
    private typealias ScanLocalNominalHeader = @convention(c) (
        UnsafeMutableRawPointer, ReadToken, Int, Int
    ) -> UInt64

    private static let scanLocalNominalHeaderEntry = featureSymbol(
        "kswiftk_lean_parser_local_nominal_header", as: ScanLocalNominalHeader.self
    )

    struct LocalNominalHeader: Equatable {
        let index: Int
        let hasName: Bool
    }

    private struct LocalNominalHeaderInput {
        let tokens: [Token]
        let interner: StringInterner
    }

    private static let readLocalNominalHeaderToken: ReadToken = { state, index in
        let input = state.assumingMemoryBound(to: LocalNominalHeaderInput.self).pointee
        let token = input.tokens[index]
        let code: TokenCode = switch token.kind {
        case .keyword(.class): .classKeyword
        case .keyword(.enum): .enumKeyword
        case .keyword(.typealias): .typeAliasKeyword
        case .eof: .other
        default: tokenCode(token.kind)
        }
        var word = code.rawValue
        if let text = AnnotationParsingSupport.tokenText(token, interner: input.interner) {
            word |= 512
            if SoftKeyword.useSiteTargetNames.contains(text) { word |= 1024 }
        }
        if token.kind.isLabelName { word |= 2048 }
        if TypeRefParserCore.isDeclarationNameToken(token.kind) { word |= 4096 }
        return word
    }

    static func scanLocalNominalHeader(
        _ tokens: [Token], from start: Int = 0, interner: StringInterner
    ) -> LocalNominalHeader? {
        guard tokens.indices.contains(start) else { return nil }
        let scan = requireLeanResult(scanLocalNominalHeaderEntry)
        var input = LocalNominalHeaderInput(tokens: tokens, interner: interner)
        let result = withUnsafeMutablePointer(to: &input) { state in
            scan(UnsafeMutableRawPointer(state), readLocalNominalHeaderToken, tokens.count, start)
        }
        guard result != 0 else { return nil }
        let index = Int((result - 1) / 2)
        precondition((start ..< tokens.count).contains(index), "Invalid Lean local nominal header index")
        return LocalNominalHeader(index: index, hasName: result.isMultiple(of: 2))
    }
}
