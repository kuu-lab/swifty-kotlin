import Foundation

extension LeanParser {
    private typealias RecoverCharacterLiteral = @convention(c) (UnsafeRawPointer?, Int, Int) -> UInt64

    private static let recoverCharacterLiteralEntry = featureSymbol(
        "kswiftk_lean_parser_character_literal_recovery_scan", as: RecoverCharacterLiteral.self
    )

    static func recoverCharacterLiteral(_ bytes: Data, at start: Int) -> (end: Int, closed: Bool)? {
        guard let recover = recoverCharacterLiteralEntry,
              start >= 0, start < bytes.count, bytes.count < Int.max else { return nil }
        let encoded = bytes.withUnsafeBytes { buffer in
            recover(buffer.baseAddress, buffer.count, start)
        }
        guard encoded != UInt64.max else { return nil }
        let end = Int(encoded >> 1)
        let closed = (encoded & 1) != 0
        guard start <= end, end <= bytes.count, (!closed || start < end) else { return nil }
        return (end, closed)
    }
}
