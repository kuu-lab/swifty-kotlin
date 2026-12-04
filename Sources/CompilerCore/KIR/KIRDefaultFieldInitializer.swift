enum KIRDefaultFieldInitializer {
    private enum FieldKind: UInt8 {
        case other = 0, unit, reference, boolean, char, signedInteger, unsignedInteger, float, double

        init(_ primitive: PrimitiveType) {
            self = switch primitive {
            case .boolean: .boolean
            case .char: .char
            case .byte, .short, .int, .long: .signedInteger
            case .uint, .ulong, .ubyte, .ushort: .unsignedInteger
            case .float: .float
            case .double: .double
            }
        }
    }

    private enum LiteralKind: UInt8 {
        case other = 0, null, boolean, char, signedInteger, unsignedInteger, float, double
    }

    static func isDefaultValue(
        _ value: KIRExprKind,
        for fieldType: TypeID,
        types: TypeSystem
    ) -> Bool {
        let (field, nullability) = fieldShape(types.kind(of: fieldType))
        let (literal, bits) = literalShape(value)
        return requireLeanResult(LeanParser.isDefaultFieldValue(KIRDefaultFieldInitializerInput(
            field: field.rawValue,
            nullability: nullabilityTag(nullability),
            literal: literal.rawValue,
            bits: bits
        )))
    }

    private static func fieldShape(_ type: TypeKind) -> (FieldKind, Nullability) {
        switch type {
        case .unit: (.unit, .nonNull)
        case .nullableUnit: (.unit, .nullable)
        case .platformUnit: (.unit, .platformType)
        case let .primitive(primitive, nullability): (FieldKind(primitive), nullability)
        case let .nothing(nullability), let .any(nullability), let .stringStruct(nullability):
            (.reference, nullability)
        case let .classType(type): (.reference, type.nullability)
        case let .typeParam(type): (.reference, type.nullability)
        case let .functionType(type): (.reference, type.nullability)
        case let .kClassType(type): (.reference, type.nullability)
        case .error, .intersection: (.other, .nonNull)
        }
    }

    private static func nullabilityTag(_ nullability: Nullability) -> UInt8 {
        switch nullability {
        case .nonNull: 0
        case .nullable: 1
        case .platformType: 2
        }
    }

    private static func literalShape(_ value: KIRExprKind) -> (LiteralKind, UInt64) {
        switch value {
        case .null: (.null, 0)
        case let .boolLiteral(value): (.boolean, value ? 1 : 0)
        case let .charLiteral(value): (.char, UInt64(value))
        case let .intLiteral(value), let .longLiteral(value): (.signedInteger, UInt64(bitPattern: value))
        case let .uintLiteral(value), let .ulongLiteral(value): (.unsignedInteger, value)
        case let .floatLiteral(value): (.float, value.bitPattern)
        case let .doubleLiteral(value): (.double, value.bitPattern)
        case .stringLiteral, .symbolRef, .externSymbolAddress, .temporary, .unit: (.other, 0)
        }
    }
}
