import CompilerJVMABI

package struct JVMAtomicMethodPlan: Equatable {
    package let owner: String
    package let name: String
    package let parameters: [JVMValueType]
    package let result: JVMValueType

    package init(owner: String, name: String, parameters: [JVMValueType], result: JVMValueType) {
        self.owner = owner
        self.name = name
        self.parameters = parameters
        self.result = result
    }

    package static func resolve(
        owner: String, member: String, ownerIsCalleeParent: Bool, isUserDeclaration: Bool,
        java8: Bool, hasLabels: Bool, hasSpread: Bool, arity: Int
    ) -> Self? {
        let input = JVMAtomicMethodInput(
            bytes: Array(owner.utf8) + Array(member.utf8),
            ownerSize: UInt64(owner.utf8.count),
            ownerIsCalleeParent: ownerIsCalleeParent,
            isUserDeclaration: isUserDeclaration,
            java8: java8,
            hasLabels: hasLabels,
            hasSpread: hasSpread,
            arity: UInt64(arity)
        )
        guard let output = LeanParser.runScan(input) else {
            preconditionFailure("Lean JVM atomic method planning is unavailable")
        }
        guard let resultCarrier = output.resultCarrier else { return nil }
        precondition(output.words.count > arity, "Missing JVM atomic method name")
        // The accepted arity determines where the carrier tags end and the UTF-8 name starts.
        let name = String(decoding: output.words.dropFirst(arity).map(UInt8.init), as: UTF8.self)
        let parameters = output.words.prefix(arity).map(carrier)
        return Self(owner: owner, name: name, parameters: parameters, result: carrier(resultCarrier))
    }

    private static func carrier(_ value: LeanBindings.JVMAtomicMethod.Carrier) -> JVMValueType {
        switch value {
        case .unit: .unit
        case .boolean: .boolean
        case .int: .int
        case .long: .long
        case .object: .reference("java/lang/Object", nullable: true)
        }
    }

    private static func carrier(_ code: UInt64) -> JVMValueType {
        switch code {
        case 0: .unit
        case 1: .boolean
        case 2: .int
        case 3: .long
        case 4: .reference("java/lang/Object", nullable: true)
        default: preconditionFailure("Invalid JVM atomic method carrier: \(code)")
        }
    }
}
