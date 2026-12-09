import Foundation

extension LeanParser {
    enum XMLEntityDecision: Equatable {
        case success(scalar: UInt32, next: Int)
        case missingSemicolon(next: Int)
        case unknownEntity(next: Int)
        case notEntity
    }

    static func decodeXMLEntity(_ scalars: [UInt32], start: Int = 0) -> XMLEntityDecision? {
        guard start >= 0, start <= scalars.count else { return nil }
        guard let result = runScan(XMLEntityInput(
            scalars: scalars.map(UInt64.init),
            start: UInt64(start)
        )) else { return nil }
        guard result.status <= 3, result.scalar <= UInt64(UInt32.max), result.next <= UInt64(Int.max)
        else { return nil }
        let next = Int(result.next)
        switch result.status {
        case 0:
            return .success(scalar: UInt32(result.scalar), next: next)
        case 1:
            return .missingSemicolon(next: next)
        case 2:
            return .unknownEntity(next: next)
        default:
            return .notEntity
        }
    }

    static func decodeXMLEntity(_ scalars: UnsafeBufferPointer<UInt32>, start: Int) -> XMLEntityDecision? {
        decodeXMLEntity(Array(scalars), start: start)
    }
}
