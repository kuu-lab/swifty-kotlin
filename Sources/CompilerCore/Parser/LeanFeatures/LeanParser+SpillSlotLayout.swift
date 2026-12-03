import Foundation

extension LeanParser {
    private typealias SpillSlotLayoutEntry = @convention(c) (UnsafePointer<UInt64>?, Int, UnsafeMutablePointer<UInt64>?, Int) -> UInt64

    private static let spillSlotLayoutEntry = featureSymbol(
        "kswiftk_lean_parser_spill_slot_layout", as: SpillSlotLayoutEntry.self
    )

    /// Input: count then per-expression opaque id. Output: per-expression slot index in input order.
    static func spillSlotLayout(exprIDs: [UInt64]) -> [UInt64]? {
        guard let entry = spillSlotLayoutEntry else { return nil }
        var input = [UInt64(exprIDs.count)] + exprIDs
        var output = [UInt64](repeating: 0, count: exprIDs.count)
        let written = input.withUnsafeBufferPointer { inBuf in
            output.withUnsafeMutableBufferPointer { outBuf in
                entry(inBuf.baseAddress, input.count, outBuf.baseAddress, exprIDs.count)
            }
        }
        guard written == UInt64(exprIDs.count) else { return nil }
        return output
    }
}
