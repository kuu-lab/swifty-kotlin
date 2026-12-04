import Foundation

extension LeanParser {
    private static func appendLengthPrefixedUTF8(_ text: String, to bytes: inout [UInt8]) {
        let utf8 = [UInt8](text.utf8)
        var length = UInt64(utf8.count)
        for _ in 0..<8 {
            bytes.append(UInt8(length & 0xff))
            length >>= 8
        }
        bytes.append(contentsOf: utf8)
    }

    static func androidXMLAttributeBefore(_ lhs: String, _ rhs: String) -> Bool? {
        var bytes: [UInt8] = []
        appendLengthPrefixedUTF8(lhs, to: &bytes)
        appendLengthPrefixedUTF8(rhs, to: &bytes)
        guard let result = runScan(AndroidXMLAttributeOrderInput(bytes: bytes)),
              result.words.count == 1 else {
            return nil
        }
        return result.words[0] == 1
    }
}
