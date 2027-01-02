/// Physical continuation and erased result carriers shared by existing JVM
/// suspend reference and foreign method adapters.
package enum JVMPhysicalSuspendABI {
    package static let continuation = JVMValueType.reference("kotlin/coroutines/Continuation", nullable: false)
    package static let result = JVMValueType.reference("java/lang/Object", nullable: true)

    package static func referenceParameters(_ parameters: [JVMValueType], defaultMasks: Int) -> [JVMValueType] {
        let trailing = defaultMasks == 0 ? 0 : defaultMasks + 1
        return Array(parameters.dropLast(trailing)) + [continuation] + parameters.suffix(trailing)
    }
}

extension JVMForeignMethod {
    package var physicalSuspendABI: JVMForeignMethod {
        // FunctionN erases every argument, including its continuation, to Object.
        let continuation = owner.hasPrefix("kotlin/jvm/functions/Function") && name == "invoke"
            ? JVMPhysicalSuspendABI.result : JVMPhysicalSuspendABI.continuation
        let physicalParameters = parameters + [continuation]
        var method = JVMForeignMethod(owner: owner, name: name,
            descriptor: "(" + physicalParameters.map(\.descriptor).joined() + ")Ljava/lang/Object;",
            parameters: physicalParameters, result: JVMPhysicalSuspendABI.result,
            isStatic: isStatic, isInterface: isInterface, isAbstract: isAbstract)
        method.isSpecial = isSpecial
        return method
    }
}
