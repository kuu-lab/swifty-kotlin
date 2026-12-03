import Foundation

extension LeanParser {
    private typealias SerializerPropertiesEntry = @convention(c) (UnsafePointer<UInt64>?, Int, UnsafeMutablePointer<UInt64>?, Int) -> UInt64

    private static let serializerPropertiesEntry = featureSymbol(
        "kswiftk_lean_parser_serializer_properties", as: SerializerPropertiesEntry.self
    )

    /// Runs the Lean serializer-property selection. Returns one entry per
    /// selected child: the interned name id and the shaped serial-name
    /// bytes (`nil` when the property name is used). Nil overall means the
    /// Lean path is unavailable and the caller must fall back.
    static func serializerProperties(_ input: [UInt64]) -> [(nameId: UInt64, shaped: [UInt8]?)]? {
        guard let entry = serializerPropertiesEntry else { return nil }
        var input = input
        var output = [UInt64](repeating: 0, count: input.count + 4096)
        let capacity = output.count
        let written = input.withUnsafeBufferPointer { inBuf in
            output.withUnsafeMutableBufferPointer { outBuf in
                entry(inBuf.baseAddress, input.count, outBuf.baseAddress, capacity)
            }
        }
        guard written != UInt64.max, written >= 1, written <= output.count else { return nil }
        let count = Int(output[0])
        var result: [(nameId: UInt64, shaped: [UInt8]?)] = []
        var pos = 1
        for _ in 0 ..< count {
            guard pos + 3 <= Int(written) else { return nil }
            let nameId = output[pos]
            let shapedFlag = output[pos + 1]
            let byteCount = Int(output[pos + 2])
            pos += 3
            if shapedFlag == 1 {
                guard pos + byteCount <= Int(written) else { return nil }
                result.append((nameId, (0 ..< byteCount).map { UInt8(output[pos + $0]) }))
                pos += byteCount
            } else {
                result.append((nameId, nil))
            }
        }
        return result
    }
}
