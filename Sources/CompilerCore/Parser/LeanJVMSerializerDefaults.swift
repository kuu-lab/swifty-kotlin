import CompilerJVMABI
import CompilerSyntaxModel

package enum JVMSerialKind: CaseIterable, Hashable {
    case boolean, byte, short, char, int, long, float, double, string
}

package enum JVMSerialDefault {
    case null
    case constant(JVMConstant)
}

package enum LeanJVMSerializerDefaults {
    package enum TypeFact {
        case unsupported
        case string
        case primitive(PrimitiveType)

        fileprivate var tag: UInt8 {
            switch self {
            case .unsupported: 0
            case .string: 13
            case .primitive(let primitive):
                switch primitive {
                case .boolean: 1
                case .char: 2
                case .int: 3
                case .long: 4
                case .float: 5
                case .double: 6
                case .uint: 7
                case .ulong: 8
                case .ubyte: 9
                case .ushort: 10
                case .byte: 11
                case .short: 12
                }
            }
        }
    }

    package enum NullabilityFact {
        case nonNull, nullable, platformType

        fileprivate var tag: UInt8 {
            switch self {
            case .nonNull: 0
            case .nullable: 1
            case .platformType: 2
            }
        }
    }

    private enum KindTag: UInt8 {
        case boolean = 1, byte = 2, short = 3, char = 4, int = 5, long = 6, float = 7, double = 8, string = 9

        var kind: JVMSerialKind {
            switch self {
            case .boolean: .boolean
            case .byte: .byte
            case .short: .short
            case .char: .char
            case .int: .int
            case .long: .long
            case .float: .float
            case .double: .double
            case .string: .string
            }
        }
    }

    private enum LiteralTag {
        static let absent: UInt8 = 0
        static let unsupported: UInt8 = 10
        static let null: UInt8 = 11
    }

    package enum LiteralFact {
        case absent, unsupported, null
        case boolean(Bool), string(InternedString), char(UInt32)
        case int(Int64), long(Int64), float(Float), double(Double)

        fileprivate var wire: (tag: UInt8, bits: UInt64) {
            switch self {
            case .absent: (LiteralTag.absent, 0)
            case .unsupported: (LiteralTag.unsupported, 0)
            case .null: (LiteralTag.null, 0)
            case .boolean(let value): (KindTag.boolean.rawValue, value ? 1 : 0)
            case .string(let value): (KindTag.string.rawValue, UInt64(UInt32(bitPattern: value.rawValue)))
            case .char(let value): (KindTag.char.rawValue, UInt64(value))
            case .int(let value): (KindTag.int.rawValue, UInt64(bitPattern: value))
            case .long(let value): (KindTag.long.rawValue, UInt64(bitPattern: value))
            case .float(let value): (KindTag.float.rawValue, UInt64(value.bitPattern))
            case .double(let value): (KindTag.double.rawValue, value.bitPattern)
            }
        }
    }

    package static func plan(
        type: TypeFact, nullability: NullabilityFact, literal: LiteralFact, negated: Bool,
        resolveString: (InternedString) -> String
    ) -> (kind: JVMSerialKind, nullable: Bool, defaultValue: JVMSerialDefault?)? {
        let wire = literal.wire
        let decision = requireLeanResult(LeanParser.runWordBatch([JVMSerializerDefaultsInput(
            typeTag: type.tag, nullability: nullability.tag, literalTag: wire.tag,
            negated: negated, bits: wire.bits
        )])?.first)
        guard let kind = KindTag(rawValue: decision.kind)?.kind else { return nil }

        let defaultValue: JVMSerialDefault?
        switch decision.defaultTag {
        case LiteralTag.absent:
            defaultValue = nil
        case LiteralTag.null:
            defaultValue = .null
        default:
            let bits = decision.bits
            switch KindTag(rawValue: decision.defaultTag) {
            case .boolean: defaultValue = .constant(.boolean(bits != 0))
            case .int: defaultValue = .constant(.int(Int32(truncatingIfNeeded: bits)))
            case .long: defaultValue = .constant(.long(Int64(bitPattern: bits)))
            case .float: defaultValue = .constant(.float(Float(bitPattern: UInt32(truncatingIfNeeded: bits))))
            case .double: defaultValue = .constant(.double(Double(bitPattern: bits)))
            case .string:
                let value = InternedString(rawValue: Int32(truncatingIfNeeded: bits))
                defaultValue = .constant(.string(resolveString(value)))
            default:
                preconditionFailure("Invalid Lean JVM serializer constant tag")
            }
        }
        return (kind, decision.nullable, defaultValue)
    }
}
