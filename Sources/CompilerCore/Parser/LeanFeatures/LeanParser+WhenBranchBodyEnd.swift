import Foundation

extension LeanParser {
    static func whenBranchBodyDelimiterWord(_ kind: TokenKind) -> UInt64 {
        switch kind {
        case .symbol(.lParen): return 1 << 0
        case .symbol(.rParen): return 1 << 1
        case .symbol(.lBracket): return 1 << 2
        case .symbol(.rBracket): return 1 << 3
        case .symbol(.lBrace): return 1 << 4
        case .symbol(.rBrace): return 1 << 5
        case .templateExprStart: return 1 << 6
        case .templateExprEnd: return 1 << 7
        default: return 0
        }
    }

    static func whenBranchBodyConsumedCount(_ tokens: ArraySlice<Token>, bodyEndOffset: Int) -> Int {
        var input = [UInt64(bitPattern: Int64(bodyEndOffset))]
        input.reserveCapacity(1 + 2 * tokens.count)
        for token in tokens {
            input.append(UInt64(bitPattern: Int64(token.range.start.offset)))
            input.append(whenBranchBodyDelimiterWord(token.kind))
        }
        guard let result = runScan(WhenBranchBodyConsumedInput(words: input)),
              result.consumed <= UInt64(tokens.count)
        else {
            preconditionFailure("Invalid Lean when branch body consumed count")
        }
        return Int(result.consumed)
    }

    /// Runs the Lean `when` branch-body end scan.
    /// Input words: `[count, word...]`; returns the zero-based end offset in
    /// the supplied token suffix.
    static func whenBranchBodyEnd(_ input: [UInt64]) -> UInt64? {
        guard input.count >= 1 else { return nil }
        guard let result = runScan(WhenBranchBodyEndInput(words: Array(input.dropFirst()))) else { return nil }
        return result.endOffset
    }
}
