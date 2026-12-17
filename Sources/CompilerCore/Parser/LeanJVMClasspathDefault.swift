enum LeanJVMClasspathDefault {
    static func select(
        for method: JVMForeignMethod, owner: String, candidates: [JVMForeignMethod]
    ) -> JVMForeignMethod? {
        guard let function = method.kotlinFunction, !candidates.isEmpty else { return nil }
        var bytes = Array(method.name.utf8)
        bytes.append(contentsOf: owner.utf8)
        let start = bytes.count
        for parameter in method.parameters { bytes.append(contentsOf: parameter.descriptor.utf8) }
        let size = bytes.count - start
        bytes.append(contentsOf: method.result.descriptor.utf8)
        let input = JVMClasspathDefaultInput(
            bytes: bytes, nameSize: UInt64(method.name.utf8.count), ownerSize: UInt64(owner.utf8.count),
            parameterSize: UInt64(size), physicalCount: UInt64(method.parameters.count),
            valueCount: UInt64(function.parameters.count), leadingCount: UInt64(function.leadingParameterCount),
            isStatic: method.isStatic, isSuspend: function.isSuspend, hasContext: !function.contextParameters.isEmpty,
            hasDefault: function.parameters.contains(where: \.hasDefaultValue)
        )
        guard let plan = LeanParser.runScan(input, capacityBoost: bytes.count) else {
            preconditionFailure("Lean JVM classpath default signature unavailable")
        }
        guard !plan.signature.isEmpty else { return nil }
        guard let split = Int(exactly: plan.nameSize), split > 0, split < plan.signature.count else {
            preconditionFailure("Invalid Lean JVM classpath default signature")
        }
        let name = String(decoding: plan.signature[..<split].map { UInt8($0) }, as: UTF8.self)
        let descriptor = String(decoding: plan.signature[split...].map { UInt8($0) }, as: UTF8.self)
        var facts: [UInt8] = []
        for candidate in candidates {
            facts.append(candidate.isStatic ? 1 : 0)
            facts.append(candidate.name == name ? 1 : 0)
            facts.append(candidate.descriptor == descriptor ? 1 : 0)
        }
        guard let match = LeanParser.runScan(JVMClasspathDefaultMatchInput(facts: facts)),
              match.indexPlusOne <= UInt64(candidates.count) else {
            preconditionFailure("Invalid Lean JVM classpath default selection")
        }
        return match.indexPlusOne == 0 ? nil : candidates[Int(match.indexPlusOne) - 1]
    }
}
