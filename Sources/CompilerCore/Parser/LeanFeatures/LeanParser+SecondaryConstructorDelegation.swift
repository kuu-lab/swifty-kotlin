extension LeanParser {
    private typealias ScanSecondaryConstructorDelegation = @convention(c) (
        UnsafeMutableRawPointer, ReadToken, Int, Int,
        UnsafeMutablePointer<Int>, UnsafeMutablePointer<Int>, UnsafeMutablePointer<Int>
    ) -> UInt64

    private static let secondaryConstructorDelegationEntry = featureSymbol(
        "kswiftk_lean_parser_secondary_constructor_delegation", as: ScanSecondaryConstructorDelegation.self
    )

    private static let readSecondaryConstructorDelegationToken: ReadToken = { state, index in
        let tokens = state.assumingMemoryBound(to: UnsafeBufferPointer<Token>.self).pointee
        guard tokens.indices.contains(index) else { return TokenCode.eof.rawValue }
        return switch tokens[index].kind {
        case .keyword(.this): TokenCode.thisKeyword.rawValue
        case .keyword(.super): TokenCode.superKeyword.rawValue
        default: tokenCode(tokens[index].kind).rawValue
        }
    }

    struct SecondaryConstructorDelegationScan {
        let kind: ConstructorDelegationKind
        let keywordIndex: Int
        let arguments: Range<Int>?
    }

    static func scanSecondaryConstructorDelegation(
        _ tokens: [Token], parameterOpen: Int, diagnostics: DiagnosticEngine?
    ) -> SecondaryConstructorDelegationScan? {
        guard let scan = secondaryConstructorDelegationEntry else {
            reportUnavailable(diagnostics, at: tokens[parameterOpen].range)
            return nil
        }
        var keywordIndex = 0
        var argumentsStart = 0
        var argumentsEnd = 0
        let result = tokens.withUnsafeBufferPointer { buffer in
            withUnsafePointer(to: buffer) { state in
                scan(
                    UnsafeMutableRawPointer(mutating: state), readSecondaryConstructorDelegationToken,
                    buffer.count, parameterOpen, &keywordIndex, &argumentsStart, &argumentsEnd
                )
            }
        }
        if result == 0 { return nil }
        let hasArguments = argumentsStart != 0
        guard (result == 1 || result == 2),
              tokens.indices.contains(keywordIndex), keywordIndex > parameterOpen,
              hasArguments
                  ? argumentsStart == keywordIndex + 2 && argumentsStart <= argumentsEnd && argumentsEnd <= tokens.count
                  : argumentsEnd == 0
        else {
            reportUnavailable(diagnostics, at: tokens[parameterOpen].range)
            return nil
        }
        return SecondaryConstructorDelegationScan(
            kind: result == 1 ? .this : .super_,
            keywordIndex: keywordIndex,
            arguments: hasArguments ? argumentsStart ..< argumentsEnd : nil
        )
    }
}
