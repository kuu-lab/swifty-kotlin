import Foundation

extension LeanParser {
    private static let mavenPOMExpansionEntry = featureSymbol(
        "kswiftk_lean_parser_maven_pom_expansion", as: WordPlan.self
    )

    /// Runs Lean's bounded Maven property expansion. UTF-8 bytes are transported
    /// one per word; placeholder selection, lookup failure, and the eight-step
    /// budget are all decided by Lean.
    static func mavenPOMExpansion(_ text: String, properties: [String: String]) -> String? {
        guard let entry = mavenPOMExpansionEntry else { return nil }
        let textBytes = Array(text.utf8)
        var input: [UInt64] = [UInt64(textBytes.count), UInt64(properties.count)]
        input.append(contentsOf: textBytes.map(UInt64.init))
        for (key, value) in properties {
            let keyBytes = Array(key.utf8)
            let valueBytes = Array(value.utf8)
            input.append(UInt64(keyBytes.count))
            input.append(UInt64(valueBytes.count))
            input.append(contentsOf: keyBytes.map(UInt64.init))
            input.append(contentsOf: valueBytes.map(UInt64.init))
        }

        // At most eight replacements are performed and every replacement value is
        // present in the input stream, so this generous input-proportional buffer
        // is sufficient; the C word-plan layer rejects undersized writes.
        var output = [UInt64](repeating: 0, count: input.count * 10 + 16)
        let written = input.withUnsafeBufferPointer { inputBuffer in
            output.withUnsafeMutableBufferPointer { outputBuffer in
                guard let inputBase = inputBuffer.baseAddress, let outputBase = outputBuffer.baseAddress else {
                    return UInt64.max
                }
                return entry(inputBase, inputBuffer.count, outputBase, outputBuffer.count)
            }
        }
        guard written != UInt64.max, written >= 1, written <= UInt64(output.count),
              output[0] <= UInt64(Int.max), UInt64(output.count) >= output[0] + 1,
              written == output[0] + 1
        else { return nil }
        let byteCount = Int(output[0])
        var bytes: [UInt8] = []
        bytes.reserveCapacity(byteCount)
        if byteCount > 0 {
            for index in 1 ... byteCount {
                guard output[index] <= 255 else { return nil }
                bytes.append(UInt8(output[index]))
            }
        }
        return String(decoding: bytes, as: UTF8.self)
    }
}
