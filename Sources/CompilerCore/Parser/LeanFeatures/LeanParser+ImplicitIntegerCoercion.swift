extension LeanParser {
    private static let implicitIntegerCoercionBinding = ImplicitIntegerCoercionScalar(resolve: resolveFeatureSymbol)

    static func implicitIntegerCoercionConstant(_ value: Int64, target: PrimitiveType) -> KIRExprKind? {
        let targetKind: LeanBindings.IntegerLiteral.UnsignedKind? = switch target {
        case .ubyte: .ubyte
        case .ushort: .ushort
        case .uint: .uint
        case .ulong: .ulong
        default: nil
        }
        let result = requireLeanResult(implicitIntegerCoercionBinding?.call(
            ImplicitIntegerCoercionInput(target: targetKind, valueBits: UInt64(bitPattern: value))
        ))
        return switch result.literal {
        case nil: nil
        case .int: .intLiteral(value)
        case .uint: .uintLiteral(UInt64(value))
        case .ulong: .ulongLiteral(UInt64(value))
        }
    }
}
