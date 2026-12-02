import Foundation

extension LeanParser {
    private typealias DecodeIntegerLiteral = @convention(c) (
        UnsafePointer<UInt8>?, Int, UInt8, UnsafeMutablePointer<UInt64>
    ) -> UInt64

    private static let decodeIntegerLiteralEntry = featureSymbol(
        "kswiftk_lean_parser_integer_literal", as: DecodeIntegerLiteral.self
    )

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
        guard let decode = decodeIntegerLiteralEntry else { return nil }
        var text = text
        var bits: UInt64 = 0
        let tag = text.withUTF8 {
            decode($0.baseAddress, $0.count, kind.rawValue, &bits)
        }
        switch tag {
        case 0: return .int(Int64(bitPattern: bits))
        case 1: return .long(Int64(bitPattern: bits))
        case 2: return .uint(bits)
        case 3: return .ulong(bits)
        case 4: return .invalidMagnitude
        case 5: return .signedOverflow
        case 6: return .intMinOperand(true)
        case 7: return .intMinOperand(false)
        default: return nil
        }
    }
}
