import CompilerJVMABI

package enum LeanJVMBitIntrinsicPlanner {
    package enum Intrinsic: Equatable {
        case floatToRawIntBits
        case floatToIntBits
        case doubleToRawLongBits
        case doubleToLongBits
        case intBitsToFloat
        case longBitsToDouble

        fileprivate init?(wireTag: UInt8) {
            switch wireTag {
            case 1: self = .floatToRawIntBits
            case 2: self = .floatToIntBits
            case 3: self = .doubleToRawLongBits
            case 4: self = .doubleToLongBits
            case 5: self = .intBitsToFloat
            case 6: self = .longBitsToDouble
            default: return nil
            }
        }

        package var takesArgument: Bool {
            self == .intBitsToFloat || self == .longBitsToDouble
        }

        package var method: (owner: String, name: String, parameter: CompilerJVMABI.JVMValueType, result: CompilerJVMABI.JVMValueType) {
            switch self {
            case .floatToRawIntBits: ("java/lang/Float", "floatToRawIntBits", .float, .int)
            case .floatToIntBits: ("java/lang/Float", "floatToIntBits", .float, .int)
            case .doubleToRawLongBits: ("java/lang/Double", "doubleToRawLongBits", .double, .long)
            case .doubleToLongBits: ("java/lang/Double", "doubleToLongBits", .double, .long)
            case .intBitsToFloat: ("java/lang/Float", "intBitsToFloat", .int, .float)
            case .longBitsToDouble: ("java/lang/Double", "longBitsToDouble", .long, .double)
            }
        }
    }

    package enum Origin {
        case synthetic, bundledStdlib, residualStdlib, user, classpath

        fileprivate var wireTag: UInt8 {
            switch self {
            case .synthetic: 0
            case .bundledStdlib: 1
            case .residualStdlib: 2
            case .user: 3
            case .classpath: 4
            }
        }
    }

    package enum Receiver {
        case other, float, double

        fileprivate var wireTag: UInt8 {
            switch self {
            case .other: 0
            case .float: 1
            case .double: 2
            }
        }
    }

    package static func select(
        callee: [String], origin: Origin, receiver: Receiver,
        companion: [String], argumentCount: Int, spread: Bool
    ) throws -> Intrinsic? {
        let unavailable = JVMFrontendError(message: "The Lean JVM bit intrinsic planner is unavailable.")
        let calleeName = callee.joined(separator: ".")
        let companionName = companion.joined(separator: ".")
        var bytes = Array(calleeName.utf8)
        let calleeByteCount = UInt64(bytes.count)
        bytes.append(contentsOf: companionName.utf8)
        guard let result = LeanParser.runScan(JVMBitIntrinsicsInput(
            bytes: bytes,
            calleeByteCount: calleeByteCount,
            calleeParts: UInt64(callee.count),
            origin: origin.wireTag,
            receiver: receiver.wireTag,
            companionParts: UInt64(companion.count),
            argumentCount: UInt64(truncatingIfNeeded: argumentCount),
            spread: spread
        )) else { throw unavailable }
        let tag = result.tag
        if tag == 0 { return nil }
        guard let intrinsic = Intrinsic(wireTag: tag) else { throw unavailable }
        return intrinsic
    }
}
