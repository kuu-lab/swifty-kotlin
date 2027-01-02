// Project previously decoded classfile metadata; decoding and candidate selection stay outside this module.
extension JVMForeignMethod {
    package var sourceResult: JVMValueType { kotlinSuspendFunction?.result ?? result }
    package var sourceParameters: [JVMValueType] {
        kotlinSuspendFunction == nil ? parameters : Array(parameters.dropLast())
    }
}

extension JVMForeignMethod {
    package var logicalSuspendMethod: JVMForeignMethod? {
        guard let suspend = kotlinSuspendFunction else { return nil }
        // Coroutine lowering supplies the continuation and restores the physical descriptor.
        return JVMForeignMethod(
            owner: owner, name: name,
            descriptor: "(" + sourceParameters.map(\.descriptor).joined() + ")" + suspend.result.descriptor,
            parameters: sourceParameters, result: suspend.result,
            isStatic: isStatic, isInterface: isInterface, isAbstract: isAbstract,
            isFinal: isFinal, isSuspend: true, isProtected: isProtected
        )
    }
}
