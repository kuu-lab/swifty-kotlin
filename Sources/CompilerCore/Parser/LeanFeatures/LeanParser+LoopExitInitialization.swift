import Foundation

extension LeanParser {
    private typealias LoopExitInitializationEntry = @convention(c) (UnsafePointer<UInt64>?, Int, UnsafeMutablePointer<UInt64>?, Int) -> UInt64

    private static let loopExitInitializationEntry = featureSymbol(
        "kswiftk_lean_parser_loop_exit_initialization", as: LoopExitInitializationEntry.self
    )

    /// Input: count then per-exit flags. Output: single verdict word.
    static func loopExitInitialization(flags: [UInt64]) -> UInt64? {
        guard let entry = loopExitInitializationEntry else { return nil }
        var input = [UInt64(flags.count)] + flags
        var output: UInt64 = 0
        let written = input.withUnsafeBufferPointer { inBuf in
            withUnsafeMutablePointer(to: &output) { outPtr in
                entry(inBuf.baseAddress, input.count, outPtr, 1)
            }
        }
        guard written == 1 else { return nil }
        return output
    }
}
