extension LeanParser {
    struct ASTDeclarationModifierPrefixScan: Equatable {
        let stopIndex: Int
        let modifierIndices: [Int]
        let repeatedIndices: [Int]
        let targetIndex: Int?
    }

    private enum PrefixTokenClass: UInt64 {
        case other = 0
        case openAngle = 1
        case closeAngle = 2
        case openParen = 3
        case closeParen = 4
        case openBracket = 5
        case closeBracket = 6
        case openBrace = 7
        case closeBrace = 8
        case templateStart = 9
        case templateEnd = 10
        case dot = 11
        case funKeyword = 12
        case classKeyword = 13
        case objectKeyword = 14
        case interfaceKeyword = 15
        case valKeyword = 16
        case varKeyword = 17
        case typealiasKeyword = 18
    }

    // Word layout: token class in bits 0...7, hard-keyword identity in bits
    // 8...15, and the declaration-modifier bit at bit 16. Soft keywords have
    // no hard-keyword identity, matching the legacy scan's `.keyword` checks.
    private static func astDeclarationModifierPrefixWord(for token: Token) -> UInt64 {
        let tokenClass: PrefixTokenClass = switch token.kind {
        case .symbol(.lessThan): .openAngle
        case .symbol(.greaterThan): .closeAngle
        case .symbol(.lParen): .openParen
        case .symbol(.rParen): .closeParen
        case .symbol(.lBracket): .openBracket
        case .symbol(.rBracket): .closeBracket
        case .symbol(.lBrace): .openBrace
        case .symbol(.rBrace): .closeBrace
        case .templateExprStart: .templateStart
        case .templateExprEnd: .templateEnd
        case .symbol(.dot): .dot
        case .keyword(.fun): .funKeyword
        case .keyword(.class): .classKeyword
        case .keyword(.object): .objectKeyword
        case .keyword(.interface): .interfaceKeyword
        case .keyword(.val): .valKeyword
        case .keyword(.var): .varKeyword
        case .keyword(.typealias): .typealiasKeyword
        default: .other
        }
        var word = tokenClass.rawValue
        if case let .keyword(keyword) = token.kind,
           let keywordIndex = Keyword.allCases.firstIndex(of: keyword)
        {
            word |= UInt64(keywordIndex + 1) << 8
            if BuildASTPhase.modifier(for: keyword) != nil {
                word |= 1 << 16
            }
        }
        return word
    }

    private static func astDeclarationModifierTargetCode(_ target: Keyword?) -> UInt64 {
        guard let target,
              let keywordIndex = Keyword.allCases.firstIndex(of: target)
        else { return 0 }
        return UInt64(keywordIndex + 1)
    }

    static func scanASTDeclarationModifierPrefix(
        _ tokens: [Token], target: Keyword? = nil
    ) -> ASTDeclarationModifierPrefixScan? {
        let input = ASTDeclarationModifierPrefixInput(
            words: tokens.map(astDeclarationModifierPrefixWord(for:)),
            target: astDeclarationModifierTargetCode(target)
        )
        guard let result = runScan(input),
              let stopIndex = Int(exactly: result.stopIndex),
              stopIndex <= tokens.count,
              let modifierCount = Int(exactly: result.modifierCount),
              let repeatedCount = Int(exactly: result.repeatedCount),
              result.indices.count == modifierCount + repeatedCount
        else { return nil }

        let indices = result.indices.compactMap(Int.init(exactly:))
        guard indices.count == result.indices.count,
              indices.allSatisfy({ tokens.indices.contains($0) })
        else { return nil }

        let targetIndex: Int?
        if result.targetIndexPlusOne == 0 {
            targetIndex = nil
        } else {
            guard let encodedTarget = Int(exactly: result.targetIndexPlusOne),
                  encodedTarget > 0,
                  tokens.indices.contains(encodedTarget - 1)
            else { return nil }
            targetIndex = encodedTarget - 1
        }

        return ASTDeclarationModifierPrefixScan(
            stopIndex: stopIndex,
            modifierIndices: Array(indices.prefix(modifierCount)),
            repeatedIndices: Array(indices.dropFirst(modifierCount)),
            targetIndex: targetIndex
        )
    }
}
