package enum LeanJVMArrayAccess {
    package enum ElementResult: Equatable {
        case element(JVMValueType)
        case notArray
        case unsupported
    }

    package static func element(of type: JVMValueType) -> ElementResult {
        if case let .unsignedArray(primitive, _) = type { return .element(.primitive(primitive)) }
        guard let descriptor = type.referenceName, descriptor.hasPrefix("[") else { return .notArray }
        let result = requireLeanResult(LeanParser.runScan(JVMArrayElementInput(descriptor: Array(descriptor.utf8))))
        return switch result.kind {
        case .notArray: .notArray
        case .unsupported: .unsupported
        case .byte: .element(.byte)
        case .short: .element(.short)
        case .char: .element(.char)
        case .int: .element(.int)
        case .long: .element(.long)
        case .float: .element(.float)
        case .double: .element(.double)
        case .boolean: .element(.boolean)
        case .nested:
            descriptor.dropFirst().hasPrefix("[")
                ? .element(.reference(String(descriptor.dropFirst()), nullable: true)) : .unsupported
        case .object:
            descriptor.dropFirst().hasPrefix("L") && descriptor.hasSuffix(";")
                ? .element(.reference(String(descriptor.dropFirst(2).dropLast()), nullable: true)) : .unsupported
        }
    }

    package static func opcode(for type: JVMValueType, store: Bool) -> UInt8 {
        let carrier: LeanBindings.Runtime.JVMArrayOpcode.ArrayOpcodeCarrier = switch type {
        case .int, .uint: .int
        case .long, .ulong: .long
        case .float: .float
        case .double: .double
        case .byte, .ubyte, .boolean: .byteOrBoolean
        case .char: .char
        case .short, .ushort: .short
        default: .reference
        }
        return requireLeanResult(LeanParser.bindings?.scalars.jVMArrayOpcode.call(
            JVMArrayOpcodeInput(carrier: carrier, store: store)
        )).opcode
    }
}
