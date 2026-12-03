import Foundation

struct TryHandlerOutcome {
    let isHandlerKeyword: Bool
    let accepts: Bool
}

extension LeanParser {
    private static let tryHandlerEntry = featureSymbol("kswiftk_lean_parser_try_handler", as: TryHandlerPlan.self)

    private typealias TryHandlerPlan = @convention(c) (UnsafePointer<UInt64>, Int, UnsafeMutablePointer<UInt64>, Int) -> UInt64

    /// Runs the Lean try handler acceptance decision for a (current, next)
    /// token class pair.
    static func tryHandlerDecide(current: UInt64, next: UInt64) -> TryHandlerOutcome? {
        guard let call = tryHandlerEntry else { return nil }
        let input: [UInt64] = [current, next]
        var output = Array(repeating: UInt64.max, count: 2)
        let count = input.withUnsafeBufferPointer { inputBuffer in
            output.withUnsafeMutableBufferPointer { outputBuffer in
                call(inputBuffer.baseAddress!, inputBuffer.count, outputBuffer.baseAddress!, outputBuffer.count)
            }
        }
        guard count == 2 else { return nil }
        return TryHandlerOutcome(isHandlerKeyword: output[0] == 1, accepts: output[1] == 1)
    }
}
