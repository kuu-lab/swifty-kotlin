import Foundation

extension LeanParser {
    /// Runs the Lean delimiter-stripping plan over the literal's UTF-8 bytes.
    /// Returns `(start, stop, isRaw)` byte offsets into the input, or nil when
    /// the literal is malformed for its provenance.
    static func annotationStringLiteral(
        bytes: [UInt8], legacy: Bool
    ) -> (start: Int, stop: Int, isRaw: Bool)?? {
        guard let result = runScan(AnnotationStringLiteralInput(
            bytes: bytes, legacy: legacy ? 1 : 0
        )), result.words.count == 4 else { return nil }
        let found = result.words[0]
        guard found <= 1 else { return nil }
        if found == 0 { return .some(nil) }
        guard result.words[2] <= UInt64(Int.max), result.words[3] <= UInt64(Int.max) else { return nil }
        let start = Int(result.words[2])
        let stop = Int(result.words[3])
        guard start <= stop, stop <= bytes.count else { return nil }
        return .some((start, stop, result.words[1] == 1))
    }
}
