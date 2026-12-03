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
    private static let catchParameterEntry = featureSymbol("kswiftk_lean_parser_catch_parameter", as: CatchParameterPlan.self)

    private typealias CatchParameterPlan = @convention(c) (UnsafePointer<UInt64>, Int, UnsafeMutablePointer<UInt64>, Int) -> UInt64

    /// Runs the Lean catch parameter scan.
    /// Input words: `[count, annotationWidth, typeWidth, tokenClass...]`.
    static func catchParameterScan(_ input: [UInt64]) -> CatchParameterOutcome? {
        guard let call = catchParameterEntry, input.count >= 3 else { return nil }
        var output = Array(repeating: UInt64.max, count: 8)
        let count = input.withUnsafeBufferPointer { inputBuffer in
            output.withUnsafeMutableBufferPointer { outputBuffer in
                call(inputBuffer.baseAddress!, inputBuffer.count, outputBuffer.baseAddress!, outputBuffer.count)
            }
        }
        guard count == 8 else { return nil }
        return CatchParameterOutcome(
            hasOpenParen: output[0] == 1,
            namePresent: output[1] == 1,
            colonPresent: output[2] == 1,
            diagDeclare: output[3] == 1,
            diagExpectColon: output[4] == 1,
            diagExpectType: output[5] == 1,
            diagExpectClose: output[6] == 1,
            consumed: Int(output[7])
        )
    }
}
