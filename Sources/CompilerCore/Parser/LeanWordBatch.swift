import Foundation


extension LeanParser {
    private typealias TypedWordBatch = @convention(c) (UnsafePointer<UInt64>, Int, UnsafeMutablePointer<UInt64>, Int) -> UInt64

    private static let typedWordBatchEntry = featureSymbol(
        "kswiftk_typed_invoke", as: TypedWordBatch.self
    )

    /// Runs one batch of rows of a single word-ABI operation through the
    /// generated typed dispatch. Returns nil when the binding or the
    /// operation is unavailable; individual rows are otherwise decoded in
    /// order.
    static func runWordBatch<Row: LeanWordRequest>(_ rows: [Row]) -> [Row.Result]? {
        guard let batch = typedWordBatchEntry, !rows.isEmpty else { return nil }
        let inputWordCount = 1 + rows.count * Row.inputWidth
        var input = [UInt64](repeating: 0, count: inputWordCount)
        var output = [UInt64](repeating: 0, count: rows.count * Row.outputWidth)
        input[0] = Row.key
        input.withUnsafeMutableBufferPointer { buffer in
            for (index, row) in rows.enumerated() {
                row.encode(into: buffer, at: 1 + index * Row.inputWidth)
            }
        }
        let written = input.withUnsafeBufferPointer { inbuf in
            output.withUnsafeMutableBufferPointer { outbuf in
                guard let inputBase = inbuf.baseAddress, let outputBase = outbuf.baseAddress else { return UInt64.max }
                return batch(inputBase, inputWordCount, outputBase, outbuf.count)
            }
        }
        guard written != UInt64.max, written == UInt64(rows.count * Row.outputWidth) else { return nil }
        return output.withUnsafeBufferPointer { buffer in
            (0 ..< rows.count).map { Row.decode(buffer, at: $0 * Row.outputWidth) }
        }
    }
}

/// One single-row word-ABI operation whose first input field is a variable
/// length byte array. The generated bindings conform each scan feature's
/// input type to this protocol.
protocol LeanScanRequest {
    associatedtype WordResult
    static var key: UInt64 { get }
    static var outputWidth: Int { get }
    static var fixedOutputWidth: Int { get }
    func encodeWords() -> [UInt64]
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int, written: Int) -> WordResult
}

extension LeanScanRequest {
    static var fixedOutputWidth: Int { outputWidth }
}

extension LeanParser {
    /// Runs one single-row scan operation through the generated typed
    /// dispatch. Returns nil when the binding or the operation is
    /// unavailable.
    static func runScan<Row: LeanScanRequest>(_ row: Row) -> Row.WordResult? {
        runScan(row, capacityBoost: 0)
    }

    /// `capacityBoost` covers outputs whose size depends on input values
    /// rather than input size (for example one pair per layout entry).
    static func runScan<Row: LeanScanRequest>(_ row: Row, capacityBoost: Int) -> Row.WordResult? {
        guard let batch = typedWordBatchEntry else { return nil }
        var input: [UInt64] = [Row.key]
        input.append(contentsOf: row.encodeWords())
        // Variable-length outputs are bounded by the input word count plus
        // the fixed outputs and slack; an undersized buffer makes the Lean
        // side's writes exceed capacity, which the word-plan plumbing rejects
        // and the caller falls back — never a wrong answer.
        let capacity = input.count + Row.fixedOutputWidth + 64 + capacityBoost
        var output = [UInt64](repeating: 0, count: capacity)
        let inputWordCount = input.count
        let written = input.withUnsafeBufferPointer { inbuf in
            output.withUnsafeMutableBufferPointer { outbuf in
                guard let inputBase = inbuf.baseAddress, let outputBase = outbuf.baseAddress else { return UInt64.max }
                return batch(inputBase, inputWordCount, outputBase, outbuf.count)
            }
        }
        let fixedOnly = Row.fixedOutputWidth == Row.outputWidth
        let valid = fixedOnly
            ? written == UInt64(Row.outputWidth)
            : written >= UInt64(Row.fixedOutputWidth) && written <= UInt64(capacity)
        guard written != UInt64.max, valid else { return nil }
        return output.withUnsafeBufferPointer { buffer in
            Row.decode(buffer, at: 0, written: Int(written))
        }
    }
}
