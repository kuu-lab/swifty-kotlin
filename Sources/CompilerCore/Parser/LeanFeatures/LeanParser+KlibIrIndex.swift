extension LeanParser {
    private static let klibIrIndexEntry = featureSymbol(
        "kswiftk_lean_parser_klib_ir_index", as: WordPlan.self
    )

    enum KlibIrIndexResult {
        case offsets([Int])
        case invalidSize(Int)
        case incompleteSizeHeader
        case truncatedPayload
    }

    static func klibIrIndexOffsets(sizes: [Int], chunkSize: Int, headerSize: Int?) -> KlibIrIndexResult? {
        guard let plan = klibIrIndexEntry else { return nil }
        var input = [UInt64(chunkSize), headerSize.map(UInt64.init) ?? .max]
        input.reserveCapacity(sizes.count + 2)
        for size in sizes { input.append(UInt64(bitPattern: Int64(size))) }
        var output = [UInt64](repeating: 0, count: input.count)
        let count = input.withUnsafeBufferPointer { input in
            output.withUnsafeMutableBufferPointer { output in
                plan(input.baseAddress!, input.count, output.baseAddress!, output.count)
            }
        }
        switch (output[0], count) {
        case (0, UInt64(output.count)): return .offsets(output.dropFirst().map(Int.init))
        case (1, 2): return .invalidSize(Int(Int64(bitPattern: output[1])))
        case (2, 1): return .incompleteSizeHeader
        case (3, 1): return .truncatedPayload
        default: return nil
        }
    }
}
