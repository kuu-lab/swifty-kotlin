import Foundation

extension LeanParser {
    static func manifestWrap(_ input: [UInt64]) -> [UInt64]? {
        guard input.count >= 2 else { return nil }
        let count = Int(input[0])
        guard input.count >= 2 + count else { return nil }
        let bytes = Array(input[1 ... count])
        let hasMain = input[1 + count]
        guard let result = runScan(
            ManifestWrapInput(bytes: bytes, hasMain: hasMain),
            capacityBoost: 2 * bytes.count + 64
        ) else { return nil }
        return result.manifest
    }
}

/// Public facade for CompilerBackend: `LeanParser` is internal to CompilerCore.
public enum LeanManifestWrap {
    public static func wrap(_ input: [UInt64]) -> [UInt64]? {
        LeanParser.manifestWrap(input)
    }
}
