extension LeanParser {
    enum JVMDataClassEquality: UInt8 {
        case ordinary = 0
        case floatingCompare = 1
    }

    enum JVMDataClassHashing: UInt8 {
        case object = 0
        case objectArray = 1
        case primitiveArray = 2
        case primitiveWrapper = 3
        case unsignedWrapper = 4
    }

    static func jvmDataClassPropertyPlan(_ type: JVMValueType) -> (equality: JVMDataClassEquality, hashing: JVMDataClassHashing) {
        var descriptor = type.descriptor.utf8.makeIterator()
        let input = JVMDataClassPropertyPlanInput(
            descriptorHead: descriptor.next() ?? 0,
            descriptorNext: descriptor.next() ?? 0,
            isUnsigned: type.unsignedName == nil ? 0 : 1
        )
        let result = requireLeanResult(bindings?.scalars.jVMDataClassPropertyPlan.call(input))
        return (
            equality: requireLeanResult(JVMDataClassEquality(rawValue: result.equality)),
            hashing: requireLeanResult(JVMDataClassHashing(rawValue: result.hashing))
        )
    }
}
