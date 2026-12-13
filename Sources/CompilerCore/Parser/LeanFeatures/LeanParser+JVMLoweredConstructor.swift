extension LeanParser {
    static func loweredConstructorVisibility(flags: Int32) throws -> String? {
        guard let result = bindings?.scalars.jVMLoweredConstructorVisibility.call(
            JVMLoweredConstructorVisibilityInput(flags: UInt32(bitPattern: flags))
        ) else { throw JVMFrontendError(message: "Unable to classify Kotlin constructor visibility in Lean.") }
        switch result.tag {
        case 0: return nil
        case 1: return ""
        case 2: return "protected "
        default: throw JVMFrontendError(message: "Invalid Kotlin constructor visibility from Lean.")
        }
    }

    static func loweredConstructorPlan(
        descriptor: String, parameterFlags: [UInt8], resolvedParameterCount: Int
    ) throws -> (descriptor: String, defaults: [Bool])? {
        var bytes = parameterFlags
        bytes.append(contentsOf: descriptor.utf8)
        let input = JVMLoweredConstructorInput(
            flagsAndDescriptor: bytes, parameterCount: UInt64(parameterFlags.count),
            resolvedParameterCount: UInt64(resolvedParameterCount)
        )
        guard let result = runScan(input, capacityBoost: parameterFlags.count) else {
            throw JVMFrontendError(message: "Unable to plan Kotlin constructor import in Lean.")
        }
        guard result.eligible else { return nil }
        guard result.defaults.count == parameterFlags.count,
              result.descriptorPrefix <= UInt64(descriptor.utf8.count) else {
            throw JVMFrontendError(message: "Invalid Kotlin constructor plan from Lean.")
        }
        let importedDescriptor = result.stripMarker
            ? String(decoding: descriptor.utf8.prefix(Int(result.descriptorPrefix)), as: UTF8.self) + ")V"
            : descriptor
        return (importedDescriptor, result.defaults.map { $0 != 0 })
    }
}
