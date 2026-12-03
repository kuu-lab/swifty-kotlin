import Foundation

extension LeanParser {
    static func recoverCharacterLiteral(_ bytes: Data, at start: Int) -> (end: Int, closed: Bool)? {
        guard start >= 0, start < bytes.count else { return nil }
        let slice = [UInt8](bytes.dropFirst(start))
        guard let result = runScan(CharacterLiteralRecoveryInput(bytes: slice)) else { return nil }
        guard result.consumed <= UInt64(slice.count) else { return nil }
        return (start + Int(result.consumed), result.closed != 0)
    }
}
