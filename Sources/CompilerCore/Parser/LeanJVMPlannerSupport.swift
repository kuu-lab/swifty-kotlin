import Foundation

package enum LeanJVMBranchPlanner {
    package enum Failure: Error {
        case invalidBranch
        case unavailable
    }

    private static let inverseBinding = JVMInverseBranchScalar(resolve: LeanParser.resolveFeatureSymbol)

    package static func inverseOpcode(_ opcode: UInt8) -> Result<UInt8, Failure> {
        guard let inverse = inverseBinding?.call(JVMInverseBranchInput(opcode: opcode))?.inverse else {
            return .failure(.unavailable)
        }
        return inverse == 0 ? .failure(.invalidBranch) : .success(inverse)
    }

    package static func operand(codeSize: Int, opcodePC: Int, targetPC: Int?, wide: Bool) -> Result<UInt32, Failure> {
        guard let codeSize = UInt64(exactly: codeSize), let opcodePC = UInt64(exactly: opcodePC) else {
            return .failure(.invalidBranch)
        }
        let targetPC = targetPC.flatMap { UInt64(exactly: $0) }
        guard let encoded = LeanParser.jvmBranchPatch(
            codeSize: codeSize, opcodePC: opcodePC, targetPC: targetPC ?? UInt64.max, wide: wide
        ) else {
            return .failure(.unavailable)
        }
        if encoded == UInt64(UInt32.max) + 1 { return .failure(.invalidBranch) }
        guard let operand = UInt32(exactly: encoded) else { return .failure(.unavailable) }
        return .success(operand)
    }
}

package enum LeanJVMClassfileScalar {
    package static func u2(_ value: UInt16) -> (UInt8, UInt8) {
        let bytes = requireLeanResult(checkedEncoding(width: 2, value: UInt64(value)))
        return (UInt8(bytes.b0), UInt8(bytes.b1))
    }

    package static func u4(_ value: UInt32) -> (UInt8, UInt8, UInt8, UInt8) {
        let bytes = requireLeanResult(checkedEncoding(width: 4, value: UInt64(value)))
        return (UInt8(bytes.b0), UInt8(bytes.b1), UInt8(bytes.b2), UInt8(bytes.b3))
    }

    static func checkedEncoding(width: UInt64, value: UInt64) -> JVMClassfileScalarResult? {
        guard let result = try? LeanParser.wordTransport?.call(JVMClassfileScalarInput(width: width, value: value)),
              result.count != 0, result.count == width else {
            return nil
        }
        return result
    }
}

package enum LeanJVMConstantPool {
    package enum EntryKind: UInt8 {
        case int = 1
        case float = 2
        case long = 3
        case double = 4
        case boolean = 5
        case string = 6
    }

    package static func encode(_ kind: EntryKind, bits: UInt64) -> Data? {
        let input = JVMConstantEntryInput(kind: kind.rawValue, bits: bits)
        guard let result = try? LeanParser.wordTransport?.call(input),
              (1 ... MemoryLayout<UInt64>.size).contains(Int(result.payloadSize))
        else { return nil }
        var bytes = Data([result.tag])
        withUnsafeBytes(of: result.payload.littleEndian) { payload in
            bytes.append(contentsOf: payload.prefix(Int(result.payloadSize)))
        }
        return bytes
    }

    package enum Placement {
        case reuse(UInt16)
        case insert(UInt16, reservesSlot: Bool)
        case full
    }

    package static func place(occupied: UInt16, existing: UInt16?, tag: UInt8) -> Placement? {
        let input = PoolPlacementInput(occupied: occupied, existing: existing ?? 0, tag: tag)
        guard let result = LeanParser.bindings?.scalars.poolPlacement.call(input) else { return nil }
        switch result.slots {
        case 0: return result.index == 0 ? .full : .reuse(result.index)
        case 1: return .insert(result.index, reservesSlot: false)
        case 2: return .insert(result.index, reservesSlot: true)
        default: return nil
        }
    }
}

package enum LeanJVMNullableFloatingEquality {
    package enum Plan: Equatable {
        case fallback
        case nullableIEEE(primitive: JVMValueType, inverted: Bool)
    }

    private static func shapeTag(_ type: JVMValueType) -> UInt8 {
        if type == .float { return 0 }
        if type == .double { return 1 }
        switch type.referenceName {
        case "java/lang/Float": return 2
        case "java/lang/Double": return 3
        case nil: return 4
        default: return 5
        }
    }

    package static func plan(op: BinaryOp, left: JVMValueType, right: JVMValueType) -> Plan? {
        guard let result = LeanParser.jvmNullableFloatingEquality(
            operatorCode: op.leanCode,
            leftShape: shapeTag(left),
            rightShape: shapeTag(right)
        ), result.inverted <= 1 else { return nil }

        if result.route == 0, result.floatingTag == UInt8.max, result.inverted == 0 {
            return .fallback
        }
        guard result.route == 1 else { return nil }
        let primitive: JVMValueType
        switch result.floatingTag {
        case 0: primitive = .float
        case 1: primitive = .double
        default: return nil
        }
        return .nullableIEEE(primitive: primitive, inverted: result.inverted == 1)
    }
}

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

package enum LeanJVMScalarConstant {
    package enum Form: UInt8 {
        case int32 = 1
        case long64 = 2
        case float32 = 3
        case double64 = 4
    }

    package enum Failure: Error {
        case unavailable
    }

    package struct Plan: Equatable {
        package let form: Form
        package let type: JVMValueType
        package let bits: UInt64
    }

    // Frame layout shared with ParserProofs.Runtime.JVMScalarConstant:
    // a big-endian u32 component count, then per component a big-endian
    // u32 byte length followed by the UTF-8 bytes, then the member bytes.
    private static func frame(components: [String], member: String) -> [UInt8] {
        var bytes: [UInt8] = []
        func u32(_ value: Int) {
            bytes.append(UInt8(truncatingIfNeeded: value >> 24))
            bytes.append(UInt8(truncatingIfNeeded: value >> 16))
            bytes.append(UInt8(truncatingIfNeeded: value >> 8))
            bytes.append(UInt8(truncatingIfNeeded: value))
        }
        u32(components.count)
        for component in components {
            let utf8 = Array(component.utf8)
            u32(utf8.count)
            bytes.append(contentsOf: utf8)
        }
        bytes.append(contentsOf: member.utf8)
        return bytes
    }

    private static func type(tag: UInt8) -> JVMValueType? {
        switch tag {
        case 0: .int
        case 1: .long
        case 2: .float
        case 3: .double
        case 5: .byte
        case 6: .short
        case 7: .char
        case 8: .uint
        case 9: .ulong
        case 10: .ubyte
        case 11: .ushort
        default: nil
        }
    }

    static func plan(
        components: [String], member: String, nonUserOrigin: Bool
    ) -> Result<Plan?, Failure> {
        guard let result = LeanParser.runScan(JVMScalarConstantInput(
            bytes: frame(components: components, member: member),
            nonUserOrigin: nonUserOrigin
        )) else { return .failure(.unavailable) }
        if result.form == 0 { return .success(nil) }
        guard let form = Form(rawValue: result.form), let type = type(tag: result.typeTag) else {
            return .failure(.unavailable)
        }
        return .success(Plan(form: form, type: type, bits: result.bits))
    }
}

enum LeanJVMStringFormatPlan {
    enum Step: Equatable {
        case evaluateReceiver
        case evaluateFormat
        case evaluateValue(Int)
        case evaluateSpread(Int)
        case snapshotSpread(Int)
        case packObjectArray
        case callJDKFormat
    }

    enum Decision: Equatable {
        case notApplicable
        case applicable([Step])
    }

    private static func word(_ id: InternedString?) -> UInt64 {
        guard let id, id.rawValue >= 0 else { return UInt64.max }
        return UInt64(UInt32(bitPattern: id.rawValue))
    }

    static func decision(
        symbolName: InternedString,
        parentFQName: [InternedString],
        argumentCount: Int,
        hasReceiver: Bool,
        spreadFlags: [Bool],
        knownNames: KnownCompilerNames
    ) -> Decision? {
        guard argumentCount >= 0, spreadFlags.count == max(0, argumentCount - 1) else { return nil }
        func segment(_ index: Int) -> InternedString? {
            parentFQName.indices.contains(index) ? parentFQName[index] : nil
        }
        guard let result = LeanParser.jvmStringFormat(JVMStringFormatInput(
            spreadFlags: spreadFlags.map { UInt64($0 ? 1 : 0) },
            symbolName: word(symbolName),
            formatName: word(knownNames.format),
            parentSegmentCount: UInt64(parentFQName.count),
            parentFirst: word(segment(0)),
            parentSecond: word(segment(1)),
            parentThird: word(segment(2)),
            kotlinName: word(knownNames.kotlin),
            stringName: word(knownNames.string),
            companionName: word(knownNames.companion),
            argumentCount: UInt64(argumentCount),
            hasReceiver: hasReceiver ? 1 : 0
        )) else { return nil }
        return decode(result, spreadCount: spreadFlags.count)
    }

    private static func decode(_ result: JVMStringFormatResult, spreadCount: Int) -> Decision? {
        guard let status = result.words.first else { return nil }
        if status == 0 {
            return result.words.count == 1 ? .notApplicable : nil
        }
        guard status == 1, result.words.count >= 2,
              let stepCount = Int(exactly: result.words[1])
        else { return nil }
        let encodedStepWords = result.words.count - 2
        guard encodedStepWords % 2 == 0, stepCount == encodedStepWords / 2 else { return nil }

        var steps: [Step] = []
        steps.reserveCapacity(stepCount)
        for position in 0 ..< stepCount {
            let offset = 2 + position * 2
            let tag = result.words[offset]
            guard let index = Int(exactly: result.words[offset + 1]) else { return nil }
            switch tag {
            case 1 where index == 0:
                steps.append(.evaluateReceiver)
            case 2 where index == 0:
                steps.append(.evaluateFormat)
            case 3 where index < spreadCount:
                steps.append(.evaluateValue(index))
            case 4 where index < spreadCount:
                steps.append(.evaluateSpread(index))
            case 5 where index < spreadCount:
                steps.append(.snapshotSpread(index))
            case 6 where index == 0:
                steps.append(.packObjectArray)
            case 7 where index == 0:
                steps.append(.callJDKFormat)
            default:
                return nil
            }
        }
        return .applicable(steps)
    }
}

public enum LeanVerificationTypePlanner {
    public enum Tag {
        case top
        case uninitializedThis
        case uninitializedAt(Int)
        case typed(Int)
    }

    public static func tag(isHandlerSlot: Bool, uninitialized: Int?, isThis: Bool, kindIsReference: Bool, stackKind: Int) -> Tag? {
        guard let result = LeanParser.verificationTypeTag(isHandlerSlot: isHandlerSlot, uninitialized: uninitialized, isThis: isThis, kind: stackKind)
        else { return nil }
        switch result.tag {
        case 0: return .top
        case 6: return .uninitializedThis
        case 8: return .uninitializedAt(result.offset)
        default: return .typed(result.tag)
        }
    }

    public static func authoritativeTag(isHandlerSlot: Bool, uninitialized: Int?, isThis: Bool, stackKind: Int) -> Tag {
        requireLeanResult(tag(isHandlerSlot: isHandlerSlot, uninitialized: uninitialized, isThis: isThis, kindIsReference: false, stackKind: stackKind))
    }
}

public enum LeanMaxStackPlanner {
    public static func requirement(base: Int, widths: [Int]) -> Int {
        let words = [UInt64(base), UInt64(widths.count)] + widths.map { UInt64($0) }
        guard let result = LeanParser.runScan(MaxStackBoundInput(words: words)), result.valid != 0 else {
            preconditionFailure("LeanMaxStackPlanner did not return a valid result")
        }
        return Int(result.requirement)
    }
}
