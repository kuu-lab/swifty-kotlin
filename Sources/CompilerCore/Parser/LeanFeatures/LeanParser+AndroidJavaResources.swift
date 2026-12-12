import Foundation

package func shouldPackageAndroidJavaResourceWithLean(_ path: String) -> Bool {
    var bytes = resourcePathComparisonBytes(path)
    let pathLength = bytes.count
    bytes.append(contentsOf: resourcePathComparisonBytes(path.uppercased().precomposedStringWithCanonicalMapping))
    let request = AndroidJavaResourcesInput(bytes: bytes, pathLength: UInt64(pathLength))
    return requireLeanResult(LeanParser.runScan(request)).included
}

private func resourcePathComparisonBytes(_ path: String) -> [UInt8] {
    if path.utf8.allSatisfy({ $0 < 0x80 }) {
        return Array(path.utf8)
    }

    var bytes: [UInt8] = []
    bytes.reserveCapacity(path.utf8.count)
    for character in path {
        let utf8 = character.utf8
        if utf8.count == 1 {
            bytes.append(contentsOf: utf8)
        } else {
            // Keep literal ZIP separators and NUL bytes visible to the scanner.
            // Mask other ASCII bytes inside a grapheme so they cannot match an ASCII rule.
            for byte in utf8 {
                bytes.append(byte == 0 || byte == 0x2F || byte >= 0x80 ? byte : 0xFF)
            }
        }
    }
    return bytes
}
