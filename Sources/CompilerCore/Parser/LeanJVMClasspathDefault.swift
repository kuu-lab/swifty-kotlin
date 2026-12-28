package enum LeanJVMClasspathDefault {
    package static func select<Parameter, Candidate>(
        name sourceName: @autoclosure () -> String,
        owner: String,
        parameters: @autoclosure () -> [Parameter],
        parameterDescriptor: (Parameter) -> String,
        resultDescriptor: @autoclosure () -> String,
        valueCount: @autoclosure () -> Int,
        leadingCount: @autoclosure () -> Int,
        isStatic: @autoclosure () -> Bool,
        isSuspend: @autoclosure () -> Bool,
        hasContext: @autoclosure () -> Bool,
        hasDefault: @autoclosure () -> Bool,
        candidates: [Candidate],
        candidateIsStatic: (Candidate) -> Bool,
        candidateName: (Candidate) -> String,
        candidateDescriptor: (Candidate) -> String
    ) -> Candidate? {
        guard !candidates.isEmpty else { return nil }
        var bytes = Array(sourceName().utf8)
        bytes.append(contentsOf: owner.utf8)
        let start = bytes.count
        for parameter in parameters() { bytes.append(contentsOf: parameterDescriptor(parameter).utf8) }
        let size = bytes.count - start
        bytes.append(contentsOf: resultDescriptor().utf8)
        let input = JVMClasspathDefaultInput(
            bytes: bytes, nameSize: UInt64(sourceName().utf8.count), ownerSize: UInt64(owner.utf8.count),
            parameterSize: UInt64(size), physicalCount: UInt64(parameters().count),
            valueCount: UInt64(valueCount()), leadingCount: UInt64(leadingCount()),
            isStatic: isStatic(), isSuspend: isSuspend(), hasContext: hasContext(),
            hasDefault: hasDefault()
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
            facts.append(candidateIsStatic(candidate) ? 1 : 0)
            facts.append(candidateName(candidate) == name ? 1 : 0)
            facts.append(candidateDescriptor(candidate) == descriptor ? 1 : 0)
        }
        guard let match = LeanParser.runScan(JVMClasspathDefaultMatchInput(facts: facts)),
              match.indexPlusOne <= UInt64(candidates.count) else {
            preconditionFailure("Invalid Lean JVM classpath default selection")
        }
        return match.indexPlusOne == 0 ? nil : candidates[Int(match.indexPlusOne) - 1]
    }
}
