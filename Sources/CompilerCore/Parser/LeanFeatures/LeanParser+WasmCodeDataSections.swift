extension LeanParser {
    private typealias WasmSectionEncoder = @convention(c) (
        UInt8, UnsafePointer<UInt64>?, Int, UnsafePointer<UInt8>?, Int, UnsafeMutablePointer<UInt8>?, Int
    ) -> Int

    private static let wasmSectionEncoder = featureSymbol(
        "kswiftk_lean_parser_wasm_code_data_sections", as: WasmSectionEncoder.self
    )

    fileprivate static func wasmCodeDataSection(
        _ section: UInt8, words: [UInt64], payload: [UInt8], framingCapacity: Int
    ) -> [UInt8]? {
        guard let encode = wasmSectionEncoder else { return nil }
        var output = [UInt8](repeating: 0, count: payload.count + framingCapacity)
        let written = words.withUnsafeBufferPointer { words in
            payload.withUnsafeBufferPointer { payload in
                output.withUnsafeMutableBufferPointer { output in
                    encode(
                        section, words.baseAddress, words.count, payload.baseAddress, payload.count,
                        output.baseAddress, output.count
                    )
                }
            }
        }
        guard written >= 0, written <= output.count else { return nil }
        output.removeLast(output.count - written)
        return output
    }
}

package func encodeWasmCodeSectionWithLean(_ bodies: [[UInt8]?]) -> [UInt8]? {
    let lengths: [UInt64] = bodies.map { body in
        body.map { UInt64($0.count) } ?? UInt64.max
    }
    let payload = bodies.lazy.compactMap { $0 }.flatMap { $0 }
    // Each ULEB128 uses at most ten bytes. Missing bodies also need two default bytes.
    return LeanParser.wasmCodeDataSection(
        10, words: lengths, payload: Array(payload), framingCapacity: 10 + 12 * bodies.count
    )
}

package func encodeWasmDataSectionWithLean(_ segments: [(offset: Int64, bytes: [UInt8])]) -> [UInt8]? {
    var words: [UInt64] = []
    words.reserveCapacity(2 * segments.count)
    for segment in segments {
        words.append(UInt64(bitPattern: segment.offset))
        words.append(UInt64(segment.bytes.count))
    }
    let payload = segments.flatMap(\.bytes)
    // Three bytes for the segment flag and opcodes, plus up to ten for each LEB128.
    return LeanParser.wasmCodeDataSection(
        11, words: words, payload: payload, framingCapacity: 10 + 23 * segments.count
    )
}
