extension LeanParser {
    private static let liftedTypeArgumentSubstitutionEntry = featureSymbol(
        "kswiftk_lean_batch_lifted_type_argument_substitution", as: LeanBatchCall.EntryPoint.self
    )

    static func liftedTypeArgumentSubstitution(
        variables: [TypeVarID?],
        arguments: [TypeArg]
    ) -> [TypeVarID: TypeID]? {
        let variableWords = variables.map { variable in
            variable.map { UInt64(UInt32(bitPattern: $0.rawValue)) } ?? UInt64.max
        }
        let argumentWords = arguments.map { argument -> UInt64 in
            switch argument {
            case let .invariant(type): UInt64(UInt32(bitPattern: type.rawValue))
            case let .out(type): (1 << 32) | UInt64(UInt32(bitPattern: type.rawValue))
            case let .in(type): (2 << 32) | UInt64(UInt32(bitPattern: type.rawValue))
            case .star: 3 << 32
            }
        }
        guard case let .success(output) = LeanBatchCall.invoke(
            liftedTypeArgumentSubstitutionEntry,
            input: [UInt64(variables.count)] + variableWords + argumentWords,
            outputCapacity: 2 * min(variables.count, arguments.count)
        ), output.count.isMultiple(of: 2) else { return nil }

        var substitution: [TypeVarID: TypeID] = [:]
        for index in stride(from: 0, to: output.count, by: 2) {
            guard let variable = UInt32(exactly: output[index]),
                  let type = UInt32(exactly: output[index + 1])
            else { return nil }
            substitution[TypeVarID(rawValue: Int32(bitPattern: variable))] = TypeID(rawValue: Int32(bitPattern: type))
        }
        return substitution
    }
}
