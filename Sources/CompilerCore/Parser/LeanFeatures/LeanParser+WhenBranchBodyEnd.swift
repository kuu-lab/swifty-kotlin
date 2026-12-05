import Foundation

extension LeanParser {
    private static let whenBranchBodyEndEntry = featureSymbol(
        "kswiftk_lean_parser_when_branch_body_end", as: WhenBranchBodyScan.self
    )
    private static let whenBranchBodyConsumedCountEntry = featureSymbol(
        "kswiftk_lean_parser_when_branch_body_consumed_count", as: WhenBranchBodyScan.self
    )

    private typealias WhenBranchBodyScan = @convention(c) (UnsafePointer<UInt64>, Int, UnsafeMutablePointer<UInt64>, Int) -> UInt64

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
        guard let consumed = runWhenBranchBodyScan(whenBranchBodyConsumedCountEntry, input),
              consumed <= UInt64(tokens.count)
        else {
            preconditionFailure("Invalid Lean when branch body consumed count")
        }
        return Int(consumed)
    }

    /// Runs the Lean `when` branch-body end scan.
    /// Input words: `[count, word...]`; returns the zero-based end offset in
    /// the supplied token suffix.
    static func whenBranchBodyEnd(_ input: [UInt64]) -> UInt64? {
        runWhenBranchBodyScan(whenBranchBodyEndEntry, input)
    }

    private static func runWhenBranchBodyScan(_ scan: WhenBranchBodyScan?, _ input: [UInt64]) -> UInt64? {
        guard let scan, !input.isEmpty else { return nil }
        var output = UInt64.max
        let count = input.withUnsafeBufferPointer { inputBuffer in
            scan(inputBuffer.baseAddress!, inputBuffer.count, &output, 1)
        }
        guard count == 1, output != UInt64.max else { return nil }
        return output
    }
}
