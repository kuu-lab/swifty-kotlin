// MARK: - WasmExportSelection

package struct LeanWasmExportPlan {
    package let functions: [(position: Int, name: String)]
    package let entryName: String?
    package let memoryName: String
}

package func selectWasmExportsWithLean(
    names: [String],
    isWASI: Bool,
    hasEntry: Bool
) -> LeanWasmExportPlan? {
    let characters = names.map(Array.init)
    var canonicalTokens = Dictionary(uniqueKeysWithValues: (0..<128).map {
        (Character(Unicode.Scalar(UInt8($0))), UInt64($0))
    })
    var tokens: [UInt64] = []
    for name in characters {
        for character in name {
            if let ascii = character.asciiValue {
                tokens.append(UInt64(ascii))
            } else if character.isLetter || character.isNumber {
                let token = canonicalTokens[character] ?? UInt64(canonicalTokens.count)
                canonicalTokens[character] = token
                tokens.append(token)
            } else {
                tokens.append(0)
            }
        }
        tokens.append(UInt64.max)
    }

    guard let plan = LeanParser.runScan(WasmExportSelectionInput(
        tokens: tokens,
        isWasi: isWASI ? 1 : 0,
        hasEntry: hasEntry ? 1 : 0
    )) else { return nil }

    let entryLength = Int(plan.entryLength)
    let memoryLength = Int(plan.memoryLength)
    let reservedLength = entryLength + memoryLength
    let reserved = plan.words.prefix(reservedLength)
    guard reserved.count == reservedLength, memoryLength > 0,
          hasEntry == (entryLength > 0), reserved.allSatisfy({ $0 < 128 })
    else { return nil }
    let entryName = hasEntry ? String(decoding: reserved.prefix(entryLength).map(UInt8.init), as: UTF8.self) : nil
    let memoryName = String(decoding: reserved.suffix(memoryLength).map(UInt8.init), as: UTF8.self)

    var functions: [(position: Int, name: String)] = []
    var words = plan.words.dropFirst(reservedLength)
    while let position = words.popFirst() {
        guard position < UInt64(characters.count) else { return nil }
        let original = characters[Int(position)]
        guard !original.isEmpty, words.count >= original.count else { return nil }
        let sanitized = zip(original, words.prefix(original.count)).map { character, token in
            token == UInt64(UInt8(ascii: "_")) ? "_" : character
        }
        functions.append((Int(position), String(sanitized)))
        words = words.dropFirst(original.count)
    }
    return LeanWasmExportPlan(functions: functions, entryName: entryName, memoryName: memoryName)
}

// MARK: - WasmPrimitiveOps

package enum LeanWasmPrimitiveOps {
    package enum Plan: Equatable {
        case opcode(UInt8)
        case comparison(UInt8)
        case identity
        case negate(UInt8)
    }

    private static let plans: [Plan] = {
        let operations = (0..<16).map(UInt64.init)
        let result = requireLeanResult(LeanParser.runScan(WasmPrimitiveOpsInput(operations: operations)))
        precondition(result.words.count == operations.count)
        return result.words.map { word in
            let opcode = UInt8(truncatingIfNeeded: word)
            switch word >> 8 {
            case 0: return .opcode(opcode)
            case 1: return .comparison(opcode)
            case 2: return .identity
            case 3: return .negate(opcode)
            default: preconditionFailure("Lean returned an invalid Wasm primitive operation")
            }
        }
    }()

    package static func binary(_ operation: KIRBinaryOp) -> Plan {
        let index: Int = switch operation {
        case .add: 0
        case .subtract: 1
        case .multiply: 2
        case .divide: 3
        case .modulo: 4
        case .equal: 5
        case .notEqual: 6
        case .lessThan: 7
        case .lessOrEqual: 8
        case .greaterThan: 9
        case .greaterOrEqual: 10
        case .logicalAnd: 11
        case .logicalOr: 12
        }
        return plans[index]
    }

    package static func unary(_ operation: KIRUnaryOp) -> Plan {
        let index: Int = switch operation {
        case .not: 13
        case .unaryPlus: 14
        case .unaryMinus: 15
        }
        return plans[index]
    }
}

// MARK: - WasmRangeBoxType

package func wasmRangeBoxNominalNameWithLean(_ helper: String) -> String {
    guard let result = LeanParser.runScan(WasmRangeBoxTypeInput(helper: Array(helper.utf8))),
          !result.bytes.isEmpty
    else {
        preconditionFailure("Lean Wasm range box classification is unavailable")
    }
    return String(decoding: result.bytes.map(UInt8.init), as: UTF8.self)
}

// MARK: - WasmReceiverShim

package func selectWasmReceiverShimWithLean(
    owner: [String], member: String, argumentCount: Int
) -> String? {
    guard let arity = UInt64(exactly: argumentCount) else { return nil }
    var bytes = Array(member.utf8)
    let memberSize = UInt64(bytes.count)
    bytes.append(contentsOf: owner.joined(separator: ".").utf8)
    // A single identifier containing a dot must not masquerade as package + class.
    let input = WasmReceiverShimInput(
        bytes: bytes, memberSize: memberSize, ownerComponents: UInt64(owner.count), arity: arity
    )
    guard let result = LeanParser.runScan(input, capacityBoost: 48) else {
        preconditionFailure("Lean Wasm receiver shim selection is unavailable")
    }
    guard !result.words.isEmpty else { return nil }
    return String(decoding: result.words.map(UInt8.init), as: UTF8.self)
}

// MARK: - WasmStringShim

package func selectWasmStringShimWithLean(
    name: String,
    argumentCount: Int,
    isChar: Bool
) -> String? {
    guard let arity = UInt64(exactly: argumentCount) else { return nil }
    let input = WasmStringShimInput(bytes: Array(name.utf8), arity: arity, isChar: isChar)
    guard let result = LeanParser.runScan(input, capacityBoost: 64) else {
        preconditionFailure("Lean Wasm string shim selection is unavailable")
    }
    guard !result.words.isEmpty else { return nil }
    return String(decoding: result.words.map(UInt8.init), as: UTF8.self)
}

// MARK: - WasmUnsignedRangeIntrinsic

package enum WasmUnsignedRangeReceiver {
    case uint
    case ubyte
    case ushort
    case ulong
    case nominal([String])
}

package func selectWasmUnsignedRangeIntrinsicWithLean(
    receiver: WasmUnsignedRangeReceiver,
    member: String,
    argumentCount: Int
) -> String? {
    guard let arity = UInt64(exactly: argumentCount) else { return nil }
    var bytes = Array(member.utf8)
    let memberByteCount = UInt64(bytes.count)
    let tag: UInt8
    var ownerComponentCount: UInt64 = 0
    switch receiver {
    case .uint: tag = 1
    case .ubyte: tag = 2
    case .ushort: tag = 3
    case .ulong: tag = 4
    case let .nominal(components):
        tag = 5
        // A dot inside a component must not match a package or owner separator.
        ownerComponentCount = UInt64(components.count)
        bytes.append(contentsOf: components.joined(separator: ".").utf8)
    }

    guard let result = LeanParser.runScan(WasmUnsignedRangeIntrinsicInput(
        bytes: bytes,
        memberByteCount: memberByteCount,
        receiverTag: tag,
        ownerComponentCount: ownerComponentCount,
        arity: arity
    )) else {
        preconditionFailure("Lean Wasm unsigned range intrinsic selection is unavailable")
    }
    guard !result.words.isEmpty else { return nil }
    return String(decoding: result.words.map(UInt8.init), as: UTF8.self)
}
