import Foundation

extension LeanParser {
    private static let klibStoredBlockEntry = featureSymbol(
        "kswiftk_lean_parser_klib_stored_block", as: WordPlan.self
    )

    /// Runs the Lean DEFLATE stored-block planner. Input and output layouts
    /// are documented in `KlibStoredBlockFFI.lean`.
    static func klibStoredBlock(_ input: [UInt64], outputCapacity: Int = 6) -> [UInt64]? {
        guard let entry = klibStoredBlockEntry, input.count == 8, outputCapacity >= 0 else { return nil }
        var output = Array(repeating: UInt64.max, count: max(1, outputCapacity))
        let count = input.withUnsafeBufferPointer { inputBuffer in
            output.withUnsafeMutableBufferPointer { outputBuffer in
                entry(inputBuffer.baseAddress!, inputBuffer.count, outputBuffer.baseAddress!, outputBuffer.count)
            }
        }
        guard count != UInt64.max, count <= UInt64(outputCapacity) else { return nil }
        return Array(output[0..<Int(count)])
    }
}
