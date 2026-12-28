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
}
