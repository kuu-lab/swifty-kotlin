extension LeanJVMClasspathDefault {
    static func select(
        for method: JVMForeignMethod, owner: String, candidates: [JVMForeignMethod]
    ) -> JVMForeignMethod? {
        guard let function = method.kotlinFunction else { return nil }
        return select(
            name: method.name,
            owner: owner,
            parameters: method.parameters,
            parameterDescriptor: \.descriptor,
            resultDescriptor: method.result.descriptor,
            valueCount: function.parameters.count,
            leadingCount: function.leadingParameterCount,
            isStatic: method.isStatic,
            isSuspend: function.isSuspend,
            hasContext: !function.contextParameters.isEmpty,
            hasDefault: function.parameters.contains(where: \.hasDefaultValue),
            candidates: candidates,
            candidateIsStatic: \.isStatic,
            candidateName: \.name,
            candidateDescriptor: \.descriptor
        )
    }

    /// A decoded ordinary interface declaration has an exact physical method
    /// descriptor, even when the classfile reader did not attach its fast
    /// function payload (the default helper may live in DefaultImpls).
    static func select(
        for method: JVMForeignMethod, function: JVMKotlinFunctionInfo, candidates: [JVMForeignMethod]
    ) -> JVMForeignMethod? {
        select(
            name: method.name,
            owner: method.owner,
            parameters: method.parameters,
            parameterDescriptor: \.descriptor,
            resultDescriptor: method.result.descriptor,
            valueCount: function.parameters.count,
            leadingCount: 0,
            isStatic: false,
            isSuspend: false,
            hasContext: false,
            hasDefault: function.parameters.contains(where: \.hasDefault),
            candidates: candidates,
            candidateIsStatic: \.isStatic,
            candidateName: \.name,
            candidateDescriptor: \.descriptor
        )
    }

}
