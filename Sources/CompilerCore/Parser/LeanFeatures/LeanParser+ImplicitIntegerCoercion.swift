extension LeanParser {
    private static let implicitIntegerCoercionBinding = ImplicitIntegerCoercionScalar(resolve: resolveFeatureSymbol)

    static func implicitIntegerCoercionConstant(_ value: Int64, target: PrimitiveType) -> KIRExprKind? {
        let targetTag: UInt8 = switch target {
        case .ubyte: 1
        case .ushort: 2
        case .uint: 3
        case .ulong: 4
        default: 0
        }
        let result = requireLeanResult(implicitIntegerCoercionBinding?.call(
            ImplicitIntegerCoercionInput(target: targetTag, valueBits: UInt64(bitPattern: value))
        ))
        return switch result.literal {
        case 0: nil
        case 1: .intLiteral(value)
        case 2: .uintLiteral(UInt64(value))
        case 3: .ulongLiteral(UInt64(value))
        default: preconditionFailure("Invalid Lean implicit integer coercion literal tag")
        }
    }
}
