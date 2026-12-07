extension LeanParser {
    private enum JVMAnnotationPrimitiveDecision: UInt8 {
        case reject = 0
        case keep = 1
        case widenToLong = 2
        case byte = 66
        case char = 67
        case short = 83
    }

    private static let jvmAnnotationPrimitiveBinding = JVMAnnotationPrimitiveScalar(resolve: resolveFeatureSymbol)

    static func checkedJVMAnnotationPrimitive(
        _ value: JVMAnnotationValue, type: JVMValueType
    ) throws -> JVMAnnotationValue? {
        let source: (tag: UInt8, isTaggedIntegral: UInt8, number: Int32) = switch value {
        case let .constant(.int(number)): (UInt8(ascii: "I"), 0, number)
        case .constant(.long): (UInt8(ascii: "J"), 0, 0)
        case .constant(.float): (UInt8(ascii: "F"), 0, 0)
        case .constant(.double): (UInt8(ascii: "D"), 0, 0)
        case .constant(.boolean): (UInt8(ascii: "Z"), 0, 0)
        case .constant(.string): (UInt8(ascii: "s"), 0, 0)
        case let .integral(number, tag): (tag, 1, number)
        default: (0, 0, 0)
        }
        let target: UInt8 = switch type {
        case .int: UInt8(ascii: "I")
        case .long: UInt8(ascii: "J")
        case .float: UInt8(ascii: "F")
        case .double: UInt8(ascii: "D")
        case .boolean: UInt8(ascii: "Z")
        case .byte: UInt8(ascii: "B")
        case .char: UInt8(ascii: "C")
        case .short: UInt8(ascii: "S")
        case .string, .reference("java/lang/String", _, _): UInt8(ascii: "s")
        default: 0
        }
        let input = JVMAnnotationPrimitiveInput(
            sourceTag: source.tag,
            targetTag: target,
            isTaggedIntegral: source.isTaggedIntegral,
            intBits: UInt32(bitPattern: source.number)
        )
        guard let result = jvmAnnotationPrimitiveBinding?.call(input),
              let decision = JVMAnnotationPrimitiveDecision(rawValue: result.decision)
        else {
            throw JVMFrontendError(
                message: "Unable to run the bundled Lean JVM annotation primitive checker. Build it with Scripts/build_lean.sh and rebuild the compiler."
            )
        }
        switch decision {
        case .reject: return nil
        case .keep: return value
        case .widenToLong: return .constant(.long(Int64(source.number)))
        case .byte, .char, .short: return .integral(source.number, decision.rawValue)
        }
    }
}
