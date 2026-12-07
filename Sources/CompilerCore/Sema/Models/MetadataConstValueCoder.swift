enum MetadataConstValueCoder {
    static func encode(_ kind: KIRExprKind, resolver: (InternedString) -> String) -> String? {
        switch kind {
        case let .intLiteral(value): LeanParser.encodeMetadataConst(.int, word: UInt64(bitPattern: value))
        case let .longLiteral(value): LeanParser.encodeMetadataConst(.long, word: UInt64(bitPattern: value))
        case let .uintLiteral(value): LeanParser.encodeMetadataConst(.uint, word: value)
        case let .ulongLiteral(value): LeanParser.encodeMetadataConst(.ulong, word: value)
        case let .floatLiteral(value): LeanParser.encodeMetadataConst(.float, word: value.bitPattern)
        case let .doubleLiteral(value): LeanParser.encodeMetadataConst(.double, word: value.bitPattern)
        case let .charLiteral(value): LeanParser.encodeMetadataConst(.char, word: UInt64(value))
        case let .boolLiteral(value): LeanParser.encodeMetadataConst(.bool, word: value ? 1 : 0)
        case let .stringLiteral(value): LeanParser.encodeMetadataConst(.string, word: 0, text: resolver(value))
        default: nil
        }
    }

    static func decode(_ encoded: String, interner: (String) -> InternedString) -> KIRExprKind? {
        guard let decoded = LeanParser.decodeMetadataConst(encoded) else { return nil }
        switch decoded.tag {
        case .int: return .intLiteral(Int64(bitPattern: decoded.word))
        case .long: return .longLiteral(Int64(bitPattern: decoded.word))
        case .uint: return .uintLiteral(decoded.word)
        case .ulong: return .ulongLiteral(decoded.word)
        case .float: return .floatLiteral(Double(bitPattern: decoded.word))
        case .double: return .doubleLiteral(Double(bitPattern: decoded.word))
        case .char: return .charLiteral(UInt32(decoded.word))
        case .bool: return .boolLiteral(decoded.word != 0)
        case .string: return .stringLiteral(interner(decoded.text))
        }
    }
}
