import Foundation

extension LeanParser {
    private typealias SerializerMaskEntry = @convention(c) (UnsafePointer<UInt64>?, Int, UnsafeMutablePointer<UInt64>?, Int) -> UInt64

    private static let serializerMaskEntry = featureSymbol(
        "kswiftk_lean_parser_serializer_mask", as: SerializerMaskEntry.self
    )

    /// Input: `[count, flag0, ...]` — nonzero flag means the element has a
    /// default. Output: `(allMask, optionalMask, requiredMask)` or nil when
    /// the Lean path is unavailable.
    static func serializerMask(count: Int, flags: [Bool]) -> (all: UInt64, optional: UInt64, required: UInt64)? {
        guard let entry = serializerMaskEntry, flags.count >= count else { return nil }
        let input: [UInt64] = [UInt64(count)] + flags.prefix(count).map { $0 ? 1 : 0 }
        var output = [UInt64](repeating: 0, count: 3)
        let written = input.withUnsafeBufferPointer { inBuf in
            output.withUnsafeMutableBufferPointer { outBuf in
                entry(inBuf.baseAddress, input.count, outBuf.baseAddress, 3)
            }
        }
        guard written == 3 else { return nil }
        return (output[0], output[1], output[2])
    }
}
