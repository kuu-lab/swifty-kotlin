import Foundation

extension LeanParser {
    static func mavenPOMExpansion(_ text: String, properties: [String: String]) -> String? {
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
        guard let scanResult = runScan(
            MavenPOMExpansionInput(words: input),
            capacityBoost: input.count * 10 + 16
        ), scanResult.valid != 0, scanResult.output.count >= 1,
           scanResult.output[0] <= UInt64(Int.max),
           scanResult.output.count == Int(scanResult.output[0]) + 1
        else { return nil }
        let output = scanResult.output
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
