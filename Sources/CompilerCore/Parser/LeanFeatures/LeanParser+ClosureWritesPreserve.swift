import Foundation

extension LeanParser {
    private typealias ClosureWritesPreserveEntry = @convention(c) (UnsafePointer<UInt64>?, Int, UnsafeMutablePointer<UInt64>?, Int) -> UInt64

    private static let closureWritesPreserveEntry = featureSymbol(
        "kswiftk_lean_parser_closure_writes_preserve", as: ClosureWritesPreserveEntry.self
    )

    /// Input: count then per-write flag bits. Output: single verdict word.
    static func closureWritesPreserve(flags: [UInt64]) -> UInt64? {
        guard let entry = closureWritesPreserveEntry else { return nil }
        var input = [UInt64(flags.count)] + flags
        var output = [UInt64](repeating: 0, count: 1)
        let written = input.withUnsafeBufferPointer { inBuf in
            output.withUnsafeMutableBufferPointer { outBuf in
                entry(inBuf.baseAddress, input.count, outBuf.baseAddress, 1)
            }
        }
        guard written == 1 else { return nil }
        return output[0]
    }
}
