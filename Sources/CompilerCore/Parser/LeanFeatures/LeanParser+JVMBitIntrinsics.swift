extension LeanParser {
    enum JVMBitIntrinsic: UInt8 {
        case floatToRawIntBits = 1
        case floatToIntBits = 2
        case doubleToRawLongBits = 3
        case doubleToLongBits = 4
        case intBitsToFloat = 5
        case longBitsToDouble = 6

        var takesArgument: Bool {
            self == .intBitsToFloat || self == .longBitsToDouble
        }

        var method: (owner: String, name: String, parameter: JVMValueType, result: JVMValueType) {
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

    enum JVMBitIntrinsicOrigin: UInt8 {
        case synthetic = 0, bundledStdlib, residualStdlib, user, classpath
    }

    enum JVMBitIntrinsicReceiver: UInt8 {
        case other = 0, float, double
    }

    private typealias SelectJVMBitIntrinsic = @convention(c) (
        UnsafePointer<UInt8>?, Int, Int, UInt8, UInt8, UnsafePointer<UInt8>?, Int, Int, Int, UInt8
    ) -> UInt8

    private static let jvmBitIntrinsicEntry = featureSymbol(
        "kswiftk_lean_parser_jvm_bit_intrinsic", as: SelectJVMBitIntrinsic.self
    )

    static func jvmBitIntrinsic(
        callee: [String], origin: JVMBitIntrinsicOrigin, receiver: JVMBitIntrinsicReceiver,
        companion: [String], argumentCount: Int, spread: Bool
    ) throws -> JVMBitIntrinsic? {
        let unavailable = JVMFrontendError(message: "The Lean JVM bit intrinsic planner is unavailable.")
        guard let entry = jvmBitIntrinsicEntry else { throw unavailable }
        var calleeName = callee.joined(separator: ".")
        var companionName = companion.joined(separator: ".")
        let tag = calleeName.withUTF8 { name in
            companionName.withUTF8 { companionName in
                entry(
                    name.baseAddress, name.count, callee.count, origin.rawValue, receiver.rawValue,
                    companionName.baseAddress, companionName.count, companion.count, argumentCount, spread ? 1 : 0
                )
            }
        }
        if tag == 0 { return nil }
        guard let intrinsic = JVMBitIntrinsic(rawValue: tag) else { throw unavailable }
        return intrinsic
    }
}
