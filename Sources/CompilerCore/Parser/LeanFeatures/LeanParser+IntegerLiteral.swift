import Foundation

extension LeanParser {
    enum IntegerLiteralKind: UInt8 {
        case int = 0
        case long = 1
        case uint = 2
        case ulong = 3
        case intMinOperand = 4
    }

    enum IntegerLiteralResult {
        case int(Int64)
        case long(Int64)
        case uint(UInt64)
        case ulong(UInt64)
        case invalidMagnitude
        case signedOverflow
        case intMinOperand(Bool)
    }

    static func decodeIntegerLiteral(_ text: String, as kind: IntegerLiteralKind) -> IntegerLiteralResult? {
        guard let result = runScan(IntegerLiteralInput(bytes: [UInt8](text.utf8), kind: kind.rawValue)) else { return nil }
        switch result.outcome {
        case 0: return .int(Int64(bitPattern: result.bits))
        case 1: return .long(Int64(bitPattern: result.bits))
        case 2: return .uint(result.bits)
        case 3: return .ulong(result.bits)
        case 4: return .invalidMagnitude
        case 5: return .signedOverflow
        case 6: return .intMinOperand(true)
        case 7: return .intMinOperand(false)
        default: return nil
        }
    }
}
