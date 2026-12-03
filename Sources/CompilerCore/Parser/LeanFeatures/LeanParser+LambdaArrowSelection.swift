import Foundation

extension LeanParser {
    private typealias LambdaArrowPrefixValid = @convention(c) (UnsafeMutableRawPointer, Int) -> UInt8
    private typealias LambdaArrowSelection = @convention(c) (
        UnsafeMutableRawPointer, ReadToken, LambdaArrowPrefixValid, Int
    ) -> UInt64

    private static let lambdaArrowSelectionEntry = featureSymbol(
        "kswiftk_lean_parser_lambda_arrow_selection", as: LambdaArrowSelection.self
    )

    private final class LambdaArrowScanState {
        let tokens: [Token]
        let isPrefixWellFormed: (ArraySlice<Token>) -> Bool

        init(tokens: [Token], isPrefixWellFormed: @escaping (ArraySlice<Token>) -> Bool) {
            self.tokens = tokens
            self.isPrefixWellFormed = isPrefixWellFormed
        }
    }

    private static let readLambdaArrowToken: ReadToken = { state, index in
        let scan = Unmanaged<LambdaArrowScanState>.fromOpaque(state).takeUnretainedValue()
        guard scan.tokens.indices.contains(index) else {
            return TokenCode.eof.rawValue
        }
        return tokenCode(scan.tokens[index].kind).rawValue
    }

    private static let validateLambdaArrowPrefix: LambdaArrowPrefixValid = { state, endIndex in
        let scan = Unmanaged<LambdaArrowScanState>.fromOpaque(state).takeUnretainedValue()
        guard endIndex >= 0, endIndex <= scan.tokens.count else {
            return 0
        }
        return scan.isPrefixWellFormed(scan.tokens[..<endIndex]) ? 1 : 0
    }

    static func lambdaArrowIndex(
        in tokens: [Token],
        diagnostics: DiagnosticEngine?,
        isWellFormedPrefix: @escaping (ArraySlice<Token>) -> Bool
    ) -> Int? {
        guard let selectLambdaArrow = lambdaArrowSelectionEntry else {
            reportUnavailable(diagnostics, at: tokens.first?.range)
            return nil
        }
        let scan = LambdaArrowScanState(tokens: tokens, isPrefixWellFormed: isWellFormedPrefix)
        let result = withExtendedLifetime(scan) {
            selectLambdaArrow(
                Unmanaged.passUnretained(scan).toOpaque(),
                readLambdaArrowToken,
                validateLambdaArrowPrefix,
                tokens.count
            )
        }
        guard result != UInt64.max else {
            reportUnavailable(diagnostics, at: tokens.first?.range)
            return nil
        }
        guard result > 0 else {
            return nil
        }
        guard let index = Int(exactly: result - 1), tokens.indices.contains(index) else {
            reportUnavailable(diagnostics, at: tokens.first?.range)
            return nil
        }
        return index
    }
}
