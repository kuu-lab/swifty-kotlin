import Foundation

extension LeanParser {
    private static let recoverCharacterLiteralEntry = featureSymbol("kswiftk_lean_character_literal_recovery", as: RecoverCharacterLiteral.self)

    private typealias RecoverCharacterLiteral = @convention(c) (UnsafeRawPointer, Int) -> UInt64

    static func recoverCharacterLiteral(_ bytes: Data, at start: Int) -> (end: Int, closed: Bool)? {
        guard let recoverCharacterLiteralCall = recoverCharacterLiteralEntry, start >= 0, start < bytes.count else { return nil }
        return bytes.withUnsafeBytes { buffer in
            guard let base = buffer.baseAddress else { return nil }
            let count = buffer.count - start
            let result = recoverCharacterLiteralCall(base.advanced(by: start), count)
            let consumed = Int(result >> 1)
            guard result != UInt64.max, consumed <= count else { return nil }
            return (start + consumed, result & 1 != 0)
        }
    }
}
