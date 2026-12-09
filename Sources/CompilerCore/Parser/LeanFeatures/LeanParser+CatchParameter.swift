import Foundation

struct CatchParameterOutcome {
    let hasOpenParen: Bool
    let namePresent: Bool
    let colonPresent: Bool
    let diagDeclare: Bool
    let diagExpectColon: Bool
    let diagExpectType: Bool
    let diagExpectClose: Bool
    let consumed: Int
}

extension LeanParser {

    /// Runs the Lean catch parameter scan.
    /// Input words: `[count, annotationWidth, typeWidth, tokenClass...]`.
    static func catchParameterScan(_ input: [UInt64]) -> CatchParameterOutcome? {
        guard input.count >= 4 else { return nil }
        let count = Int(input[0])
        guard input.count >= 4 + count else { return nil }
        guard let result = runScan(CatchParameterInput(
            tokens: Array(input[4 ..< 4 + count]),
            annotationWidth: input[1],
            typeWidth: input[2],
            typeSuccess: input[3]
        )) else { return nil }
        return CatchParameterOutcome(
            hasOpenParen: result.hasOpenParen,
            namePresent: result.namePresent,
            colonPresent: result.colonPresent,
            diagDeclare: result.diagDeclare,
            diagExpectColon: result.diagExpectColon,
            diagExpectType: result.diagExpectType,
            diagExpectClose: result.diagExpectClose,
            consumed: Int(result.consumed)
        )
    }
}
