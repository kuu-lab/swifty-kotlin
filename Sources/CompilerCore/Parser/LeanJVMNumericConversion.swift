package enum LeanJVMNumericConversion {
    package enum Step {
        case opcode(UInt8)
        case mask8, mask16, mask32
        case uintToDouble, ulongToDouble, doubleToUInt, doubleToULong
    }

    private static func tag(_ type: JVMValueType) -> UInt8? {
        switch type {
        case .int: 0
        case .long: 1
        case .float: 2
        case .double: 3
        case .boolean: 4
        case .byte: 5
        case .short: 6
        case .char: 7
        case .uint: 8
        case .ulong: 9
        case .ubyte: 10
        case .ushort: 11
        case .unit: 12
        case .string, .reference, .unsignedArray: nil
        }
    }

    package static func plan(from source: JVMValueType, to target: JVMValueType) -> (supported: Bool, steps: [Step])? {
        guard let source = tag(source), let target = tag(target),
              let encoded = LeanParser.jvmNumericConversion(source: source, target: target),
              encoded >> 24 == 0
        else { return nil }

        // The low byte is the success flag. Steps follow in emission order.
        let status = UInt8(truncatingIfNeeded: encoded)
        guard status <= 1 else { return nil }
        var steps: [Step] = []
        var remaining = encoded >> 8
        while remaining != 0 {
            switch UInt8(truncatingIfNeeded: remaining) {
            case 1: steps.append(.mask8)
            case 2: steps.append(.mask16)
            case 3: steps.append(.mask32)
            case 4: steps.append(.uintToDouble)
            case 5: steps.append(.ulongToDouble)
            case 6: steps.append(.doubleToUInt)
            case 7: steps.append(.doubleToULong)
            case 0x85...0x93: steps.append(.opcode(UInt8(truncatingIfNeeded: remaining)))
            default: return nil
            }
            remaining >>= 8
        }
        return (status == 1, steps)
    }

    // Zero indicates that this type has no narrowing opcode.
    package static func narrowingOpcode(for type: JVMValueType) -> UInt8? {
        guard let kind = tag(type) else { return 0 }
        guard let opcode = LeanParser.jvmNarrowingOpcode(kind: kind), opcode == 0 || (0x91...0x93).contains(opcode)
        else { return nil }
        return opcode
    }
}
